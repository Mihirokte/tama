import Foundation

/// Prompt-creator mode: the agent interviews the user about a task, using the
/// user's agent memory files for context, and finishes with one prompt for an
/// AI agent. Pure: building instructions, choosing memory snippets, parsing
/// replies, and deciding when to stop.
public enum PromptCraft {
  /// Readiness at or above this means "enough detail: write the prompt".
  public static let readyThreshold = 85
  /// After this many question rounds the agent must write the prompt anyway.
  public static let maxRounds = 3

  public struct MemoryFile: Equatable, Sendable {
    public var path: String
    public var source: String   // "Kiro", "Claude", "Codex", "Project"…
    public var text: String
    public init(path: String, source: String, text: String) { self.path = path; self.source = source; self.text = text }
  }

  public enum Turn: Equatable, Sendable {
    case questions([String], readiness: Int?)
    case final(String)
    case other(String)
  }

  // MARK: memory

  static let stop: Set<String> = ["the", "and", "for", "with", "that", "this", "from", "into", "your", "you", "are", "was",
    "have", "has", "will", "can", "should", "want", "need", "make", "like", "just", "about", "what", "when", "then", "them",
    "they", "there", "their", "also", "some", "all", "any", "how", "our", "out", "not", "but", "use", "using", "get", "let"]

