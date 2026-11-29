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
  var voice: VoiceEngineKind = FileManager.default.fileExists(atPath: "/Applications/Wispr Flow.app") ? .wispr : .apple
  var slashCommands = true
  var stopOnSilence = true
  var ballOrigin: CGPoint?
  var maxConcurrent = 3
  var alwaysAllowed: [String] = []
  var skin: BallSkin = .orb
  var ballColorHex: String?
  var bounce = false
  var ballSize: BallSize = .medium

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
    slashCommands = try c.decodeIfPresent(Bool.self, forKey: .slashCommands) ?? d.slashCommands
    stopOnSilence = try c.decodeIfPresent(Bool.self, forKey: .stopOnSilence) ?? d.stopOnSilence
    ballOrigin = try c.decodeIfPresent(CGPoint.self, forKey: .ballOrigin)
    maxConcurrent = try c.decodeIfPresent(Int.self, forKey: .maxConcurrent) ?? d.maxConcurrent
    alwaysAllowed = try c.decodeIfPresent([String].self, forKey: .alwaysAllowed) ?? d.alwaysAllowed
    skin = try c.decodeIfPresent(BallSkin.self, forKey: .skin) ?? d.skin
    ballColorHex = try c.decodeIfPresent(String.self, forKey: .ballColorHex)
    bounce = try c.decodeIfPresent(Bool.self, forKey: .bounce) ?? d.bounce
    ballSize = try c.decodeIfPresent(BallSize.self, forKey: .ballSize) ?? d.ballSize
  }
}

private struct PersistedState: Codable {
  var settings: Settings
  var conversations: [Conversation]
  var jobs: [Job]
}

/// Single source of truth for the UI. Main thread only.
final class AppModel: ObservableObject {
  @Published var settings = Settings() { didSet { scheduleSave() } }
  @Published var profiles: [Profile] = Profile.defaults
  @Published var conversations: [Conversation] = [] { didSet { scheduleSave() } }
  @Published var jobs: [Job] = [] { didSet { scheduleSave() } }
  @Published var approvals: [ApprovalRequest] = []
  /// Latest tool call or command per running job, shown under the answer.
  @Published var activity: [UUID: String] = [:]
  @Published var agentStatus: [AgentKind: AgentStatus] = [:]
  @Published var agentCommands: [AgentKind: [SlashCommand]] = [:]
  @Published var kiroModes: [(id: String, name: String)] = []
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
    if let data = try? Data(contentsOf: stateURL), let s = try? JSONDecoder.iso.decode(PersistedState.self, from: data) {
      settings = s.settings
      conversations = s.conversations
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
    let state = PersistedState(settings: settings, conversations: conversations.filter { keptIds.contains($0.id) }, jobs: keptJobs)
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

  func showToast(_ text: String) {
    toast = text
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.toast == text { self?.toast = nil } }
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
