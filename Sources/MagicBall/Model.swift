import AppKit
import Combine
import Foundation
import MagicBallCore

/// Visual state of the ball, derived from what's going on.
enum BallState: Equatable {
  case idle, listening, transcribing, thinking, needsApproval, error, success
}

struct AgentStatus: Equatable {
  var path: String?
  var signedIn: Bool?
  var environment: [String: String] = [:]
  var note: String?
  var ready: Bool { path != nil && signedIn == true }
  var label: String {
    if path == nil { return "not installed" }
    if signedIn == nil { return "checking…" }
    return signedIn == true ? "" : "needs sign-in"
  }
}

struct Settings: Codable, Equatable {
  var profileId = "quick"
  var agent: AgentKind = .kiro
  var access: AccessMode = .readOnly
  var kiroMode: String?
  /// Apple on-device by default: it doesn't start Wispr Flow's dictation bar,
  /// so it can't collide with the user's own Wispr (fn) dictation.
  var voice: VoiceEngineKind = .apple
  /// One-time move of existing Wispr users to Apple speech (v1.2).
  var voiceMigrated = false
  var slashCommands = true
  var stopOnSilence = true
  var ballOrigin: CGPoint?
  var maxConcurrent = 3
  var alwaysAllowed: [String] = []
  var skin: BallSkin = .orb
  var ballColorHex: String?
  var bounce = false
  var ballSize: BallSize = .medium
  /// Edge and height of the ball, so it survives display changes.
  var placement: BallPlacement?
  /// Archive one-off questions after a day and delete their agent sessions.
  var autoClean = true
  /// Quick switch: new requests go to the prompt creator instead of the agent.
  var promptMode = false
  /// Prompt creator reads the user's agent memory files.
  var promptUsesMemory = true

  init() {}

  // Tolerate missing keys so adding a setting never wipes saved state.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let d = Settings()
    profileId = try c.decodeIfPresent(String.self, forKey: .profileId) ?? d.profileId
    agent = try c.decodeIfPresent(AgentKind.self, forKey: .agent) ?? d.agent
    access = try c.decodeIfPresent(AccessMode.self, forKey: .access) ?? d.access
    kiroMode = try c.decodeIfPresent(String.self, forKey: .kiroMode)
    voice = try c.decodeIfPresent(VoiceEngineKind.self, forKey: .voice) ?? d.voice
    voiceMigrated = try c.decodeIfPresent(Bool.self, forKey: .voiceMigrated) ?? false
    if !voiceMigrated { voice = .apple; voiceMigrated = true }
    slashCommands = try c.decodeIfPresent(Bool.self, forKey: .slashCommands) ?? d.slashCommands
    stopOnSilence = try c.decodeIfPresent(Bool.self, forKey: .stopOnSilence) ?? d.stopOnSilence
    ballOrigin = try c.decodeIfPresent(CGPoint.self, forKey: .ballOrigin)
    maxConcurrent = try c.decodeIfPresent(Int.self, forKey: .maxConcurrent) ?? d.maxConcurrent
    alwaysAllowed = try c.decodeIfPresent([String].self, forKey: .alwaysAllowed) ?? d.alwaysAllowed
    skin = try c.decodeIfPresent(BallSkin.self, forKey: .skin) ?? d.skin
    ballColorHex = try c.decodeIfPresent(String.self, forKey: .ballColorHex)
    bounce = try c.decodeIfPresent(Bool.self, forKey: .bounce) ?? d.bounce
    ballSize = try c.decodeIfPresent(BallSize.self, forKey: .ballSize) ?? d.ballSize
    placement = try c.decodeIfPresent(BallPlacement.self, forKey: .placement)
    autoClean = try c.decodeIfPresent(Bool.self, forKey: .autoClean) ?? d.autoClean
    promptMode = try c.decodeIfPresent(Bool.self, forKey: .promptMode) ?? d.promptMode
    promptUsesMemory = try c.decodeIfPresent(Bool.self, forKey: .promptUsesMemory) ?? d.promptUsesMemory
  }
}

/// An agent session to delete. Written before the delete is attempted, removed
/// only once it succeeds, so a quit or crash mid-cleanup is retried at launch.
struct RetiredSession: Codable, Equatable {
  var agent: AgentKind
  var sessionId: String
  var attempts: Int = 0
}

private struct PersistedState: Codable {
  var settings: Settings
  var conversations: [Conversation]
  var jobs: [Job]
  var retired: [RetiredSession]?
}

/// Single source of truth for the UI. Main thread only.
final class AppModel: ObservableObject {
  @Published var settings = Settings() { didSet { scheduleSave() } }
  @Published var profiles: [Profile] = Profile.defaults
  @Published var conversations: [Conversation] = [] { didSet { scheduleSave() } }
  @Published var jobs: [Job] = [] { didSet { scheduleSave() } }
  @Published var retired: [RetiredSession] = [] { didSet { scheduleSave() } }
  @Published var approvals: [ApprovalRequest] = []
  /// Latest tool call or command per running job, shown under the answer.
  @Published var activity: [UUID: String] = [:]
  @Published var agentStatus: [AgentKind: AgentStatus] = [:]
  @Published var agentCommands: [AgentKind: [SlashCommand]] = [:]
  @Published var kiroModes: [(id: String, name: String)] = []
  /// Shown as a badge on the ball, e.g. "Wispr Flow isn't running".
  @Published var voiceWarning: String?
  /// Engine used by the capture in progress (the setting may change mid-capture).
  @Published var captureEngine: VoiceEngineKind?
  /// Conversation a voice capture continues, if it's a spoken follow-up.
  @Published var voiceFollowUp: UUID?
  /// Wispr captures in a row that returned nothing; two switch to Apple speech.
  var wisprFailures = 0
  private var toastGeneration = 0
  @Published var voiceState: BallState = .idle
  @Published var micLevel: Float = 0
  @Published var partialTranscript = ""
  @Published var toast: String?
  @Published var flash: BallState?

