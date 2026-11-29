import Foundation

/// Line parsers for agent protocols. Pure: one line in, one event out.

public enum CodexEvent: Equatable, Sendable {
  case threadStarted(id: String)
  case message(text: String)
  case commandStarted(command: String)
  case turnCompleted
  case failed(message: String)
}

public enum CodexParser {
  public static func parse(_ line: String) -> CodexEvent? {
    guard let data = line.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let type = obj["type"] as? String else { return nil }
    switch type {
    case "thread.started":
      return (obj["thread_id"] as? String).map { .threadStarted(id: $0) }
    case "item.completed", "item.started":
      guard let item = obj["item"] as? [String: Any], let itemType = item["type"] as? String else { return nil }
      if type == "item.completed", itemType == "agent_message", let text = item["text"] as? String { return .message(text: text) }
      if type == "item.started", itemType == "command_execution", let cmd = item["command"] as? String { return .commandStarted(command: cmd) }
      return nil
    case "turn.completed": return .turnCompleted
    case "turn.failed":
      let err = (obj["error"] as? [String: Any])?["message"] as? String ?? "Codex failed"
      return .failed(message: err)
    case "error":
      // Reconnect notices are also sent as "error"; only turn.failed is final.
      return nil
    default: return nil
    }
  }
}

/// Agent Client Protocol (JSON-RPC 2.0, one JSON object per line).
public enum AcpMessage: Sendable {
  case response(id: Int, result: [String: AnySendable]?, error: String?)
  case textChunk(sessionId: String, text: String)
  case toolCall(sessionId: String, toolCallId: String, title: String, kind: String?)
  case commands(sessionId: String, commands: [SlashCommand])
  case permission(requestId: AnySendable, sessionId: String, toolCallId: String?, title: String, kind: String?, options: [AcpPermissionOption])
  case otherRequest(requestId: AnySendable, method: String)
  case ignored
}

public struct AcpPermissionOption: Equatable, Sendable {
  public var optionId: String
  public var kind: String
  public init(optionId: String, kind: String) { self.optionId = optionId; self.kind = kind }
}

/// Wrapper so JSON values can cross concurrency boundaries.
public struct AnySendable: @unchecked Sendable, CustomStringConvertible {
  public let value: Any
  public init(_ value: Any) { self.value = value }
  public var description: String { "\(value)" }
}

public enum AcpParser {
  public static func parse(_ line: String) -> AcpMessage {
    guard let data = line.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .ignored }
    let method = obj["method"] as? String
    if method == nil, let id = obj["id"] as? Int {
      let error = (obj["error"] as? [String: Any]).map { e in (e["message"] as? String) ?? "\(e)" }
      let result = (obj["result"] as? [String: Any])?.mapValues(AnySendable.init)
      return .response(id: id, result: result, error: error)
    }
    guard let method else { return .ignored }
    let params = obj["params"] as? [String: Any] ?? [:]
    if method == "session/update" {
      guard let sessionId = params["sessionId"] as? String, let update = params["update"] as? [String: Any],
            let kind = update["sessionUpdate"] as? String else { return .ignored }
      switch kind {
      case "agent_message_chunk":
        guard let content = update["content"] as? [String: Any], content["type"] as? String == "text",
              let text = content["text"] as? String else { return .ignored }
        return .textChunk(sessionId: sessionId, text: text)
      case "tool_call":
        return .toolCall(sessionId: sessionId, toolCallId: update["toolCallId"] as? String ?? "", title: update["title"] as? String ?? "", kind: update["kind"] as? String)
      case "available_commands_update":
        let list = (update["availableCommands"] as? [[String: Any]] ?? []).compactMap { c -> SlashCommand? in
          guard let name = c["name"] as? String else { return nil }
          return SlashCommand(name: name, description: c["description"] as? String ?? "", source: .agent)
        }
        return .commands(sessionId: sessionId, commands: list)
      default: return .ignored
      }
    }
    if let id = obj["id"] {
      if method == "session/request_permission" {
        let tool = params["toolCall"] as? [String: Any] ?? [:]
        let options = (params["options"] as? [[String: Any]] ?? []).compactMap { o -> AcpPermissionOption? in
          guard let oid = o["optionId"] as? String, let kind = o["kind"] as? String else { return nil }
          return AcpPermissionOption(optionId: oid, kind: kind)
        }
        return .permission(requestId: AnySendable(id), sessionId: params["sessionId"] as? String ?? "",
                           toolCallId: tool["toolCallId"] as? String, title: tool["title"] as? String ?? "",
                           kind: tool["kind"] as? String, options: options)
      }
      return .otherRequest(requestId: AnySendable(id), method: method)
    }
    return .ignored
  }

  /// Picks the option matching the decision, preferring "once" over "always".
  public static func option(for allow: Bool, always: Bool = false, in options: [AcpPermissionOption]) -> AcpPermissionOption? {
    let wanted = allow ? (always ? ["allow_always", "allow_once"] : ["allow_once", "allow_always"])
                       : ["reject_once", "reject_always"]
    for kind in wanted { if let o = options.first(where: { $0.kind == kind }) { return o } }
    return nil
  }

  /// Agent modes (Kiro agents/profiles) from a session/new result.
  public static func modes(from result: [String: AnySendable]?) -> [(id: String, name: String)] {
    guard let modes = result?["modes"]?.value as? [String: Any],
          let list = modes["availableModes"] as? [[String: Any]] else { return [] }
    return list.compactMap { m in
      guard let id = m["id"] as? String else { return nil }
      return (id, m["name"] as? String ?? id)
    }
  }
}
