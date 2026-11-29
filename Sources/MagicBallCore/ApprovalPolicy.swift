import Foundation

/// Decides what to do with an agent's permission request.
///
/// Agents (Kiro over ACP, for example) ask permission for every shell command,
/// even `ls`. tama answers reads itself and asks the user only for actions
/// that change or destroy things.
public enum ApprovalPolicy {
  public enum Risk: Equatable, Sendable {
    case read        // inspects only
    case write       // creates or edits, recoverable
    case destructive // deletes, kills, pushes, installs, escalates
    case unknown     // cannot classify safely
  }

  public enum Decision: Equatable, Sendable {
    case allow
    case ask(reason: String)
    case deny(reason: String)
  }

  public static func decide(kind: String?, title: String, access: AccessMode) -> Decision {
    let risk = classify(kind: kind, title: title)
    switch (access, risk) {
    case (_, .read): return .allow
    case (.readOnly, .write): return .deny(reason: "Read-only mode blocks changes")
    case (.readOnly, .destructive): return .deny(reason: "Read-only mode blocks destructive actions")
    case (.readOnly, .unknown): return .ask(reason: "tama can't tell whether this only reads")
    case (.full, .write): return .allow
    case (.full, .destructive): return .ask(reason: "This can delete or change things that are hard to undo")
    case (.full, .unknown): return .ask(reason: "tama can't tell what this does")
    }
  }

  /// ACP tool kinds: read, edit, delete, move, search, execute, think, fetch, switch_mode, other.
  public static func classify(kind: String?, title: String) -> Risk {
    switch kind {
    case "read", "search", "think", "fetch": return .read
    case "edit": return .write
    case "delete", "move": return .destructive
    case "execute", nil, "": return classifyCommand(title)
    default: return .unknown
    }
  }

  static let readCommands: Set<String> = [
    "ls", "cat", "head", "tail", "wc", "pwd", "whoami", "id", "date", "uname", "sw_vers", "hostname",
    "ps", "lsof", "df", "du", "grep", "egrep", "rg", "which", "type", "file", "stat", "echo", "printf",
    "env", "printenv", "uptime", "vm_stat", "top", "netstat", "ifconfig", "ipconfig", "scutil",
    "system_profiler", "mdfind", "mdls", "less", "more", "sort", "uniq", "cut", "tr", "jq", "diff",
    "basename", "dirname", "realpath", "readlink", "tree", "nproc", "arch", "sysctl", "pmset",
    "defaults", "networksetup", "log", "ping", "dig", "nslookup", "host", "lipo", "otool", "codesign",
    "sqlite3", "plutil", "xcodebuild", "swift", "node", "python3", "brew", "git", "find", "awk", "sed",
    "tailscale", "launchctl", "true", "test", "[",
  ]

  static let destructiveCommands: Set<String> = [
    "rm", "rmdir", "kill", "killall", "pkill", "sudo", "su", "dd", "mkfs", "diskutil", "shutdown",
    "reboot", "halt", "chown", "chmod", "chflags", "srm", "shred", "truncate", "crontab", "osascript",
    "security", "tccutil", "csrutil", "nvram", "spctl",
  ]

  static let writeCommands: Set<String> = [
    "mkdir", "touch", "cp", "mv", "ln", "tee", "npm", "pnpm", "yarn", "bun", "pip", "pip3", "cargo",
    "make", "open", "say", "curl", "wget", "tar", "zip", "unzip", "ditto", "install", "patch",
  ]

