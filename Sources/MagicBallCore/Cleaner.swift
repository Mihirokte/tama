import Foundation

/// How long a conversation should live.
public enum Lifespan: String, Codable, Sendable {
  /// A one-off question: general knowledge, history, a definition, a quick
  /// fact or conversion. Safe to clean up after a day.
  case ephemeral
  /// Work worth keeping: tasks, project or file work, multi-step requests,
  /// follow-ups, anything the user pinned.
  case keep
  /// Not sure. Treated as keep until it has been idle much longer.
  case unsure
}

/// Decides how long a conversation should live, from its own messages.
///
/// Rules, strongest first:
/// 1. Pinned by the user, a non-Quick profile, Full access, a follow-up, or a
///    Kiro agent/workflow mode means `keep`. These are signals of real work.
/// 2. Any request that refers to files, code, the user's projects, or asks the
///    agent to do something (write, fix, create, run, plan, refactor…) means `keep`.
/// 3. A single short question shaped like a lookup (who/what/when/where/why/how,
///    define, explain, convert, capital of…) with a short answer is `ephemeral`.
/// 4. Everything else is `unsure`.
///
/// Pure function. No model call: it has to be predictable, cheap, and run
/// offline. It errs on the side of keeping things.
public enum ConversationClassifier {
  public struct Input: Equatable, Sendable {
    public var prompts: [String]
    public var answerLength: Int
    public var profileId: String
    public var access: AccessMode
    public var usedAgentMode: Bool
    public var pinned: Bool
    public var hadApproval: Bool
    public var hadToolWrite: Bool
    public init(prompts: [String], answerLength: Int, profileId: String = "quick", access: AccessMode = .readOnly,
                usedAgentMode: Bool = false, pinned: Bool = false, hadApproval: Bool = false, hadToolWrite: Bool = false) {
      self.prompts = prompts; self.answerLength = answerLength; self.profileId = profileId; self.access = access
      self.usedAgentMode = usedAgentMode; self.pinned = pinned; self.hadApproval = hadApproval; self.hadToolWrite = hadToolWrite
    }
  }

  public struct Verdict: Equatable, Sendable {
    public var lifespan: Lifespan
    public var reason: String
    public init(lifespan: Lifespan, reason: String) { self.lifespan = lifespan; self.reason = reason }
  }

  static let workVerbs: Set<String> = [
    "write", "rewrite", "draft", "fix", "debug", "create", "make", "build", "run", "start", "plan", "refactor",
    "implement", "add", "remove", "delete", "update", "change", "edit", "rename", "move", "install", "deploy",
    "migrate", "review", "test", "generate", "setup", "set", "configure", "commit", "push", "merge", "open",
    "schedule", "remind", "send", "email", "reply", "summarize", "summarise", "analyze", "analyse", "research",
    "compare", "design", "organize", "organise", "clean", "track", "monitor", "watch", "continue", "resume",
  ]

  static let workNouns: [String] = [
    " file", "folder", "repo", "repository", "project", "code", "function", "class", "bug", "error", "build",
    "branch", "commit", " pr ", "pull request", "script", "my ", "our ", "this mac", "my mac", "port ", "process",
    "server", "database", " api ", "config", "workflow", "task", "ticket", "issue", "deadline", "meeting", "email",
    ".swift", ".ts", ".py", ".js", ".json", "~/", "/users/", "./",
  ]

  static let lookupStarts: [String] = [
    "what's ", "who's ", "where's ", "when's ", "how's ", "whats ",
    "who ", "what ", "when ", "where ", "why ", "how many", "how much", "how far", "how old", "how long", "how big",
    "how tall", "which ", "is ", "are ", "was ", "were ", "did ", "does ", "do ", "can ", "define ", "explain ",
    "tell me about", "meaning of", "convert ", "translate ", "spell ", "capital of", "how do you say",
  ]

