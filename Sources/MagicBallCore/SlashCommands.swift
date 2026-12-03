import Foundation

public struct SlashCommand: Equatable, Sendable, Identifiable {
  public enum Source: Equatable, Sendable { case builtin, agent }
  public var name: String
  public var description: String
  public var source: Source
  public var id: String { "\(source)-\(name)" }
  public init(name: String, description: String, source: Source) {
    self.name = name; self.description = description; self.source = source
  }
}

/// tama's own commands. Anything else that starts with `/` is passed to
/// the agent unchanged, so agent commands (Kiro skills, for example) work.
public enum BuiltinCommand: Equatable, Sendable {
  case new(prompt: String?)
  case agent(AgentKind)
  case access(AccessMode)
  case profile(String)
  case doctor
  /// `/prompt` toggles prompt-creator mode; `/prompt <task>` starts one.
  case prompt(String?)
  case help
}

public enum SlashCommands {
  public static let builtins: [SlashCommand] = [
    SlashCommand(name: "new", description: "Start a new conversation (optionally with a message)", source: .builtin),
    SlashCommand(name: "agent", description: "Switch agent: /agent kiro | codex", source: .builtin),
    SlashCommand(name: "read", description: "Read-only access for the next requests", source: .builtin),
    SlashCommand(name: "full", description: "Full access for the next requests", source: .builtin),
    SlashCommand(name: "profile", description: "Switch profile: /profile <name>", source: .builtin),
    SlashCommand(name: "prompt", description: "Prompt creator: interviews you, then writes a prompt for an AI agent", source: .builtin),
    SlashCommand(name: "doctor", description: "Check tama's setup and fix problems with an agent", source: .builtin),
    SlashCommand(name: "help", description: "List commands", source: .builtin),
  ]

  /// Parses a tama command. Returns nil for normal text and agent commands.
  public static func parseBuiltin(_ text: String) -> BuiltinCommand? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("/") else { return nil }
    let parts = trimmed.dropFirst().split(separator: " ", maxSplits: 1).map(String.init)
    guard let name = parts.first?.lowercased() else { return nil }
    let arg = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : nil
    switch name {
    case "new": return .new(prompt: arg?.isEmpty == false ? arg : nil)
    case "agent":
      guard let arg, let kind = AgentKind.allCases.first(where: { $0.rawValue == arg.lowercased() || $0.displayName.lowercased() == arg.lowercased() }) else { return nil }
      return .agent(kind)
    case "read": return .access(.readOnly)
    case "full": return .access(.full)
    case "profile":
      guard let arg, !arg.isEmpty else { return nil }
      return .profile(arg)
    case "doctor": return .doctor
    case "prompt": return .prompt(arg?.isEmpty == false ? arg : nil)
    case "help": return .help
    default: return nil
    }
  }

  /// The word being typed after a leading `/`, or nil when not typing a command name.
  public static func activeQuery(_ text: String) -> String? {
    guard text.hasPrefix("/"), !text.contains(" "), !text.contains("\n") else { return nil }
    return String(text.dropFirst()).lowercased()
  }

  public static func suggestions(for query: String, commands: [SlashCommand], limit: Int = 8) -> [SlashCommand] {
    let visible = commands.filter { !$0.name.hasPrefix(".") }
    if query.isEmpty { return Array(visible.prefix(limit)) }
    let prefix = visible.filter { $0.name.lowercased().hasPrefix(query) }
    let contains = visible.filter { !$0.name.lowercased().hasPrefix(query) && $0.name.lowercased().contains(query) }
    return Array((prefix + contains).prefix(limit))
  }
}