  /// Classifies a shell command line. Any segment that is destructive makes the
  /// whole line destructive; any unknown segment makes it unknown.
  public static func classifyCommand(_ line: String) -> Risk {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return .unknown }
    // Command substitution and eval can hide anything.
    if trimmed.contains("$(") || trimmed.contains("`") { return .unknown }
    if containsOutputRedirect(trimmed) { return worst(.write, segmentsRisk(trimmed)) }
    return segmentsRisk(trimmed)
  }

  static func segmentsRisk(_ line: String) -> Risk {
    var result: Risk = .read
    for segment in splitSegments(line) {
      result = worst(result, segmentRisk(segment))
    }
    return result
  }

  static func segmentRisk(_ segment: String) -> Risk {
    var words = tokenize(segment)
    // Skip leading environment assignments (FOO=bar cmd).
    while let first = words.first, first.contains("="), !first.hasPrefix("-"), first.first?.isLetter == true {
      words.removeFirst()
    }
    guard let rawCommand = words.first else { return .read }
    let command = (rawCommand as NSString).lastPathComponent
    let args = Array(words.dropFirst())

    if ["sh", "bash", "zsh", "eval", "exec", "xargs", "env"].contains(command), command != "env" || !args.isEmpty {
      if command == "env" { return segmentRisk(args.joined(separator: " ")) }
      return .unknown
    }
    if destructiveCommands.contains(command) {
      if command == "kill", args.first == "-0" { return .read }
      return .destructive
    }
    switch command {
    case "git": return gitRisk(args)
    case "find":
      return args.contains(where: { ["-delete", "-exec", "-execdir", "-ok"].contains($0) }) ? .destructive : .read
    case "sed": return args.contains(where: { $0.hasPrefix("-i") }) ? .write : .read
    case "defaults": return args.first.map { ["read", "domains", "find", "export"].contains($0) } ?? true ? .read : .write
    case "launchctl": return args.first.map { ["list", "print", "blame", "dumpstate"].contains($0) } ?? true ? .read : .destructive
    case "brew": return args.first.map { ["list", "info", "search", "config", "doctor", "outdated", "--version", "deps"].contains($0) } ?? true ? .read : .write
    case "sysctl": return args.contains("-w") || args.contains(where: { $0.contains("=") }) ? .destructive : .read
    case "networksetup": return args.allSatisfy { !$0.hasPrefix("-set") && !$0.hasPrefix("-remove") && !$0.hasPrefix("-delete") } ? .read : .destructive
    case "pmset": return args.first == "-g" ? .read : .destructive
    case "tailscale": return args.first.map { ["status", "ip", "ping", "netcheck", "version", "whois"].contains($0) } ?? true ? .read : .write
    case "sqlite3": return args.contains("-readonly") ? .read : .unknown
    case "node", "python3", "swift", "xcodebuild", "awk", "log", "codesign":
      if command == "node" || command == "python3" { return args.isEmpty || args == ["--version"] ? .read : .unknown }
      if command == "awk" { return segment.contains("system(") ? .unknown : .read }
      if command == "codesign" { return args.contains(where: { ["-d", "-dv", "-dvv", "--display", "-v", "--verify"].contains($0) }) ? .read : .write }
      if command == "log" { return args.first == "show" || args.first == "stream" ? .read : .unknown }
      return args.contains("-version") || args.contains("--version") || args.contains("-showsdks") ? .read : .write
    case "curl":
      let mutating = args.contains(where: { ["-X", "-d", "--data", "-F", "--form", "-T", "--upload-file", "-o", "-O", "--output"].contains($0) || $0.hasPrefix("--data") })
      return mutating ? .write : .read
    default: break
    }
    if readCommands.contains(command) { return .read }
    if writeCommands.contains(command) { return .write }
    return .unknown
  }

  static func gitRisk(_ args: [String]) -> Risk {
    // Skip global options like -C <dir>.
    var rest = args[...]
    while let first = rest.first, first.hasPrefix("-") {
      rest = rest.dropFirst()
      if first == "-C" || first == "-c" { rest = rest.dropFirst() }
    }
    guard let sub = rest.first else { return .read }
    let subArgs = Array(rest.dropFirst())
    let reads: Set<String> = ["status", "log", "diff", "show", "blame", "rev-parse", "ls-files", "describe", "shortlog", "grep", "reflog", "cat-file", "for-each-ref", "whatchanged", "version", "help"]
    if reads.contains(sub) { return .read }
    switch sub {
    case "branch", "tag", "remote", "stash", "config", "worktree":
      let listing = subArgs.isEmpty || subArgs.allSatisfy { ["-a", "-r", "-v", "-vv", "--list", "-l", "list", "--get", "--show-current", "show"].contains($0) || $0.hasPrefix("--get") }
      if listing { return .read }
      return subArgs.contains(where: { ["-D", "-d", "--delete", "remove", "rm", "drop", "clear", "prune"].contains($0) }) ? .destructive : .write
    case "push", "reset", "clean", "rebase", "filter-branch", "filter-repo", "gc", "prune", "update-ref", "restore":
      return .destructive
    case "checkout", "switch":
      return subArgs.contains("--") || subArgs.contains("-f") || subArgs.contains("--force") || subArgs.contains(".") ? .destructive : .write
    case "fetch": return .read
    default: return .write
    }
  }

  static func worst(_ a: Risk, _ b: Risk) -> Risk {
    func rank(_ r: Risk) -> Int {
      switch r { case .read: 0; case .write: 1; case .unknown: 2; case .destructive: 3 }
    }
    return rank(a) >= rank(b) ? a : b
  }

  /// Splits on `;`, `&&`, `||` and `|`, outside quotes.
  static func splitSegments(_ line: String) -> [String] {
    var segments: [String] = []
    var current = ""
    var quote: Character?
    var chars = Array(line)
    var i = 0
    while i < chars.count {
      let c = chars[i]
      if let q = quote {
        current.append(c)
        if c == q { quote = nil }
      } else if c == "'" || c == "\"" {
        quote = c; current.append(c)
      } else if c == "&", (i > 0 && chars[i - 1] == ">") || (i + 1 < chars.count && chars[i + 1] == ">") {
        current.append(c)  // 2>&1 and &> are redirects, not separators
      } else if c == ";" || c == "|" || c == "&" || c == "\n" {
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { segments.append(current) }
        current = ""
        if i + 1 < chars.count, chars[i + 1] == c { i += 1 }
      } else {
        current.append(c)
      }
      i += 1
    }
    if !current.trimmingCharacters(in: .whitespaces).isEmpty { segments.append(current) }
    chars.removeAll()
    return segments
  }

  static func tokenize(_ segment: String) -> [String] {
    var words: [String] = []
    var current = ""
    var quote: Character?
    for c in segment {
      if let q = quote {
        if c == q { quote = nil } else { current.append(c) }
      } else if c == "'" || c == "\"" {
        quote = c
      } else if c == " " || c == "\t" {
        if !current.isEmpty { words.append(current); current = "" }
      } else {
        current.append(c)
      }
    }
    if !current.isEmpty { words.append(current) }
    return words
  }

  /// True for `>` or `>>` outside quotes, except `2>&1`-style descriptor
  /// duplication and redirects to /dev/null.
  static func containsOutputRedirect(_ line: String) -> Bool {
    var quote: Character?
    let chars = Array(line)
    for (i, c) in chars.enumerated() {
      if let q = quote { if c == q { quote = nil }; continue }
      if c == "'" || c == "\"" { quote = c; continue }
      guard c == ">" else { continue }
      if i + 1 < chars.count, chars[i + 1] == "&" { continue }
      var j = i + 1
      while j < chars.count, chars[j] == ">" || chars[j] == " " { j += 1 }
      let target = String(chars[j...]).split(separator: " ").first.map(String.init) ?? ""
      if target == "/dev/null" { continue }
      return true
    }
    return false
  }
}
