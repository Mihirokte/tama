import AppKit
import AVFoundation
import Speech
import MagicBallCore

enum SpeechError: Error, Equatable {
  case nothingHeard, timeout(String), permission(String), failed(String)
  var message: String {
    switch self {
    case .nothingHeard: "Didn't catch that"
    case let .timeout(m), let .permission(m), let .failed(m): m
    }
  }
}

protocol SpeechEngine: AnyObject {
  /// Begins listening. `ready` fires once audio is actually being captured.
  func start(near point: NSPoint, ready: @escaping (SpeechError?) -> Void)
  func stop(_ done: @escaping (Result<String, SpeechError>) -> Void)
  /// Abandons this capture; any text that still arrives is discarded.
  func cancel()
  /// Set by the engine when it stops by itself (silence).
  var onAutoStop: (() -> Void)? { get set }
}

// MARK: - Wispr Flow desktop

/// Drives the installed Wispr Flow app through its deep links.
///
/// Wispr types its result into the focused field of the frontmost app, so
/// while listening tama is made frontmost with an invisible text field
/// focused. The text is taken from that field, or from Wispr's local History
/// table if the paste doesn't arrive. Focus goes back to the previous app.
final class WisprEngine: SpeechEngine {
  private let model: AppModel
  private let receiver: NSPanel
  private let field: NSTextView
  private var previousApp: NSRunningApplication?
  private var startedAt = Date()
  private var generation = 0
  /// True from start until the text is in: keeps Wispr's paste target in tama.
  private var guardingFocus = false
  private var listening = false
  private var observers: [NSObjectProtocol] = []
  private var earlyTimer: Timer?
  var onAutoStop: (() -> Void)?

  static let bundleId = "com.electron.wispr-flow"
  static let dbPath = "\(homeDir)/Library/Application Support/Wispr Flow/flow.sqlite"

