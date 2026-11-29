import AppKit
import Foundation
import MagicBallCore

// MARK: - Discovery

/// Finds agent CLIs in the usual install folders and checks their sign-in.
enum AgentDiscovery {
  static func discover(into model: AppModel) {
    for kind in AgentKind.allCases {
      var status = AgentStatus()
      status.path = findExecutable(kind.binaryName)
      if kind == .codex, let path = status.path, let home = codexHome(binary: path) {
        status.environment["CODEX_HOME"] = home
        status.note = "Codex sign-in found in \(home)"
      }
      model.agentStatus[kind] = status
      guard let path = status.path else { log("discovery: \(kind.rawValue) not installed"); continue }
      let args = kind == .kiro ? ["whoami"] : ["login", "status"]
      runQuick(path, args, env: status.environment) { code, _ in
        model.agentStatus[kind]?.signedIn = code == 0
        log("discovery: \(kind.rawValue) at \(path) signedIn=\(code == 0)")
      }
    }
  }

  /// Where Codex keeps its sign-in. Codex reads `CODEX_HOME` (default
  /// `~/.codex`), but GUI apps don't inherit shell variables, so look for its
  /// `auth.json` in the default folder first, then next to the binary.
  static func codexHome(binary: String) -> String? {
    let fm = FileManager.default
    let candidates = ["\(homeDir)/.codex", (binary as NSString).deletingLastPathComponent]
    if fm.fileExists(atPath: "\(candidates[0])/auth.json") { return nil }  // default works as-is
    return candidates.dropFirst().first { fm.fileExists(atPath: "\($0)/auth.json") }
  }
}

extension AgentKind {
  var binaryName: String { self == .kiro ? "kiro-cli" : "codex" }
}

// MARK: - ACP connection (JSON-RPC over stdio)

final class AcpConnection {
  private let process = Process()
  private var stdin: FileHandle?
  private var reader: LineReader?
  private var nextId = 1
  private var pending: [Int: ([String: AnySendable]?, String?) -> Void] = [:]
  var onMessage: (AcpMessage) -> Void = { _ in }
  var onExit: () -> Void = {}
  private(set) var alive = false
  let createdAt = Date()

  func start(path: String, args: [String], cwd: String, env: [String: String]) throws {
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.currentDirectoryURL = URL(fileURLWithPath: cwd)
    process.environment = childEnvironment(extra: env)
    let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
    process.standardInput = inPipe; process.standardOutput = outPipe; process.standardError = errPipe
    errPipe.fileHandleForReading.readabilityHandler = { h in _ = h.availableData }
    process.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.handleExit() } }
    try process.run()
    alive = true
    stdin = inPipe.fileHandleForWriting
    reader = LineReader(handle: outPipe.fileHandleForReading, onLine: { [weak self] line in self?.handle(line) }, onEOF: {})
  }

  private func handleExit() {
    guard alive else { return }
    alive = false
    for (_, cb) in pending { cb(nil, "Agent process exited") }
    pending.removeAll()
    onExit()
  }

  private func handle(_ line: String) {
    let msg = AcpParser.parse(line)
    if case let .response(id, result, error) = msg, let cb = pending.removeValue(forKey: id) {
      cb(result, error); return
    }
    onMessage(msg)
  }

  private func write(_ obj: [String: Any]) {
    guard alive, let stdin, let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
    stdin.write(data + Data([0x0A]))
  }

  func request(_ method: String, _ params: [String: Any], _ cb: @escaping ([String: AnySendable]?, String?) -> Void) {
    let id = nextId; nextId += 1
    pending[id] = cb
    write(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
  }

  func notify(_ method: String, _ params: [String: Any]) {
    write(["jsonrpc": "2.0", "method": method, "params": params])
  }

  func respond(_ id: AnySendable, result: [String: Any]) {
    write(["jsonrpc": "2.0", "id": id.value, "result": result])
  }

  func respondError(_ id: AnySendable, message: String) {
    write(["jsonrpc": "2.0", "id": id.value, "error": ["code": -32601, "message": message]])
  }

  func terminate() {
    guard alive else { return }
    alive = false
    pending.removeAll()
    try? stdin?.close()
    process.terminate()
  }
}

// MARK: - Kiro session (one ACP process per conversation)