  public static func classify(_ c: Input) -> Verdict {
    if c.pinned { return Verdict(lifespan: .keep, reason: "pinned") }
    if c.profileId != "quick" { return Verdict(lifespan: .keep, reason: "work profile") }
    if c.access == .full { return Verdict(lifespan: .keep, reason: "full access") }
    if c.usedAgentMode { return Verdict(lifespan: .keep, reason: "agent mode or workflow") }
    if c.hadApproval || c.hadToolWrite { return Verdict(lifespan: .keep, reason: "agent took actions") }
    if c.prompts.count > 1 { return Verdict(lifespan: .keep, reason: "has follow-ups") }
    guard let raw = c.prompts.first else { return Verdict(lifespan: .unsure, reason: "empty") }
    let p = " " + raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) + " "
    if raw.hasPrefix("/") { return Verdict(lifespan: .keep, reason: "slash command") }
    if workNouns.contains(where: { p.contains($0) }) { return Verdict(lifespan: .keep, reason: "refers to your work") }
    let words = p.split(whereSeparator: { !$0.isLetter }).map(String.init)
    if let first = words.first, workVerbs.contains(first) { return Verdict(lifespan: .keep, reason: "asks for work") }
    if words.contains(where: { ["please", "can", "could"].contains($0) }),
       words.contains(where: { workVerbs.contains($0) }) { return Verdict(lifespan: .keep, reason: "asks for work") }
    let trimmed = p.trimmingCharacters(in: .whitespaces)
    // Shape of the question, not just a trailing "?": "Should we use Postgres?" is a decision, not a lookup.
    let isLookup = lookupStarts.contains { trimmed.hasPrefix($0) }
    if isLookup, words.count <= 30, c.answerLength <= 1500 {
      return Verdict(lifespan: .ephemeral, reason: "one-off question")
    }
    return Verdict(lifespan: .unsure, reason: "unclear")
  }
}

/// Decides which conversations to clean up now. Pure: the app supplies the
/// snapshot and performs the deletions.
public enum CleanupPlanner {
  public struct Item: Equatable, Sendable {
    public var conversationId: UUID
    public var lifespan: Lifespan
    public var lastActivity: Date
    public var active: Bool       // a job is queued, running or waiting for approval
    public var open: Bool         // shown in the bubble or the composer right now
    public var archived: Bool
    public var unread: Bool       // an answer the user hasn't seen yet
    public init(conversationId: UUID, lifespan: Lifespan, lastActivity: Date, active: Bool, open: Bool, archived: Bool, unread: Bool = false) {
      self.conversationId = conversationId; self.lifespan = lifespan; self.lastActivity = lastActivity
      self.active = active; self.open = open; self.archived = archived; self.unread = unread
    }
  }

  public struct Policy: Equatable, Sendable {
    public var ephemeralAfter: TimeInterval
    /// `unsure` conversations are kept unless this is set; misjudging costs context.
    public var unsureAfter: TimeInterval?
    public var enabled: Bool
    /// Caps one sweep, so a clock jump or a long sleep can't clear everything at once.
    public var maxPerSweep: Int
    public init(ephemeralAfter: TimeInterval = 24 * 3600, unsureAfter: TimeInterval? = nil, enabled: Bool = true, maxPerSweep: Int = 5) {
      self.ephemeralAfter = ephemeralAfter; self.unsureAfter = unsureAfter; self.enabled = enabled; self.maxPerSweep = maxPerSweep
    }
  }

  /// Conversations to archive, oldest first, at most `maxPerSweep`. Never
  /// active, open, unread or `keep` ones. A clock that jumped backwards
  /// (lastActivity in the future) counts as fresh.
  public static func due(_ items: [Item], now: Date, policy: Policy) -> [UUID] {
    guard policy.enabled else { return [] }
    let picked = items.filter { i in
      guard !i.archived, !i.active, !i.open, !i.unread else { return false }
      let idle = now.timeIntervalSince(i.lastActivity)
      guard idle > 0 else { return false }
      switch i.lifespan {
      case .keep: return false
      case .ephemeral: return idle >= policy.ephemeralAfter
      case .unsure: return policy.unsureAfter.map { idle >= $0 } ?? false
      }
    }
    return Array(picked.sorted { $0.lastActivity < $1.lastActivity }.prefix(policy.maxPerSweep).map(\.conversationId))
  }
}