  init(model: AppModel) {
    self.model = model
    receiver = ReceiverPanel(contentRect: NSRect(x: 0, y: 0, width: 4, height: 4), styleMask: [.borderless], backing: .buffered, defer: false)
    receiver.level = .statusBar
    receiver.isOpaque = false
    receiver.backgroundColor = .clear
    receiver.alphaValue = 0.02  // effectively invisible; fully transparent windows may not receive input
    receiver.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    receiver.hidesOnDeactivate = false
    field = NSTextView(frame: NSRect(x: 0, y: 0, width: 4, height: 4))
    field.isRichText = false
    field.drawsBackground = false
    receiver.contentView = field
    let nc = NotificationCenter.default
    // Wispr types into whatever is focused when it finishes. If anything takes
    // focus away mid-capture (a click elsewhere, another app activating), take
    // it back so the text can't land in the user's app.
    observers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.reclaimFocus("app lost focus") })
    observers.append(nc.addObserver(forName: NSWindow.didResignKeyNotification, object: receiver, queue: .main) { [weak self] _ in self?.reclaimFocus("receiver lost key") })
  }

  private func reclaimFocus(_ why: String) {
    guard guardingFocus else { return }
    log("wispr: \(why) during capture; reclaiming focus")
    DispatchQueue.main.async { [self] in
      guard guardingFocus else { return }
      NSApp.activate(ignoringOtherApps: true)
      receiver.makeKeyAndOrderFront(nil)
      receiver.makeFirstResponder(field)
    }
  }

  static var isInstalled: Bool { FileManager.default.fileExists(atPath: "/Applications/Wispr Flow.app") }

  /// Whether Wispr Flow can take a capture right now. Signed-in is read from
  /// whether Wispr's session file has a session entry; no token is read.
  static func state() -> VoiceRouter.WisprState {
    guard isInstalled else { return .notInstalled }
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).isEmpty else { return .notRunning }
    let url = URL(fileURLWithPath: "\(homeDir)/Library/Application Support/Wispr Flow/session.json")
    guard let data = try? Data(contentsOf: url),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .signedOut }
    let hasSession = obj.contains { key, value in
      (key.lowercased().contains("session") || key.lowercased().contains("auth-token")) && !(value is NSNull) && "\(value)".count > 2
    }
    return hasSession ? .ready : .signedOut
  }

  private func open(_ action: String) {
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = false  // don't bring Wispr's window forward
    NSWorkspace.shared.open(URL(string: "wispr-flow://\(action)")!, configuration: cfg) { _, err in
      if let err { log("wispr: open \(action) failed: \(err.localizedDescription)") }
    }
  }

  func start(near point: NSPoint, ready: @escaping (SpeechError?) -> Void) {
    // The caller only picks Wispr when it's ready (VoiceRouter); re-check anyway.
    guard WisprEngine.state() == .ready else { return ready(.failed("Wispr Flow isn't ready")) }
    generation += 1
    let gen = generation
    let front = NSWorkspace.shared.frontmostApplication
    if front?.bundleIdentifier != Bundle.main.bundleIdentifier { previousApp = front }
    field.string = ""
    guardingFocus = true
    receiver.setFrameOrigin(NSPoint(x: point.x, y: point.y))
    NSApp.activate(ignoringOtherApps: true)
    receiver.makeKeyAndOrderFront(nil)
    receiver.makeFirstResponder(field)
    waitUntilFrontmost(deadline: Date().addingTimeInterval(1.0)) { [weak self] ok in
      guard let self, gen == self.generation else { return }
      log("wispr: frontmost=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") key=\(self.receiver.isKeyWindow) ok=\(ok)")
      self.startedAt = Date()
      self.listening = true
      self.open("start-hands-free")
      self.watchForEarlyFinish(gen: gen)
      ready(nil)
    }
  }

  private func waitUntilFrontmost(deadline: Date, _ done: @escaping (Bool) -> Void) {
    if NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier, receiver.isKeyWindow { return done(true) }
    if Date() > deadline { return done(false) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.waitUntilFrontmost(deadline: deadline, done) }
  }

  /// Wispr sometimes ends a hands-free capture by itself. Notice it, so the
  /// text is used right away instead of after the user's second click.
  private func watchForEarlyFinish(gen: Int) {
    earlyTimer?.invalidate()
    earlyTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] t in
      guard let self, gen == self.generation, self.listening else { t.invalidate(); return }
      let pasted = !self.field.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      let row = WisprEngine.latestHistory(since: self.startedAt.addingTimeInterval(-1))
      if pasted || (row.map { ["formatted", "raw_transcript", "empty", "dismissed"].contains($0.status) } ?? false) {
        log("wispr: finished by itself while listening (pasted=\(pasted), history=\(row?.status ?? "-"))")
        t.invalidate()
        self.onAutoStop?()
      }
    }
  }

  func stop(_ done: @escaping (Result<String, SpeechError>) -> Void) {
    let gen = generation
    let stoppedAt = Date()
    listening = false
    earlyTimer?.invalidate()
    // A stop sent right after the start can arrive before Wispr has started,
    // leaving it listening. Keep at least 0.8 s between the two.
    let wait = max(0, 0.8 - Date().timeIntervalSince(startedAt))
    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.open("stop-hands-free") }
    // Hold focus just long enough for Wispr's paste; after that, never pull the user back.
    DispatchQueue.main.asyncAfter(deadline: .now() + wait + 2.0) { [weak self] in if self?.generation == gen { self?.guardingFocus = false } }
    poll(gen: gen, stoppedAt: stoppedAt, lastText: "", stableSince: nil) { [weak self] result in
      guard let self, gen == self.generation else { return }
      self.cleanUp()
      done(result)
    }
  }

  func cancel() {
    let gen = generation
    generation += 1
    listening = false
    earlyTimer?.invalidate()
    let wait = max(0, 0.8 - Date().timeIntervalSince(startedAt))
    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.open("stop-hands-free") }
    // Keep our field focused until Wispr has delivered, so the text doesn't land in the user's app.
    poll(gen: gen, stoppedAt: Date(), lastText: "", stableSince: nil, timeout: 6, ignoreGeneration: true) { [weak self] _ in
      guard let self, self.generation == gen + 1 else { return }  // a newer capture owns focus now
      self.cleanUp()
    }
  }

  private func cleanUp() {
    guardingFocus = false
    receiver.orderOut(nil)
    field.string = ""
    if let prev = previousApp, prev.bundleIdentifier != Bundle.main.bundleIdentifier, !prev.isTerminated {
      prev.activate()
    }
    previousApp = nil
  }

  private func poll(gen: Int, stoppedAt: Date, lastText: String, stableSince: Date?, timeout: TimeInterval = 12,
                    ignoreGeneration: Bool = false, done: @escaping (Result<String, SpeechError>) -> Void) {
    if !ignoreGeneration, gen != generation { return }
    let pasted = field.string.trimmingCharacters(in: .whitespacesAndNewlines)
    // Wispr may type in pieces; accept once the field stops changing.
    if !pasted.isEmpty, pasted == lastText, let s = stableSince, Date().timeIntervalSince(s) > 0.35 {
      log(String(format: "wispr: text via paste %.2fs after stop", Date().timeIntervalSince(stoppedAt)))
      return done(.success(pasted))
    }
    if pasted.isEmpty, let row = WisprEngine.latestHistory(since: startedAt.addingTimeInterval(-1)) {
      switch row.status {
      case "formatted", "raw_transcript":
        if !row.text.isEmpty {
          log(String(format: "wispr: text via history (app=%@, status=%@) %.2fs after stop", row.app, row.status, Date().timeIntervalSince(stoppedAt)))
          if !row.app.isEmpty, row.app != Bundle.main.bundleIdentifier {
            let name = NSRunningApplication.runningApplications(withBundleIdentifier: row.app).first?.localizedName ?? row.app
            log("wispr: WARNING text went to \(row.app), not tama")
            model.showToast("Wispr also typed this into \(name)")
          }
          // Wispr pastes after it records History. Keep our field focused until the
          // paste lands (or 1.5 s), so it can't land in the user's app after focus returns.
          waitForPaste(until: Date().addingTimeInterval(1.5), stoppedAt: stoppedAt) { done(.success(row.text)) }
          return
        }
      case "empty", "dismissed":
        log("wispr: history says \(row.status)")
        return done(.failure(.nothingHeard))
      default: break
      }
    }
    if Date().timeIntervalSince(stoppedAt) > timeout {
      log("wispr: no text within \(Int(timeout))s")
      open("stop-hands-free")  // make sure Wispr isn't left listening
      return done(.failure(.timeout("Wispr Flow didn't return any text. Is it running and signed in?")))
    }
    let newStable = pasted == lastText ? (stableSince ?? Date()) : Date()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
      self?.poll(gen: gen, stoppedAt: stoppedAt, lastText: pasted, stableSince: newStable, timeout: timeout, ignoreGeneration: ignoreGeneration, done: done)
    }
  }

  private func waitForPaste(until: Date, stoppedAt: Date, _ then: @escaping () -> Void) {
    if !field.string.isEmpty {
      log(String(format: "wispr: paste also landed in tama %.2fs after stop", Date().timeIntervalSince(stoppedAt)))
      return then()
    }
    if Date() > until { log("wispr: no paste within 1.5s of history; restoring focus"); return then() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.waitForPaste(until: until, stoppedAt: stoppedAt, then) }
  }

  /// The user's Wispr Flow dictionary (custom words and replacements), read-only.
  static func dictionary() -> [(phrase: String, replacement: String)] {
    guard FileManager.default.fileExists(atPath: dbPath) else { return [] }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    p.arguments = ["-readonly", "-json", dbPath, "select phrase, coalesce(replacement,'') as replacement from Dictionary where isDeleted = 0 and isSnippet = 0 order by frequencyUsed desc limit 200"]
    let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
    guard (try? p.run()) != nil else { return [] }
    let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    let rows = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
    return rows.compactMap { r in (r["phrase"] as? String).map { ($0, r["replacement"] as? String ?? "") } }
  }

  struct HistoryRow { var status: String; var text: String; var app: String }

  /// Newest Wispr History row at or after `since`. Read-only.
  static func latestHistory(since: Date) -> HistoryRow? {
    guard FileManager.default.fileExists(atPath: dbPath) else { return nil }
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.timeZone = TimeZone(identifier: "UTC")
    fmt.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    let sinceStr = fmt.string(from: since)
    let sql = "select coalesce(status,'') as status, coalesce(nullif(formattedText,''), asrText, '') as text, coalesce(app,'') as app from History where timestamp >= '\(sinceStr)' and app = '\(Bundle.main.bundleIdentifier ?? "dev.magicball.app")' order by timestamp desc limit 1"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    p.arguments = ["-readonly", "-json", dbPath, sql]
    let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
    guard (try? p.run()) != nil else { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], let r = rows.first else { return nil }
    return HistoryRow(status: r["status"] as? String ?? "", text: (r["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), app: r["app"] as? String ?? "")
  }
}

final class ReceiverPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

// MARK: - Apple on-device speech

final class AppleSpeechEngine: SpeechEngine {
  private let model: AppModel
  private let audio = AVAudioEngine()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
  private var latest = ""
  private var heardSpeech = false
  private var lastLoud = Date()
  private var silenceTimer: Timer?
  private var running = false
  private var recognitionError: String?
  /// Words from the user's Wispr Flow dictionary: hints for recognition, fixes after.
  private var dictionary: [(phrase: String, replacement: String)] = []
  /// Bumped by stop/cancel, so a permission prompt answered later can't start the mic.
  private var token = 0
  var onAutoStop: (() -> Void)?

  init(model: AppModel) { self.model = model }

  func start(near point: NSPoint, ready: @escaping (SpeechError?) -> Void) {
    token += 1
    let t = token
    guard recognizer?.supportsOnDeviceRecognition == true else {
      return ready(.failed("On-device speech isn't available for English on this Mac. Download it in System Settings → Keyboard → Dictation, or use Wispr Flow."))
    }
    SFSpeechRecognizer.requestAuthorization { status in
      DispatchQueue.main.async {
        guard t == self.token else { return }
        guard status == .authorized else { return ready(.permission("Allow Speech Recognition for tama in System Settings → Privacy & Security.")) }
        AVCaptureDevice.requestAccess(for: .audio) { granted in
          DispatchQueue.main.async {
            guard t == self.token else { return }
            guard granted else { return ready(.permission("Allow Microphone for tama in System Settings → Privacy & Security.")) }
            do { try self.begin(); ready(nil) } catch { ready(.failed("Microphone error: \(error.localizedDescription)")) }
          }
        }
      }
    }
  }

  private func begin() throws {
    latest = ""; heardSpeech = false; lastLoud = Date()
    model.partialTranscript = ""
    let req = SFSpeechAudioBufferRecognitionRequest()
    req.shouldReportPartialResults = true
    req.requiresOnDeviceRecognition = true  // audio never leaves the Mac
    dictionary = WisprEngine.dictionary()
    req.contextualStrings = Array(dictionary.flatMap { [$0.phrase, $0.replacement].filter { !$0.isEmpty } }.prefix(100))
    recognitionError = nil
    request = req
    let input = audio.inputNode
    input.removeTap(onBus: 0)
    input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { [weak self] buf, _ in
      req.append(buf)
      guard let ch = buf.floatChannelData?[0] else { return }
      var sum: Float = 0
      for i in 0..<Int(buf.frameLength) { sum += ch[i] * ch[i] }
      let rms = sqrt(sum / Float(max(buf.frameLength, 1)))
      let level = min(1, rms * 12)
      DispatchQueue.main.async {
        guard let self else { return }
        self.model.micLevel = level
        if level > 0.12 { self.lastLoud = Date(); self.heardSpeech = true }
      }
    }
    audio.prepare()
    try audio.start()
    running = true
    task = recognizer?.recognitionTask(with: req) { [weak self] result, error in
      if let error, result == nil { DispatchQueue.main.async { self?.recognitionError = error.localizedDescription } }
      guard let result else { return }
      DispatchQueue.main.async {
        self?.latest = result.bestTranscription.formattedString
        self?.model.partialTranscript = self?.latest ?? ""
      }
    }
    silenceTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
      guard let self, self.running, self.model.settings.stopOnSilence else { return }
      let quietFor = Date().timeIntervalSince(self.lastLoud)
      if (self.heardSpeech && quietFor > 1.6) || (!self.heardSpeech && quietFor > 8) { self.onAutoStop?() }
    }
    log("apple: listening (onDevice=\(req.requiresOnDeviceRecognition))")
  }

  private func halt() {
    silenceTimer?.invalidate(); silenceTimer = nil
    guard running else { return }
    running = false
    audio.stop()
    audio.inputNode.removeTap(onBus: 0)
    request?.endAudio()
    model.micLevel = 0
  }

  func stop(_ done: @escaping (Result<String, SpeechError>) -> Void) {
    token += 1
    let wasRunning = running
    halt()
    guard wasRunning else { return done(.failure(.nothingHeard)) }  // stopped before the mic started
    let stoppedAt = Date()
    // Let the recogniser finish the last words.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
      task?.finish(); task = nil
      let text = DictionaryFix.apply(latest.trimmingCharacters(in: .whitespacesAndNewlines), dictionary)
      log(String(format: "apple: final %.2fs after stop, %d chars", Date().timeIntervalSince(stoppedAt), text.count))
      if text.isEmpty, let err = recognitionError { return done(.failure(.failed("Speech recognition failed: \(err)"))) }
      done(text.isEmpty ? .failure(.nothingHeard) : .success(text))
    }
  }

  func cancel() {
    token += 1
    halt()
    task?.cancel(); task = nil
    model.partialTranscript = ""
  }
}