final class KiroSession {
  enum State { case starting, ready, dead }
  let conversationId: UUID
  private weak var service: AgentService?
  private var conn: AcpConnection?
  private(set) var sessionId: String?
  private(set) var state: State = .starting
  private var readyWaiters: [(String?) -> Void] = []
  private var toolKinds: [String: String] = [:]
  private var loading = false
  var currentJob: UUID?
  var lastActivity = Date()

  init(conversationId: UUID, service: AgentService) {
    self.conversationId = conversationId
    self.service = service
  }

  func ensureReady(_ cb: @escaping (String?) -> Void) {
    switch state {
    case .ready: cb(nil)
    case .dead: cb("Kiro session closed")
    case .starting:
      readyWaiters.append(cb)
      if readyWaiters.count == 1 { setUp() }
    }
  }

  private func finishSetup(_ error: String?) {
    state = error == nil ? .ready : .dead
    let waiters = readyWaiters; readyWaiters.removeAll()
    waiters.forEach { $0(error) }
  }

  private func setUp() {
    guard let service, let conv = service.model.conversation(conversationId) else { return finishSetup("Conversation not found") }
    // A brand-new conversation takes the pre-warmed connection + session.
    if conv.agentSessionId == nil, let spare = service.takeSpareKiro() {
      attach(spare.conn)
      sessionId = spare.sessionId
      service.model.updateConversation(conversationId) { $0.agentSessionId = spare.sessionId }
      log("kiro: conversation \(conversationId.uuidString.prefix(8)) took warm session \(spare.sessionId.prefix(12))")
      applyMode(then: finishSetup)
      return
    }
    guard let conn = service.newKiroConnection() else { return finishSetup("Kiro is not installed") }
    attach(conn)
    AgentService.initialize(conn) { [weak self] err in
      guard let self else { return }
      if let err { return self.finishSetup(err) }
      if let existing = conv.agentSessionId {
        self.loading = true
        conn.request("session/load", ["sessionId": existing, "cwd": conv.cwd, "mcpServers": []]) { [weak self] _, err in
          guard let self else { return }
          self.loading = false
          if err == nil { self.sessionId = existing; log("kiro: resumed session \(existing.prefix(12))"); self.applyMode(then: self.finishSetup); return }
          log("kiro: session/load failed (\(err!)), starting a new session")
          self.newSession(conn, cwd: conv.cwd)
        }
      } else {
        self.newSession(conn, cwd: conv.cwd)
      }
    }
  }

  private func newSession(_ conn: AcpConnection, cwd: String) {
    conn.request("session/new", ["cwd": cwd, "mcpServers": []]) { [weak self] result, err in
      guard let self, let service = self.service else { return }
      guard let sid = result?["sessionId"]?.value as? String else { return self.finishSetup(err ?? "No session id") }
      self.sessionId = sid
      let modes = AcpParser.modes(from: result)
      if !modes.isEmpty { service.model.kiroModes = modes }
      service.model.updateConversation(self.conversationId) { $0.agentSessionId = sid }
      self.applyMode(then: self.finishSetup)
    }
  }

  private func applyMode(then done: @escaping (String?) -> Void) {
    guard let service, let mode = service.model.settings.kiroMode, let sid = sessionId, let conn else { return done(nil) }
    conn.request("session/set_config_option", ["sessionId": sid, "configId": "mode", "value": mode]) { _, err in
      if let err { log("kiro: set mode \(mode) failed: \(err)") }
      done(nil)  // a failed mode switch should not block the request
    }
  }

  private func attach(_ conn: AcpConnection) {
    self.conn = conn
    conn.onMessage = { [weak self] msg in self?.handle(msg) }
    conn.onExit = { [weak self] in
      guard let self else { return }
      self.state = .dead
      self.finishSetup("Kiro stopped")
      if let job = self.currentJob { self.service?.finish(job, status: .failed, error: "Kiro stopped unexpectedly") }
      self.currentJob = nil
      self.service?.sessionDied(self)
    }
  }

