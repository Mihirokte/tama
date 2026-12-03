import Foundation

public enum AgentKind: String, Codable, CaseIterable, Sendable {
  case kiro, codex

  public var displayName: String {
    switch self {
    case .kiro: "Kiro"
    case .codex: "Codex"
    }
  }
}

public enum AccessMode: String, Codable, CaseIterable, Sendable {
  case readOnly, full

  public var displayName: String {
    switch self {
    case .readOnly: "Read only"
    case .full: "Full access"
    }
  }
}

public enum VoiceEngineKind: String, Codable, CaseIterable, Sendable {
  case wispr, apple

  public var displayName: String {
    switch self {
    case .wispr: "Wispr Flow"
    case .apple: "Apple on-device"
    }
  }
}

/// A named preset: which agent, which of the agent's own modes, extra
/// instructions, and the access level. Lets "Quick answer" and "Engineer"
/// behave differently without the user re-picking every setting.
public struct Profile: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  public var name: String
  public var agent: AgentKind
  /// Agent-native profile, e.g. a Kiro mode/agent id from ACP configOptions.
  public var agentMode: String?
  public var instructions: String
  public var access: AccessMode

  public init(id: String, name: String, agent: AgentKind, agentMode: String? = nil, instructions: String, access: AccessMode) {
    self.id = id; self.name = name; self.agent = agent; self.agentMode = agentMode
    self.instructions = instructions; self.access = access
  }

  public static let defaults: [Profile] = [
    Profile(
      id: "quick", name: "Quick answer", agent: .kiro,
      instructions: "You are answering a quick question asked from a floating assistant. Answer in under 120 words unless asked for more. Prefer facts from this Mac when the question is about the system.",
      access: .readOnly),
    Profile(
      id: "engineer", name: "Engineer", agent: .kiro,
      instructions: "You are running a task started from a floating assistant. Work step by step and finish with a short summary of what you did.",
      access: .full),
  ]
}

public enum JobStatus: String, Codable, Sendable {
  case queued, running, needsApproval, done, failed, cancelled

  public var isActive: Bool { self == .queued || self == .running || self == .needsApproval }
  public var isFinished: Bool { !isActive }
}

/// One request sent to an agent, and its answer.
public struct Job: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var conversationId: UUID
  public var prompt: String
  public var answer: String
  public var status: JobStatus
  public var createdAt: Date
  public var startedAt: Date?
  public var finishedAt: Date?
  public var error: String?
  public var read: Bool

  public init(id: UUID = UUID(), conversationId: UUID, prompt: String, createdAt: Date = Date()) {
    self.id = id; self.conversationId = conversationId; self.prompt = prompt
    self.answer = ""; self.status = .queued; self.createdAt = createdAt; self.read = false
  }
}

/// A sequence of jobs sharing one agent session, so follow-ups keep context.
public struct Conversation: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var title: String
  public var agent: AgentKind
  public var profileId: String
  public var access: AccessMode
  public var cwd: String
  /// ACP sessionId or Codex thread id, once the agent has created one.
  public var agentSessionId: String?
  public var createdAt: Date
  public var updatedAt: Date
  /// Set when the auto-cleaner archives it. The agent's own session is deleted then.
  public var archivedAt: Date?
  /// The user chose to keep it; never auto-cleaned.
  public var keep: Bool?
  /// Kiro agent or workflow mode used for it, if any.
  public var agentMode: String?
  /// The agent did more than read (an edit, or a command that needed approval).
  public var tookActions: Bool?
  /// "prompt" for the prompt creator; nil for a normal conversation.
  public var kind: String?
  public var isPromptCreator: Bool { kind == "prompt" }

  public init(id: UUID = UUID(), title: String, agent: AgentKind, profileId: String, access: AccessMode, cwd: String, createdAt: Date = Date()) {
    self.id = id; self.title = title; self.agent = agent; self.profileId = profileId
    self.access = access; self.cwd = cwd; self.createdAt = createdAt; self.updatedAt = createdAt
  }

  public static func title(from prompt: String) -> String {
    let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? prompt
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    return trimmed.count > 48 ? String(trimmed.prefix(47)) + "…" : trimmed
  }
}

/// A permission request from an agent that the user must answer.
public struct ApprovalRequest: Equatable, Identifiable, Sendable {
  public var id: String
  public var jobId: UUID
  public var title: String
  public var reason: String
  public init(id: String, jobId: UUID, title: String, reason: String) {
    self.id = id; self.jobId = jobId; self.title = title; self.reason = reason
  }
}