  private var saveWork: DispatchWorkItem?
  private let stateURL = appSupportDir.appendingPathComponent("state.json")
  let profilesURL = appSupportDir.appendingPathComponent("profiles.json")

  var currentProfile: Profile { profiles.first { $0.id == settings.profileId } ?? profiles[0] }

  var ballState: BallState {
    if let flash { return flash }
    if voiceState != .idle { return voiceState }
    if jobs.contains(where: { $0.status == .needsApproval }) { return .needsApproval }
    if jobs.contains(where: { $0.status == .running || $0.status == .queued }) { return .thinking }
    return .idle
  }

  func load() {
    guard let data = try? Data(contentsOf: stateURL) else { loadProfiles(); return }
    let decoded: PersistedState?
    do { decoded = try JSONDecoder.iso.decode(PersistedState.self, from: data) } catch {
      // Never overwrite unreadable history with defaults: keep a copy first.
      let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
      let backup = appSupportDir.appendingPathComponent("state.unreadable-\(stamp).json")
      try? FileManager.default.copyItem(at: stateURL, to: backup)
      log("state: couldn't read state.json (\(error)); saved a copy as \(backup.lastPathComponent)")
      decoded = nil
      DispatchQueue.main.async { self.showToast("Couldn't read saved history. A copy was kept in Application Support.") }
    }
    if let s = decoded {
      settings = s.settings
      conversations = s.conversations
      retired = s.retired ?? []
      // Anything active when the app last quit can't be resumed mid-turn.
      jobs = s.jobs.map { j in
        var j = j
        if j.status.isActive { j.status = .failed; j.error = "tama quit before this finished"; j.finishedAt = j.finishedAt ?? Date() }
        return j
      }
    }
    loadProfiles()
  }

  func loadProfiles() {
    if let data = try? Data(contentsOf: profilesURL), let p = try? JSONDecoder().decode([Profile].self, from: data), !p.isEmpty {
      profiles = p
    } else {
      saveProfiles()
    }
  }

  func saveProfiles() {
    let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try? enc.encode(profiles).write(to: profilesURL)
  }

  private func scheduleSave() {
    saveWork?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.saveNow() }
    saveWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
  }

  func saveNow() {
    // Keep history bounded: last 300 jobs, and conversations that still have jobs.
    let keptJobs = Array(jobs.sorted { $0.createdAt < $1.createdAt }.suffix(300))
    let keptIds = Set(keptJobs.map(\.conversationId))
    // Conversations trimmed out of history still have agent sessions: retire them too.
    for c in conversations where !keptIds.contains(c.id) {
      if let sid = c.agentSessionId, !retired.contains(where: { $0.sessionId == sid }) { retired.append(RetiredSession(agent: c.agent, sessionId: sid)) }
    }
    let state = PersistedState(settings: settings, conversations: conversations.filter { keptIds.contains($0.id) }, jobs: keptJobs, retired: retired)
    if let data = try? JSONEncoder.iso.encode(state) { try? data.write(to: stateURL, options: .atomic) }
  }

  // MARK: helpers

  func job(_ id: UUID) -> Job? { jobs.first { $0.id == id } }
  func conversation(_ id: UUID) -> Conversation? { conversations.first { $0.id == id } }

  func updateJob(_ id: UUID, _ change: (inout Job) -> Void) {
    guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
    change(&jobs[i])
  }

  func updateConversation(_ id: UUID, _ change: (inout Conversation) -> Void) {
    guard let i = conversations.firstIndex(where: { $0.id == id }) else { return }
    change(&conversations[i])
  }

  func showToast(_ text: String, seconds: Double = 3) {
    toast = text
    toastGeneration += 1
    let gen = toastGeneration
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
      if self?.toastGeneration == gen { self?.toast = nil }
    }
  }

  /// When a conversation was last used: its latest message or answer.
  func lastActivity(_ conv: Conversation) -> Date {
    let jobDates = jobs.filter { $0.conversationId == conv.id }.map { $0.finishedAt ?? $0.createdAt }
    return ([conv.updatedAt] + jobDates).max() ?? conv.updatedAt
  }

  func lifespan(_ conv: Conversation) -> ConversationClassifier.Verdict {
    let js = jobs.filter { $0.conversationId == conv.id }.sorted { $0.createdAt < $1.createdAt }
    if conv.isPromptCreator {
      // A delivered prompt was copied out; the interview itself needn't stay. Unfinished ones are kept.
      if conv.keep == true { return .init(lifespan: .keep, reason: "pinned") }
      let delivered = js.contains { if case .final = PromptCraft.parse($0.answer) { return true }; return false }
      return delivered ? .init(lifespan: .ephemeral, reason: "prompt delivered") : .init(lifespan: .unsure, reason: "prompt in progress")
    }
    return ConversationClassifier.classify(.init(
      prompts: js.map(\.prompt), answerLength: js.map(\.answer.count).max() ?? 0, profileId: conv.profileId,
      access: conv.access, usedAgentMode: conv.agentMode != nil, pinned: conv.keep == true,
      hadApproval: conv.tookActions == true, hadToolWrite: conv.tookActions == true))
  }

  func flashBall(_ state: BallState, seconds: Double = 1.2) {
    flash = state
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in if self?.flash == state { self?.flash = nil } }
  }

  func commands(for agent: AgentKind) -> [SlashCommand] {
    SlashCommands.builtins + (agentCommands[agent] ?? [])
  }
}

extension JSONDecoder {
  static let iso: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
extension JSONEncoder {
  static let iso: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}