  private func handle(_ msg: AcpMessage) {
    guard let service else { return }
    lastActivity = Date()
    switch msg {
    case let .textChunk(sid, text):
      guard sid == sessionId, !loading, let job = currentJob else { return }
      service.model.updateJob(job) { $0.answer += text }
    case let .toolCall(sid, id, title, kind):
      guard sid == sessionId else { return }
      toolKinds[id] = kind
      if let job = currentJob { service.model.activity[job] = title }
    case let .commands(_, commands):
      service.model.agentCommands[.kiro] = commands
    case let .permission(requestId, sid, toolCallId, title, kind, options):
      guard sid == sessionId, let conn else { return }
      let resolvedKind = kind ?? toolCallId.flatMap { toolKinds[$0] }
      service.handlePermission(jobId: currentJob, conversationId: conversationId, title: title, kind: resolvedKind) { allow, always, cancelled in
        if cancelled { conn.respond(requestId, result: ["outcome": ["outcome": "cancelled"]]); return }
        guard let opt = AcpParser.option(for: allow, always: always, in: options) else {
          conn.respond(requestId, result: ["outcome": ["outcome": "cancelled"]]); return
        }
        conn.respond(requestId, result: ["outcome": ["outcome": "selected", "optionId": opt.optionId]])
      }
    case let .otherRequest(id, method):
      conn?.respondError(id, message: "\(method) not supported by tama")
    default: break
    }
  }

  func prompt(job: UUID, text: String) {
    guard let conn, let sid = sessionId, let service else { return }
    currentJob = job
    conn.request("session/prompt", ["sessionId": sid, "prompt": [["type": "text", "text": text]]]) { [weak self] result, err in
      guard let self else { return }
      self.currentJob = nil
      self.lastActivity = Date()
      if let err { service.finish(job, status: .failed, error: err); return }
      let stop = result?["stopReason"]?.value as? String ?? "end_turn"
      service.finish(job, status: stop == "cancelled" ? .cancelled : .done, error: stop == "refusal" ? "The agent refused this request" : nil)
    }
  }

  func cancel() {
    guard let conn, let sid = sessionId else { return }
    conn.notify("session/cancel", ["sessionId": sid])
  }

  func close() {
    state = .dead
    conn?.terminate()
  }
}

// MARK: - Codex (one process per request; follow-ups resume the thread)

final class CodexRun {
  let jobId: UUID
  private let process = Process()
  private var reader: LineReader?
  private var stderrTail = ""
  private var finished = false
  private weak var service: AgentService?

  init(jobId: UUID, service: AgentService) { self.jobId = jobId; self.service = service }

  func start(path: String, env: [String: String], conversation: Conversation, prompt: String) {
    guard let service else { return }
    let sandbox = conversation.access == .readOnly ? "read-only" : "workspace-write"
    var args: [String]
    if let thread = conversation.agentSessionId {
      args = ["exec", "resume", thread, "--json", "--skip-git-repo-check", "-c", "sandbox_mode=\"\(sandbox)\"", prompt]
    } else {
      args = ["exec", "--json", "--skip-git-repo-check", "-s", sandbox, prompt]
    }
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.currentDirectoryURL = URL(fileURLWithPath: conversation.cwd)
    process.environment = childEnvironment(extra: env)
    process.standardInput = FileHandle.nullDevice
    let out = Pipe(), err = Pipe()
    process.standardOutput = out; process.standardError = err
    err.fileHandleForReading.readabilityHandler = { [weak self] h in
      let s = String(data: h.availableData, encoding: .utf8) ?? ""
      DispatchQueue.main.async { self?.stderrTail = String(((self?.stderrTail ?? "") + s).suffix(600)) }
    }
    reader = LineReader(handle: out.fileHandleForReading, onLine: { [weak self] line in self?.handle(line) }, onEOF: {})
    process.terminationHandler = { [weak self] p in
      DispatchQueue.main.async {
        guard let self, !self.finished else { return }
        self.finished = true
        let status = p.terminationReason == .uncaughtSignal ? JobStatus.cancelled : (p.terminationStatus == 0 ? .done : .failed)
        service.finish(self.jobId, status: status, error: status == .failed ? "Codex exited (\(p.terminationStatus)). \(self.stderrTail.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))" : nil)
      }
    }
    do { try process.run() } catch {
      finished = true
      service.finish(jobId, status: .failed, error: "Couldn't start Codex: \(error.localizedDescription)")
    }
    _ = conversation
  }

