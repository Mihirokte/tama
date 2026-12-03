import Foundation
import MagicBallCore

/// Reads the user's AI-agent memory and rules files, read-only, for the
/// prompt creator. Built-in locations cover Kiro, Claude Code, Codex, Gemini
/// and Cursor. More folders or files can be listed, one path per line, in
/// ~/Library/Application Support/MagicBall/memory-sources.txt.
enum MemoryScanner {
  static let extraSourcesURL = appSupportDir.appendingPathComponent("memory-sources.txt")
  static let maxFileBytes = 200_000
  static let maxFiles = 200

  struct Source { var name: String; var path: String; var recursive: Bool }

  static func sources(codexHome: String?) -> [Source] {
    var s: [Source] = [
      Source(name: "Kiro", path: "~/.kiro/steering", recursive: false),
      Source(name: "Kiro", path: "~/.kiro/memory", recursive: true),
      Source(name: "Kiro", path: "~/.kiro/crew/workspace/memory", recursive: true),
      Source(name: "Kiro", path: "~/.kiro/crew/workspace/knowledge", recursive: true),
      Source(name: "Claude", path: "~/.claude/CLAUDE.md", recursive: false),
      Source(name: "Claude", path: "~/.claude/rules", recursive: false),
      Source(name: "Claude", path: "~/.claude/projects", recursive: true),  // only */memory/*.md, see below
      Source(name: "Codex", path: "~/.codex/AGENTS.md", recursive: false),
      Source(name: "Codex", path: "~/.codex/memories", recursive: true),
      Source(name: "Gemini", path: "~/.gemini/GEMINI.md", recursive: false),
      Source(name: "Cursor", path: "~/.cursor/rules", recursive: true),
    ]
    if let h = codexHome { s.append(Source(name: "Codex", path: "\(h)/AGENTS.md", recursive: false)) }
    if let extra = try? String(contentsOf: extraSourcesURL, encoding: .utf8) {
      for line in extra.split(whereSeparator: \.isNewline) {
        let p = line.trimmingCharacters(in: .whitespaces)
        if !p.isEmpty, !p.hasPrefix("#") { s.append(Source(name: "Custom", path: p, recursive: true)) }
      }
    }
    return s
  }

  /// Memory files, newest first. Text files only (.md, .txt, .mdc).
  static func scan(codexHome: String?) -> [PromptCraft.MemoryFile] {
    let fm = FileManager.default
    var found: [(PromptCraft.MemoryFile, Date)] = []
    var seen = Set<String>()
    func add(_ path: String, _ source: String) {
      guard found.count < maxFiles, !seen.contains(path) else { return }
      let ext = (path as NSString).pathExtension.lowercased()
      guard ["md", "txt", "mdc"].contains(ext),
            let attrs = try? fm.attributesOfItem(atPath: path),
            let size = attrs[.size] as? Int, size > 0, size <= maxFileBytes,
            let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
      seen.insert(path)
      found.append((PromptCraft.MemoryFile(path: path, source: source, text: text), attrs[.modificationDate] as? Date ?? .distantPast))
    }
    for src in sources(codexHome: codexHome) {
      let path = (src.path as NSString).expandingTildeInPath
      var isDir: ObjCBool = false
      guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
      if !isDir.boolValue { add(path, src.name); continue }
      if src.recursive, let e = fm.enumerator(atPath: path) {
        while let rel = e.nextObject() as? String {
          if e.level > 5 { e.skipDescendants(); continue }
          // In ~/.claude/projects only the memory folders hold memory.
          if src.path.hasSuffix(".claude/projects"), !rel.contains("/memory/") { continue }
          add("\(path)/\(rel)", src.name)
        }
      } else if let items = try? fm.contentsOfDirectory(atPath: path) {
        items.sorted().forEach { add("\(path)/\($0)", src.name) }
      }
    }
    return found.sorted { $0.1 > $1.1 }.map(\.0)
  }
}