  static func words(_ s: String) -> [String] {
    s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 2 && !stop.contains($0) }
  }

  /// Picks the memory passages most related to the task, within `budget`
  /// characters. Files are split into paragraphs; each paragraph is scored by
  /// how many task words it shares (rare words count more). Always-on rule
  /// files (preferences, steering) get a small boost.
  public static func digest(task: String, files: [MemoryFile], budget: Int = 6000) -> (text: String, used: [String]) {
    let taskWords = Set(words(task))
    guard !files.isEmpty else { return ("", []) }
    var df: [String: Int] = [:]
    var paras: [(file: MemoryFile, text: String, ws: Set<String>)] = []
    for f in files {
      for p in f.text.components(separatedBy: "\n\n") {
        let t = p.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 20, !t.hasPrefix("<!--") else { continue }
        let ws = Set(words(t))
        ws.forEach { df[$0, default: 0] += 1 }
        paras.append((f, String(t.prefix(1200)), ws))
      }
    }
    let n = Double(max(paras.count, 1))
    func score(_ p: (file: MemoryFile, text: String, ws: Set<String>)) -> Double {
      var s = 0.0
      for w in p.ws.intersection(taskWords) { s += log(1 + n / Double(df[w] ?? 1)) }
      let name = (p.file.path as NSString).lastPathComponent.lowercased()
      if name.contains("preference") || name.contains("steering") || p.file.path.contains("/steering/") { s += 0.6 }
      return s
    }
    let ranked = paras.map { ($0, score($0)) }.filter { $0.1 > 0.5 }.sorted { $0.1 > $1.1 }
    var out: [String] = [], used: [String] = [], size = 0
    for (p, _) in ranked {
      let block = "[\(p.file.source): \(p.file.path)]\n\(p.text)"
      if size + block.count > budget { continue }
      out.append(block); size += block.count
      if !used.contains(p.file.path) { used.append(p.file.path) }
    }
    return (out.joined(separator: "\n\n"), used)
  }

  // MARK: instructions

  /// Whether the first reply must be questions: yes, unless the task is
  /// already detailed or the user asked to skip questions.
  public static func mustAsk(_ task: String) -> Bool {
    let t = task.lowercased()
    if t.contains("no questions") || t.contains("don't ask") || t.contains("dont ask") { return false }
    return task.split(whereSeparator: { $0.isWhitespace }).count < 60
  }

  public static func firstPrompt(task: String, digest: String, otherFiles: [String]) -> String {
    let ask = mustAsk(task)
    var s = """
    You are tama's prompt creator. The user describes a task. Your job is NOT to do the task. Your job is to interview the user briefly and then write one excellent prompt that the user will paste into an AI coding or task agent (Claude Code, Codex, Kiro, Cursor, or similar).

    How to work:
    1. Use the memory below (the user's own agent memory files) to fill in what you can: their preferences, projects, tools, conventions. Don't ask about things the memory already answers. You may read the other listed files if they look relevant; read only, never change anything, and never run the task.
    2. If important details are missing, ask at most 3 short, specific questions per round, most important first. Prefer questions with concrete options ("A or B?"). Ask about: the goal and what "done" looks like, scope and what must not change, the project or files involved, constraints (stack, style, deadlines, safety), and how to verify the result.
    3. Rate how ready you are to write a great prompt, 0-100. If readiness is \(readyThreshold) or more, or the user says they're done, write the final prompt instead of asking.
    \(ask ? "4. This is your first reply and the task is short: you MUST ask questions now (readiness at most 80), even if memory fills a lot in. Confirm the key assumptions you'd otherwise make, as quick options the user can pick." : "4. The task is already detailed or the user asked for no questions: write the final prompt now unless something critical is missing.")

    Reply in exactly one of these two formats, nothing else:

    READINESS: <0-100>
    QUESTIONS:
    1. <question>
    2. <question>

    or

    READINESS: 100
    <<<PROMPT
    <the final prompt>
    PROMPT>>>

    The final prompt must be self-contained, written to the agent in the second person, and include: the goal; relevant context from memory and the user's answers (project paths, stack, preferences); the concrete steps or requirements; constraints and what not to touch; how to verify (tests, checks, expected output); and what to report back. State any assumptions you made. No preamble before <<<PROMPT.

    The user's task:
    \(task)
    """
    if !digest.isEmpty { s += "\n\nRelevant memory (from the user's agent memory files):\n\n\(digest)" }
    if !otherFiles.isEmpty { s += "\n\nOther memory files you may read if relevant:\n" + otherFiles.prefix(40).map { "- \($0)" }.joined(separator: "\n") }
    return s
  }

  /// True when the user signals "stop asking, write it".
  public static func wantsFinal(_ text: String) -> Bool {
    let t = " " + text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) + " "
    // "done" alone counts; "it should be done by Friday" doesn't.
    if t.split(separator: " ").count <= 3, t.contains(" done ") { return true }
    let cues = ["that's it", "thats it", "that's all", "thats all", "just write", "write it", "write the prompt",
                "generate the prompt", "give me the prompt", "no more questions", "skip ", " skip", "good enough", "go ahead", "nothing else"]
    return cues.contains { t.contains($0) }
  }

  /// Wraps the user's answers for the next round.
  public static func answerPrompt(_ answer: String, roundsAsked: Int) -> String {
    if wantsFinal(answer) || roundsAsked >= maxRounds {
      return "My answers: \(answer)\n\nThat's enough questions. Write the final prompt now, in the <<<PROMPT … PROMPT>>> format. Make reasonable assumptions for anything still open and list them in the prompt."
    }
    return "My answers: \(answer)\n\nThis was question round \(roundsAsked) of at most \(maxRounds). Ask more only if readiness is still below \(readyThreshold); otherwise write the final prompt."
  }

  // MARK: parsing

  public static func parse(_ reply: String) -> Turn {
    if let start = reply.range(of: "<<<PROMPT") {
      let rest = reply[start.upperBound...]
      let body = rest.range(of: "PROMPT>>>").map { rest[..<$0.lowerBound] } ?? rest
      let p = body.trimmingCharacters(in: .whitespacesAndNewlines)
      if !p.isEmpty { return .final(p) }
    }
    let readiness = reply.range(of: #"READINESS:\s*(\d{1,3})"#, options: .regularExpression).flatMap { r -> Int? in
      Int(reply[r].filter(\.isNumber))
    }
    var qs: [String] = []
    if let r = reply.range(of: "QUESTIONS:") {
      for line in reply[r.upperBound...].split(whereSeparator: \.isNewline) {
        let l = line.trimmingCharacters(in: .whitespaces)
        if let m = l.range(of: #"^(\d+[\.\)]|[-•*])\s+"#, options: .regularExpression) {
          qs.append(String(l[m.upperBound...]))
        } else if !qs.isEmpty, !l.isEmpty {
          qs[qs.count - 1] += " " + l
        }
      }
    }
    if !qs.isEmpty { return .questions(Array(qs.prefix(5)), readiness: readiness) }
    return .other(reply.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}