  private func handle(_ line: String) {
    guard let service, let event = CodexParser.parse(line) else { return }
    switch event {
    case let .threadStarted(id):
      if let conv = service.model.job(jobId)?.conversationId { service.model.updateConversation(conv) { $0.agentSessionId = id } }
    case let .message(text):
      service.model.updateJob(jobId) { $0.answer += ($0.answer.isEmpty ? "" : "\n\n") + text }
    case let .commandStarted(cmd):
      service.model.activity[jobId] = cmd
    case .turnCompleted:
      finished = true
      service.finish(jobId, status: .done, error: nil)
    case let .failed(message):
      finished = true
      service.finish(jobId, status: .failed, error: message)
    }
  }

  func cancel() { if process.isRunning { process.terminate() } }
}

// MARK: - Service: queue, dispatch, approvals

final class AgentService {
  let model: AppModel
  private var kiroSessions: [UUID: KiroSession] = [:]
  private var codexRuns: [UUID: CodexRun] = [:]
  private var spare: (conn: AcpConnection, sessionId: String)?
  private var spareStarting = false
  private var permissionHandlers: [String: (Bool, Bool, Bool) -> Void] = [:]
  private var lastSubmit: (text: String, at: Date)?
  private var reaper: Timer?
  /// Called when a job needs the user's attention or finishes.
  var onAttention: (UUID) -> Void = { _ in }

  let scratchDir: String = {
    let dir = "\(homeDir)/MagicBall"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
  }()