/// Which speech engine to use for one capture.
public enum VoiceRouter {
  public enum WisprState: Equatable, Sendable { case notInstalled, notRunning, signedOut, ready }

  public struct Choice: Equatable, Sendable {
    public var engine: VoiceEngineKind
    /// Shown as a badge on the ball: the user picked Wispr but it can't be used.
    public var warning: String?
  }

  public static func choose(preferred: VoiceEngineKind, wispr: WisprState, recentWisprFailures: Int = 0) -> Choice {
    guard preferred == .wispr else { return Choice(engine: .apple, warning: nil) }
    switch wispr {
    case .ready where recentWisprFailures >= 2:
      return Choice(engine: .apple, warning: "Wispr Flow didn't respond twice. Using Apple speech.")
    case .ready: return Choice(engine: .wispr, warning: nil)
    case .notInstalled: return Choice(engine: .apple, warning: "Wispr Flow isn't installed. Using Apple speech.")
    case .notRunning: return Choice(engine: .apple, warning: "Wispr Flow isn't running. Using Apple speech.")
    case .signedOut: return Choice(engine: .apple, warning: "Wispr Flow isn't signed in. Using Apple speech.")
    }
  }
}

/// What a click on the ball does. While an agent is working, a plain click
/// doesn't start a new request (it shows the work in progress); ⌃-click
/// always starts a new conversation.
public enum ClickPolicy {
  public enum Action: Equatable, Sendable { case startNew, showBusy }
  public static func action(agentBusy: Bool, control: Bool) -> Action {
    control || !agentBusy ? .startNew : .showBusy
  }
}

/// Applies the user's Wispr Flow dictionary ("phrase → replacement") to a
/// transcript, whole words, case-insensitive.
public enum DictionaryFix {
  public static func apply(_ text: String, _ entries: [(phrase: String, replacement: String)]) -> String {
    var out = text
    for e in entries where !e.phrase.isEmpty && !e.replacement.isEmpty && e.phrase != e.replacement {
      let pattern = "(?<![\\w])" + NSRegularExpression.escapedPattern(for: e.phrase) + "(?![\\w])"
      guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
      out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: NSRegularExpression.escapedTemplate(for: e.replacement))
    }
    return out
  }
}

/// Keeps the ball's saved position meaningful across display changes: stores
/// which edge and how far up that edge, as a fraction of the screen height.
public struct BallPlacement: Codable, Equatable, Sendable {
  public enum Edge: String, Codable, Sendable { case left, right }
  public var edge: Edge
  public var fraction: Double   // 0 = bottom of the visible frame, 1 = top
  public var displayId: UInt32?

  public init(edge: Edge, fraction: Double, displayId: UInt32? = nil) {
    self.edge = edge; self.fraction = min(max(fraction, 0), 1); self.displayId = displayId
  }

  /// Where to put a ball of size `size` inside `frame` (a screen's visible frame).
  public func origin(in frame: (x: Double, y: Double, w: Double, h: Double), size: Double, inset: Double = 2) -> (x: Double, y: Double) {
    let x = edge == .left ? frame.x + inset : frame.x + frame.w - size - inset
    let usable = max(frame.h - size - 2 * inset, 0)
    return (x, frame.y + inset + usable * fraction)
  }

  /// Placement for a ball whose centre was dropped at (cx, cy) inside `frame`.
  public static func from(center cx: Double, _ cy: Double, in frame: (x: Double, y: Double, w: Double, h: Double), size: Double, displayId: UInt32? = nil, inset: Double = 2) -> BallPlacement {
    let edge: Edge = cx - frame.x < frame.x + frame.w - cx ? .left : .right
    let usable = max(frame.h - size - 2 * inset, 1)
    let f = (cy - size / 2 - frame.y - inset) / usable
    return BallPlacement(edge: edge, fraction: f, displayId: displayId)
  }
}