  init(model: AppModel) {
    self.model = model
    reaper = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.reapIdle() }
  }

  // MARK: submit

  enum SubmitResult { case queued(UUID), duplicate, empty, unavailable(String) }

  func submit(_ rawText: String, followUp conversationId: UUID? = nil) -> SubmitResult {
    let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return .empty }
    if Dedupe.isDuplicate(text, last: lastSubmit, now: Date()) { log("submit: duplicate ignored"); return .duplicate }
    lastSubmit = (text, Date())

    var conv: Conversation
    if let id = conversationId, let existing = model.conversation(id) {
      conv = existing
    } else {
      let s = model.settings
      conv = Conversation(title: Conversation.title(from: text), agent: s.agent, profileId: s.profileId, access: s.access, cwd: scratchDir)
      model.conversations.append(conv)
    }
    guard let status = model.agentStatus[conv.agent], status.path != nil else {
      return .unavailable("\(conv.agent.displayName) is not installed")
    }
    if status.signedIn == false { return .unavailable("\(conv.agent.displayName) needs sign-in") }

    let job = Job(conversationId: conv.id, prompt: text)
    model.jobs.append(job)
    model.updateConversation(conv.id) { $0.updatedAt = Date() }
    log("submit: job \(job.id.uuidString.prefix(8)) conv \(conv.id.uuidString.prefix(8)) agent=\(conv.agent.rawValue) access=\(conv.access.rawValue) followUp=\(conversationId != nil)")
    pump()
    return .queued(job.id)
  }

  /// Starts whatever the scheduler allows. Called after every state change.
  func pump() {
    for id in Scheduler.runnable(jobs: model.jobs, maxConcurrent: model.settings.maxConcurrent) {
      start(id)
    }
  }

  private func start(_ jobId: UUID) {
    guard let job = model.job(jobId), let conv = model.conversation(job.conversationId) else { return }
    model.updateJob(jobId) { $0.status = .running; $0.startedAt = Date() }
    let isFirst = model.jobs.filter { $0.conversationId == conv.id && $0.id != jobId && $0.status != .cancelled }.isEmpty
    let prompt = buildPrompt(job.prompt, conversation: conv, first: isFirst)

    switch conv.agent {
    case .kiro:
      let session = kiroSessions[conv.id] ?? {
        let s = KiroSession(conversationId: conv.id, service: self)
        kiroSessions[conv.id] = s
        return s
      }()
      session.ensureReady { [weak self, weak session] err in
        guard let self, let session else { return }
        guard self.model.job(jobId)?.status == .running else { return }  // cancelled while starting
        if let err { self.kiroSessions[conv.id] = nil; self.finish(jobId, status: .failed, error: err); return }
        session.prompt(job: jobId, text: prompt)
      }
    case .codex:
      guard let status = model.agentStatus[.codex], let path = status.path else { return finish(jobId, status: .failed, error: "Codex is not installed") }
      let run = CodexRun(jobId: jobId, service: self)
      codexRuns[jobId] = run
      run.start(path: path, env: status.environment, conversation: conv, prompt: prompt)
    }
  }

  /// Slash commands go to the agent unchanged; everything else gets context.
  private func buildPrompt(_ text: String, conversation: Conversation, first: Bool) -> String {
    if text.hasPrefix("/") { return text }
    var parts: [String] = []
    if first {
      let profile = model.profiles.first { $0.id == conversation.profileId } ?? model.currentProfile
      parts.append(profile.instructions)
      if conversation.access == .readOnly {
        parts.append("Access: read-only. You may inspect files and run read-only commands. Do not modify, delete or install anything; if the request needs that, explain what you would do instead.")
      }
      if let front = NSWorkspaceFrontmost.name { parts.append("The user was in the app \"\(front)\" when asking.") }
    }
    parts.append(first ? "Request: \(text)" : text)
    return parts.joined(separator: "\n\n")
  }

  // MARK: finish / cancel

  func finish(_ jobId: UUID, status: JobStatus, error: String?) {
    guard let job = model.job(jobId), job.status.isActive else { return }
    model.updateJob(jobId) { j in
      j.status = status; j.finishedAt = Date(); j.error = error
      if status == .done, j.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { j.answer = "(The agent finished without a text answer.)" }
    }
    model.activity[jobId] = nil
    for approval in model.approvals where approval.jobId == jobId { resolve(approval.id, allow: false, always: false, cancelled: true) }
    codexRuns[jobId] = nil
    log("job \(jobId.uuidString.prefix(8)) -> \(status.rawValue)\(error.map { ": \($0)" } ?? "")")
    model.flashBall(status == .done ? .success : (status == .failed ? .error : .idle))
    onAttention(jobId)
    pump()
  }

  func cancel(_ jobId: UUID) {
    guard let job = model.job(jobId) else { return }
    switch job.status {
    case .queued:
      model.updateJob(jobId) { $0.status = .cancelled; $0.finishedAt = Date() }
      pump()
    case .running, .needsApproval:
      for approval in model.approvals where approval.jobId == jobId { resolve(approval.id, allow: false, always: false, cancelled: true) }
      if let run = codexRuns[jobId] { run.cancel() }
      if let session = kiroSessions[job.conversationId], session.currentJob == jobId { session.cancel() }
      else { finish(jobId, status: .cancelled, error: nil) }
      // If the agent ignores the cancel, give up on it after 5 s.
      DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
        guard let self, self.model.job(jobId)?.status.isActive == true else { return }
        self.kiroSessions.removeValue(forKey: job.conversationId)?.close()
        self.finish(jobId, status: .cancelled, error: nil)
      }
    default: break
    }
  }

  func cancelAll() { model.jobs.filter { $0.status.isActive }.forEach { cancel($0.id) } }

  // MARK: approvals

  func handlePermission(jobId: UUID?, conversationId: UUID, title: String, kind: String?, respond: @escaping (Bool, Bool, Bool) -> Void) {
    let access = model.conversation(conversationId)?.access ?? .readOnly
    if model.settings.alwaysAllowed.contains(title) { log("approval: always-allowed \(title)"); respond(true, false, false); return }
    let decision = ApprovalPolicy.decide(kind: kind, title: title, access: access)
    switch decision {
    case .allow:
      log("approval: auto-allow [\(kind ?? "-")] \(title)")
      respond(true, false, false)
    case let .deny(reason):
      log("approval: auto-deny [\(kind ?? "-")] \(title): \(reason)")
      if let jobId { model.activity[jobId] = "Blocked: \(title)" }
      respond(false, false, false)
    case let .ask(reason):
      guard let jobId else { respond(false, false, true); return }
      let request = ApprovalRequest(id: UUID().uuidString, jobId: jobId, title: title, reason: reason)
      permissionHandlers[request.id] = respond
      model.approvals.append(request)
      model.updateJob(jobId) { $0.status = .needsApproval }
      log("approval: ask [\(kind ?? "-")] \(title)")
      onAttention(jobId)
    }
  }

  func resolve(_ approvalId: String, allow: Bool, always: Bool, cancelled: Bool = false) {
    guard let request = model.approvals.first(where: { $0.id == approvalId }) else { return }
    model.approvals.removeAll { $0.id == approvalId }
    if always, allow { model.settings.alwaysAllowed.append(request.title) }
    permissionHandlers.removeValue(forKey: approvalId)?(allow, always, cancelled)
    if !cancelled, model.job(request.jobId)?.status == .needsApproval, !model.approvals.contains(where: { $0.jobId == request.jobId }) {
      model.updateJob(request.jobId) { $0.status = .running }
    }
    log("approval: \(cancelled ? "cancelled" : (allow ? "allowed" : "denied")) \(request.title)")
  }

  // MARK: Kiro process pool

  func newKiroConnection() -> AcpConnection? {
    guard let path = model.agentStatus[.kiro]?.path else { return nil }
    let conn = AcpConnection()
    do {
      try conn.start(path: path, args: ["acp", "--agent-engine=v3", "--auth-method=cli"], cwd: scratchDir, env: model.agentStatus[.kiro]?.environment ?? [:])
      return conn
    } catch {
      log("kiro: failed to start: \(error)")
      return nil
    }
  }

  static func initialize(_ conn: AcpConnection, _ cb: @escaping (String?) -> Void) {
    conn.request("initialize", ["protocolVersion": 1, "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
                                "clientInfo": ["name": "magic-ball", "version": "0.2.0"]]) { _, err in cb(err) }
  }

  /// Keeps one Kiro process initialised with a fresh session, so the next new
  /// conversation skips the ~5 s start-up. Also fills the mode and command lists.
  func warmKiro() {
    guard spare == nil, !spareStarting, model.agentStatus[.kiro]?.ready == true, let conn = newKiroConnection() else { return }
    spareStarting = true
    let started = Date()
    conn.onMessage = { [weak self] msg in
      if case let .commands(_, cmds) = msg { self?.model.agentCommands[.kiro] = cmds }
    }
    conn.onExit = { [weak self] in
      guard let self else { return }
      if self.spare?.conn === conn { self.spare = nil }
      self.spareStarting = false
    }
    AgentService.initialize(conn) { [weak self] err in
      guard let self else { return }
      if let err { log("kiro warm-up failed: \(err)"); self.spareStarting = false; conn.terminate(); return }
      conn.request("session/new", ["cwd": self.scratchDir, "mcpServers": []]) { [weak self] result, err in
        guard let self else { return }
        self.spareStarting = false
        guard let sid = result?["sessionId"]?.value as? String else { log("kiro warm-up session failed: \(err ?? "?")"); conn.terminate(); return }
        let modes = AcpParser.modes(from: result)
        if !modes.isEmpty { self.model.kiroModes = modes }
        self.spare = (conn, sid)
        log(String(format: "kiro: warm session ready in %.1fs", Date().timeIntervalSince(started)))
      }
    }
  }

  func takeSpareKiro() -> (conn: AcpConnection, sessionId: String)? {
    guard let s = spare, s.conn.alive else { spare = nil; return nil }
    spare = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.warmKiro() }
    return s
  }

  func sessionDied(_ session: KiroSession) {
    if kiroSessions[session.conversationId] === session { kiroSessions[session.conversationId] = nil }
    pump()
  }

  /// Closes Kiro processes idle for 10 minutes. The conversation keeps its
  /// session id, so a follow-up resumes it with session/load.
  private func reapIdle() {
    for (id, session) in kiroSessions where session.currentJob == nil && Date().timeIntervalSince(session.lastActivity) > 600 {
      log("kiro: closing idle session for conversation \(id.uuidString.prefix(8))")
      session.close()
      kiroSessions[id] = nil
    }
    if spare == nil { warmKiro() }
  }

  func shutdown() {
    kiroSessions.values.forEach { $0.close() }
    kiroSessions.removeAll()
    codexRuns.values.forEach { $0.cancel() }
    spare?.conn.terminate()
    spare = nil
  }
}

enum NSWorkspaceFrontmost {
  /// Name of the frontmost app that isn't tama, captured when a request starts.
  static var lastExternal: String?
  static var name: String? { lastExternal }
}
