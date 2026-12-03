import AppKit
import WebKit
import Combine
import SwiftUI
import UserNotifications
import AVFoundation
import Speech
import MagicBallCore

final class FloatingPanel: NSPanel {
  var allowKey = false
  override var canBecomeKey: Bool { allowKey }
  override var canBecomeMain: Bool { false }
}

func makePanel(size: NSSize, activating: Bool, key: Bool) -> FloatingPanel {
  let style: NSWindow.StyleMask = activating ? [.borderless] : [.borderless, .nonactivatingPanel]
  let p = FloatingPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
  p.allowKey = key
  p.level = .statusBar
  p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
  p.isOpaque = false
  p.backgroundColor = .clear
  p.hasShadow = true
  p.hidesOnDeactivate = false
  p.isReleasedWhenClosed = false
  return p
}

final class AppController: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  let model = AppModel()
  lazy var service = AgentService(model: model)
  private lazy var wispr = WisprEngine(model: model)
  private lazy var apple = AppleSpeechEngine(model: model)

  private var ballPanel: FloatingPanel!
  private var ballView: BallView!
  private var bubblePanel: FloatingPanel!
  private let bubbleState = BubbleState()
  private var bubbleShownAt = Date()
  private var composerPanel: FloatingPanel!
  private let composerState = ComposerState()
  private var pillPanel: FloatingPanel!
  private var toastPanel: FloatingPanel!
  private var cancellables = Set<AnyCancellable>()
  private var previousApp: NSRunningApplication?

  // Voice gesture state
  private enum VoicePhase { case idle, pending, starting, listening, transcribing }
  private var voicePhase: VoicePhase = .idle
  private var pendingStart: DispatchWorkItem?
  private var voiceStartedAt = Date()
  private var activeEngine: SpeechEngine?

  private var ballDiameter: CGFloat { model.settings.ballSize.diameter }
  private var builtSize: BallSize?

  func applicationDidFinishLaunching(_ notification: Notification) {
    log("tama starting (pid \(ProcessInfo.processInfo.processIdentifier))")
    model.load()
    AgentDiscovery.discover(into: model)
    buildBall()
    buildBubble()
    buildComposer()
    buildPill()
    bind()
    service.onAttention = { [weak self] id in self?.attention(id) }
    UNUserNotificationCenter.current().delegate = self
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, err in
      log("notifications authorized=\(ok)\(err.map { " (\($0.localizedDescription))" } ?? "")")
      AppController.logPermissions()
    }
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
      if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app.bundleIdentifier != Bundle.main.bundleIdentifier {
        NSWorkspaceFrontmost.lastExternal = app.localizedName
      }
    }
    NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
      self?.placeBall()
    }
    service.openConversations = { [weak self] in
      guard let self else { return [] }
      var open = Set<UUID>()
      if self.bubblePanel.isVisible, let j = self.bubbleState.jobId, let c = self.model.job(j)?.conversationId { open.insert(c) }
      if let f = self.composerState.followUp { open.insert(f) }
      if let f = self.model.voiceFollowUp { open.insert(f) }
      return open
    }
    // First sweep once agents are discovered: finishes deletions left from last time.
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.service.runCleanup() }
    refreshVoiceWarning()
    // Warm a Kiro session once sign-in status is known.
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.service.warmKiro() }
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    #if MAGICBALL_DEBUG_HOOKS
    if ProcessInfo.processInfo.environment["MAGICBALL_DEBUG"] == "1" { enableDebugHooks() }
    #endif
    installOutsideClickMonitors()
  }

  /// Any click outside a popup closes it: clicks in other apps (global
  /// monitor) and clicks on tama's other windows, such as the ball
  /// (local monitor). A pinned bubble stays open.
  private func installOutsideClickMonitors() {
    let kinds: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    NSEvent.addGlobalMonitorForEvents(matching: kinds) { [weak self] _ in self?.closePopups(except: nil) }
    NSEvent.addLocalMonitorForEvents(matching: kinds) { [weak self] e in
      self?.closePopups(except: e.window)
      return e
    }
  }

  private func closePopups(except window: NSWindow?) {
    if composerPanel.isVisible, window !== composerPanel {
      // Clicking another app moves focus there, so don't steal it back.
      closeComposer(restore: window != nil)
    }
    if bubblePanel.isVisible, window !== bubblePanel, !bubbleState.pinned { hideBubble() }
    if model.toast != nil, window !== toastPanel { model.toast = nil }
  }

  // Recording-only helpers: compiled in only with --debug-hooks.
  #if MAGICBALL_DEBUG_HOOKS
  private var debugMenu: NSMenu?
  /// Debug only: opens the right-click menu (or one of its submenus) next to
  /// the ball for `seconds`, for recording footage.
  private func showDebugMenu(_ section: String, seconds: Double) {
    let root = MenuBuilder(controller: self).build()
    var menu = root
    if section != "main", let item = root.items.first(where: { $0.title.lowercased().hasPrefix(section.lowercased()) }), let sub = item.submenu {
      item.submenu = nil
      menu = sub
    }
    debugMenu = root
    let f = ballPanel.frame
    let t = Timer(timeInterval: seconds, repeats: false) { _ in menu.cancelTracking() }
    RunLoop.main.add(t, forMode: .common)
    DispatchQueue.main.async {
      menu.popUp(positioning: nil, at: NSPoint(x: f.minX - 4, y: f.maxY), in: nil)
      self.debugMenu = nil
    }
  }

  private var stage: NSWindow?
  /// Debug only: shows a local web page full screen behind tama's panels
  /// (a demo video page, inbox or editor) for recording product footage.
  private func showStage(_ path: String) {
    stage?.orderOut(nil); stage = nil
    guard !path.isEmpty, path != "off", let screen = NSScreen.main else { return }
    let url = URL(fileURLWithPath: path)
    let w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    w.level = .mainMenu
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    w.ignoresMouseEvents = true
    let cfg = WKWebViewConfiguration()
    cfg.mediaTypesRequiringUserActionForPlayback = []
    let web = WKWebView(frame: NSRect(origin: .zero, size: screen.frame.size), configuration: cfg)
    web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    w.contentView = web
    w.orderFrontRegardless()
    stage = w
  }

  private var backdrop: NSWindow?
  /// Debug only: a clean full-screen backdrop behind tama's panels, for
  /// recording product footage without the user's windows in shot.
  private func showBackdrop(_ on: Bool) {
    backdrop?.orderOut(nil); backdrop = nil
    guard on, let screen = NSScreen.main else { return }
    let w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    w.level = .mainMenu
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    w.ignoresMouseEvents = true
    let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size)); v.wantsLayer = true
    let g = CAGradientLayer(); g.frame = v.bounds
    g.colors = [NSColor(hex: 0x0B0820).cgColor, NSColor(hex: 0x1A1145).cgColor, NSColor(hex: 0x0A2440).cgColor]
    g.startPoint = CGPoint(x: 0, y: 1); g.endPoint = CGPoint(x: 1, y: 0)
    v.layer?.addSublayer(g)
    for (x, y, r, c) in [(0.2, 0.75, 0.35, 0x6A4CF5), (0.8, 0.3, 0.3, 0x0EA5E9), (0.55, 0.9, 0.2, 0xEC4899)] as [(CGFloat, CGFloat, CGFloat, UInt32)] {
      let b = CAGradientLayer(); b.type = .radial
      let d = screen.frame.width * r
      b.frame = CGRect(x: screen.frame.width * x - d / 2, y: screen.frame.height * y - d / 2, width: d, height: d)
      b.colors = [NSColor(hex: c, alpha: 0.35).cgColor, NSColor(hex: c, alpha: 0).cgColor]
      b.startPoint = CGPoint(x: 0.5, y: 0.5); b.endPoint = CGPoint(x: 1, y: 1)
      v.layer?.addSublayer(b)
    }
    w.contentView = v
    w.orderFrontRegardless()
    backdrop = w
  }

  #endif

  func setSkin(_ skin: BallSkin) { model.settings.skin = skin; model.showToast(skin.displayName) }
  func setBallColor(_ hex: String?) { model.settings.skin = .orb; model.settings.ballColorHex = hex }

  func pickCustomColor() {
    let panel = NSColorPanel.shared
    panel.showsAlpha = false
    panel.color = model.settings.ballColorHex.flatMap(NSColor.fromHex) ?? BallColors.defaultOrb
    panel.setTarget(self)
    panel.setAction(#selector(colorPicked(_:)))
    panel.level = .statusBar
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
  }

  @objc private func colorPicked(_ sender: NSColorPanel) { setBallColor(sender.color.hexString) }

  #if MAGICBALL_DEBUG_HOOKS
  /// Test hooks for scripted end-to-end checks. Only active when launched with
  /// MAGICBALL_DEBUG=1, so other processes can't drive the ball normally.
  private func enableDebugHooks() {
    log("debug hooks enabled")
    DistributedNotificationCenter.default().addObserver(forName: Notification.Name("dev.magicball.debug"), object: nil, queue: .main) { [weak self] n in
      guard let self, let action = n.object as? String else { return }
      log("debug: \(action)")
      switch action {
      case "click": self.ballClicked()
      case "ctrlclick": self.ballClicked(control: true)
      case "doubleclick": self.ballDoubleClicked()
      case let a where a.hasPrefix("submit:"): self.submit(String(a.dropFirst(7)), followUp: nil)
      case let a where a.hasPrefix("followup:"):
        let last = self.model.conversations.max { $0.updatedAt < $1.updatedAt }?.id
        self.submit(String(a.dropFirst(9)), followUp: last)
      case let a where a.hasPrefix("voice:"): self.model.settings.voice = VoiceEngineKind(rawValue: String(a.dropFirst(6))) ?? .wispr
      case let a where a.hasPrefix("access:"): self.model.settings.access = AccessMode(rawValue: String(a.dropFirst(7))) ?? .readOnly
      case let a where a.hasPrefix("agent:"): self.model.settings.agent = AgentKind(rawValue: String(a.dropFirst(6))) ?? .kiro
      case let a where a.hasPrefix("type:"): self.composerState.text = String(a.dropFirst(5))
      case "escape": self.closeComposer(restore: true)
      case let a where a.hasPrefix("skin:"): if let k = BallSkin(rawValue: String(a.dropFirst(5))) { self.setSkin(k) }
      case let a where a.hasPrefix("color:"): self.setBallColor(String(a.dropFirst(6)))
      case let a where a.hasPrefix("size:"): if let z = BallSize(rawValue: String(a.dropFirst(5))) { self.setBallSize(z) }
      case "backdrop:on": self.showBackdrop(true)
      case "backdrop:off": self.showBackdrop(false)
      case let a where a.hasPrefix("move:"):
        let parts = a.dropFirst(5).split(separator: ",").compactMap { Double($0) }
        if parts.count == 2 { self.ballPanel.setFrameOrigin(NSPoint(x: parts[0], y: parts[1])); self.snapBall(animated: false) }
      case let a where a.hasPrefix("place:"):
        let parts = a.dropFirst(6).split(separator: ",").compactMap { Double($0) }
        if parts.count == 2 { self.ballPanel.setFrameOrigin(NSPoint(x: parts[0], y: parts[1])); self.layoutAttached() }
      case let a where a.hasPrefix("stage:"): self.showStage(String(a.dropFirst(6)))
      case "cursor:hide": NSCursor.hide(); CGDisplayHideCursor(CGMainDisplayID())
      case "cursor:show": NSCursor.unhide(); CGDisplayShowCursor(CGMainDisplayID())
      case let a where a.hasPrefix("age:"):
        // Backdate the latest conversation by N hours (cleaner simulation).
        let h = Double(a.dropFirst(4)) ?? 25
        if let c = self.model.conversations.max(by: { $0.updatedAt < $1.updatedAt }) {
          let d = Date().addingTimeInterval(-h * 3600)
          self.model.updateConversation(c.id) { $0.updatedAt = d; $0.createdAt = d }
          for j in self.model.jobs where j.conversationId == c.id { self.model.updateJob(j.id) { $0.createdAt = d; $0.finishedAt = d; $0.read = true } }
        }
      case "promptmode": self.togglePromptMode()
      case "finishprompt": if let c = self.model.conversations.max(by: { $0.updatedAt < $1.updatedAt }) { self.finishPrompt(c.id) }
      case "cleanup": log("debug: cleanup archived \(self.service.runCleanup(force: true))")
      case "voicefollowup": if let c = self.model.conversations.max(by: { $0.updatedAt < $1.updatedAt }) { self.startVoiceFollowUp(c.id) }
      case "warning": self.refreshVoiceWarning(); log("debug: warning=\(self.model.voiceWarning ?? "none") wispr=\(WisprEngine.state())")
      case let a where a.hasPrefix("edge:"): self.moveBall(edge: a.hasSuffix("left") ? .left : .right)
      case let a where a.hasPrefix("height:"): self.moveBall(fraction: Double(a.dropFirst(7)) ?? 0.5)
      case "composer:followup":
        if let c = self.model.conversations.max(by: { $0.updatedAt < $1.updatedAt }) { self.openComposer(followUp: c.id) }
      case "send":
        let text = self.composerState.text, follow = self.composerState.followUp
        self.composerState.text = ""
        self.closeComposer(restore: true); self.submit(text, followUp: follow)
      case let a where a.hasPrefix("menu:"):
        let parts = a.dropFirst(5).split(separator: ",")
        self.showDebugMenu(String(parts.first ?? "main"), seconds: Double(parts.dropFirst().first ?? "3") ?? 3)
      case "pin": self.bubbleState.pinned = true
      case "hidebubble": self.hideBubble()
      case "bounce": self.model.settings.bounce.toggle()
      case "cancel": if let j = self.model.jobs.last(where: { $0.status.isActive }) { self.service.cancel(j.id) }
      case let a where a.hasPrefix("profile:"): if let p = self.model.profiles.first(where: { $0.id == String(a.dropFirst(8)) }) { self.selectProfile(p) }
      case "approve": if let a = self.model.approvals.first { self.service.resolve(a.id, allow: true, always: false) }
      case "deny": if let a = self.model.approvals.first { self.service.resolve(a.id, allow: false, always: false) }
      case "dump":
        for j in self.model.jobs.suffix(8) {
          log("dump: \(j.id.uuidString.prefix(8)) conv=\(j.conversationId.uuidString.prefix(8)) \(j.status.rawValue) prompt=\(j.prompt.prefix(40)) answer=\(j.answer.prefix(160).replacingOccurrences(of: "\n", with: " ")) err=\(j.error ?? "-")")
        }
        log("dump: ballFrame=\(NSStringFromRect(self.ballPanel.frame)) bubbleFrame=\(NSStringFromRect(self.bubblePanel.frame)) composerFrame=\(NSStringFromRect(self.composerPanel.frame)) screen=\(NSStringFromRect(self.ballPanel.screen?.frame ?? .zero))")
        for c in self.model.conversations.suffix(8) { log("dump: conv \(c.id.uuidString.prefix(8)) \(c.title.prefix(30)) archived=\(c.archivedAt != nil) session=\(c.agentSessionId ?? "-") life=\(self.model.lifespan(c).lifespan.rawValue)/\(self.model.lifespan(c).reason)") }
        log("dump: retired=\(self.model.retired.map { "\($0.agent.rawValue):\($0.sessionId.prefix(12))x\($0.attempts)" }) placement=\(String(describing: self.model.settings.placement))")
        log("dump: approvals=\(self.model.approvals.map(\.title)) bubble=\(self.bubblePanel.isVisible) composer=\(self.composerPanel.isVisible) voice=\(self.voicePhase)")
      default: break
      }
    }
  }

  #endif

  /// One log line the doctor reads: `permissions: microphone=… speech=… notifications=…`.
  static func logPermissions() {
    let mic: String = switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: "granted"; case .denied: "denied"; case .restricted: "restricted"; default: "notDetermined"
    }
    let speech: String = switch SFSpeechRecognizer.authorizationStatus() {
    case .authorized: "granted"; case .denied: "denied"; case .restricted: "restricted"; default: "notDetermined"
    }
    UNUserNotificationCenter.current().getNotificationSettings { settings in
      let note: String = switch settings.authorizationStatus {
      case .authorized, .provisional: "granted"; case .denied: "denied"; default: "notDetermined"
      }
      log("permissions: microphone=\(mic) speech=\(speech) notifications=\(note)")
    }
  }

  /// Opens the bundled doctor in Terminal. It checks the install, permissions,
  /// agents and voice, and can hand problems to an AI agent to fix.
  func runDoctor() {
    AppController.logPermissions()
    guard let script = Bundle.main.url(forResource: "doctor", withExtension: "sh") else {
      model.showToast("Doctor not found in this build"); return
    }
    let launcher = appSupportDir.appendingPathComponent("doctor.command")
    let body = "#!/bin/zsh\nclear\nzsh \"\(script.path)\" --interactive\necho\nread -k1 \"?Press any key to close.\"\n"
    do {
      try body.write(to: launcher, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
      // Give the log a moment to record current permissions first.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSWorkspace.shared.open(launcher) }
      log("doctor: opened")
    } catch {
      model.showToast("Couldn't start the doctor: \(error.localizedDescription)")
    }
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    let active = model.jobs.filter { $0.status.isActive }.count
    guard active > 0 else { return .terminateNow }
    let alert = NSAlert()
    alert.messageText = "Quit tama?"
    alert.informativeText = "\(active) request\(active == 1 ? " is" : "s are") still running and will be stopped."
    alert.addButton(withTitle: "Quit")
    alert.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
  }

  func applicationWillTerminate(_ notification: Notification) {
    activeEngine?.cancel()
    service.shutdown()
    model.saveNow()
    log("tama quit")
  }

  // MARK: - Ball

  private func buildBall() {
    ballPanel = makePanel(size: NSSize(width: 60, height: 60), activating: false, key: false)
    ballPanel.hasShadow = false
    installBallView()
    if model.settings.placement == nil, let o = model.settings.ballOrigin {
      ballPanel.setFrameOrigin(o)  // migrate the old saved point once
      snapBall(animated: false)
    } else {
      placeBall()
    }
    ballPanel.orderFrontRegardless()
  }

  /// (Re)creates the ball at the current size, keeping its centre in place.
  private func installBallView() {
    builtSize = model.settings.ballSize
    let side = ballDiameter + 24
    let size = NSSize(width: side, height: side)
    let old = ballPanel.frame
    let center = NSPoint(x: old.midX, y: old.midY)
    let container = NSView(frame: NSRect(origin: .zero, size: size))
    ballView = BallView(diameter: ballDiameter)
    ballView.frame.origin = .zero
    container.addSubview(ballView)
    ballPanel.contentView = container
    ballPanel.setFrame(NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side), display: true)

    lastAppearance = nil
    applyAppearance()
    ballView.onClick = { [weak self] control in self?.ballClicked(control: control) }
    ballView.onDoubleClick = { [weak self] control in self?.ballDoubleClicked(control: control) }
    ballView.onMenu = { [weak self] e in self?.showMenu(e) }
    ballView.onDragEnded = { [weak self] in self?.snapBall(animated: true) }
    ballView.onOptionClick = { [weak self] in self?.togglePromptMode() }
    ballView.setPromptMode(model.settings.promptMode)
    ballView.onHover = { [weak self] on in
      guard let self, on, !self.bubblePanel.isVisible else { return }
      self.ballView.toolTip = self.hoverSummary()
    }
  }

  private func setBallSizeFromSettings() {
    installBallView()
    snapBall(animated: false)
  }

  func setBallSize(_ size: BallSize) {
    guard size != model.settings.ballSize else { return }
    model.settings.ballSize = size
    installBallView()
    snapBall(animated: false)
    model.showToast("Size: \(size.displayName)")
  }

  private func hoverSummary() -> String {
    let active = model.jobs.filter { $0.status.isActive }.count
    var s = (model.settings.promptMode ? "✎ Prompt creator · " : "") + "\(model.settings.agent.displayName) · \(model.currentProfile.name) · \(model.settings.access.displayName) · \(model.settings.voice.displayName)"
    if active > 0 { s += "\n\(active) running" }
    if let w = model.voiceWarning { s += "\n⚠︎ \(w)" }
    s += "\nClick: talk · Double-click: type · ⌃-click: new while busy · ⌥-click: prompt creator · Right-click: menu"
    return s
  }

  static func displayId(_ s: NSScreen) -> UInt32? {
    (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
  }

  /// The screen holding most of `rect`, else the nearest one.
  static func screen(for rect: NSRect) -> NSScreen {
    let screens = NSScreen.screens
    if let best = screens.max(by: { $0.frame.intersection(rect).area < $1.frame.intersection(rect).area }), best.frame.intersection(rect).area > 0 { return best }
    let c = NSPoint(x: rect.midX, y: rect.midY)
    return screens.min { hypot($0.frame.midX - c.x, $0.frame.midY - c.y) < hypot($1.frame.midX - c.x, $1.frame.midY - c.y) } ?? NSScreen.main ?? screens[0]
  }

  /// Puts the ball where its saved placement says: same edge and height, on
  /// the same display if it's still connected, otherwise the main one.
  func placeBall(animated: Bool = false) {
    let size = ballPanel.frame.width
    let p = model.settings.placement ?? BallPlacement(edge: .right, fraction: 0.55)
    let screen = NSScreen.screens.first { AppController.displayId($0) == p.displayId } ?? NSScreen.main ?? NSScreen.screens[0]
    let v = screen.visibleFrame
    let o = p.origin(in: (Double(v.minX), Double(v.minY), Double(v.width), Double(v.height)), size: Double(size))
    let target = NSRect(x: o.x, y: o.y, width: size, height: size)
    if animated { NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.22; ballPanel.animator().setFrame(target, display: true) } }
    else { ballPanel.setFrame(target, display: true) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.layoutAttached() }
  }

  /// After a drag: snap to the nearest side edge of the screen it was dropped on, and remember it.
  private func snapBall(animated: Bool) {
    let f = ballPanel.frame
    let screen = AppController.screen(for: f)
    let v = screen.visibleFrame
    model.settings.placement = BallPlacement.from(center: Double(f.midX), Double(f.midY), in: (Double(v.minX), Double(v.minY), Double(v.width), Double(v.height)),
                                                  size: Double(f.width), displayId: AppController.displayId(screen))
    model.settings.ballOrigin = nil
    placeBall(animated: animated)
  }

  /// Menu presets: an edge, and a height.
  func moveBall(edge: BallPlacement.Edge? = nil, fraction: Double? = nil) {
    var p = model.settings.placement ?? BallPlacement(edge: .right, fraction: 0.55, displayId: AppController.displayId(AppController.screen(for: ballPanel.frame)))
    if let edge { p.edge = edge }
    if let fraction { p.fraction = fraction }
    model.settings.placement = p
    placeBall(animated: true)
  }

  private var ballOnRight: Bool {
    let screen = AppController.screen(for: ballPanel.frame).visibleFrame
    return ballPanel.frame.midX > screen.midX
  }

  // MARK: - Bindings

  private func bind() {
    model.objectWillChange
      .debounce(for: .milliseconds(30), scheduler: RunLoop.main)
      .sink { [weak self] _ in self?.refresh() }
      .store(in: &cancellables)
    model.$micLevel.sink { [weak self] level in self?.ballView.setLevel(level) }.store(in: &cancellables)
  }

  private var lastAppearance: (BallSkin, String?, Bool)?
  func applyAppearance() {
    let s = model.settings
    if let built = builtSize, built != s.ballSize { setBallSizeFromSettings(); return }
    if let last = lastAppearance, last == (s.skin, s.ballColorHex, s.bounce) { return }
    lastAppearance = (s.skin, s.ballColorHex, s.bounce)
    ballView.configure(skin: s.skin, color: s.ballColorHex.flatMap(NSColor.fromHex), bounce: s.bounce)
    lastBallState = nil
  }

  private var lastBallState: BallState?
  private func refresh() {
    applyAppearance()
    let state = model.ballState
    if state != lastBallState { ballView.apply(state); lastBallState = state }
    if bubblePanel.isVisible, let id = bubbleState.jobId, let job = model.job(id), job.status.isFinished, !job.read {
      model.updateJob(id) { $0.read = true }
    }
    layoutAttached()
    updateToast()
  }

  private var tickCount = 0
  /// Badge on the ball when Wispr Flow is chosen but can't be used.
  func refreshVoiceWarning() {
    let choice = VoiceRouter.choose(preferred: model.settings.voice, wispr: WisprEngine.state(), recentWisprFailures: model.wisprFailures)
    if model.voiceWarning != choice.warning { model.voiceWarning = choice.warning; log("voice: \(choice.warning ?? "Wispr Flow ready")") }
    ballView.setWarning(choice.warning != nil)
  }

  private func tick() {
    tickCount += 1
    if tickCount % 3 == 0, voicePhase == .idle { refreshVoiceWarning() }
    // Auto-hide a finished, unpinned bubble after 25 s without hover.
    guard bubblePanel.isVisible, !bubbleState.pinned, !bubbleState.hovering,
          let id = bubbleState.jobId, let job = model.job(id), job.status.isFinished,
          !model.approvals.contains(where: { $0.jobId == id }) else { return }
    if Date().timeIntervalSince(max(bubbleShownAt, job.finishedAt ?? .distantPast)) > 25 { hideBubble() }
  }

  // MARK: - Gestures

  /// An agent is working (queued, running or waiting for approval).
  private var agentBusy: Bool { model.jobs.contains { $0.status.isActive } }

  /// While busy, a plain click shows what's in progress instead of starting a new request.
  private func showBusy() {
    if let j = model.jobs.filter({ $0.status.isActive }).max(by: { $0.createdAt < $1.createdAt }) { showBubble(j.id, force: true) }
    model.showToast("Still working. ⌃-click the ball to ask something new.", seconds: 3)
  }

  private func ballClicked(control: Bool = false) {
    switch voicePhase {
    case .idle:
      if ClickPolicy.action(agentBusy: agentBusy, control: control) == .showBusy {
        pendingBusy?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.pendingBusy = nil; self?.showBusy() }
        pendingBusy = work  // wait: a double-click is handled on its own
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
        return
      }
      voicePhase = .pending
      let work = DispatchWorkItem { [weak self] in self?.startVoice() }
      pendingStart = work
      // Wait out the double-click window so a double-click doesn't start Wispr.
      DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    case .pending:
      break
    case .starting, .listening:
      // Wait out the double-click window: a second click cancels instead of sending.
      guard pendingStop == nil else { break }
      let work = DispatchWorkItem { [weak self] in self?.pendingStop = nil; self?.stopVoice() }
      pendingStop = work
      DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    case .transcribing:
      model.showToast("Still transcribing…")
    }
  }

  private var pendingStop: DispatchWorkItem?
  private var pendingBusy: DispatchWorkItem?

  private func ballDoubleClicked(control: Bool = false) {
    pendingBusy?.cancel(); pendingBusy = nil
    if voicePhase == .idle || voicePhase == .pending, ClickPolicy.action(agentBusy: agentBusy, control: control) == .showBusy {
      pendingStart?.cancel(); pendingStart = nil; voicePhase = .idle
      showBusy(); return
    }
    pendingStart?.cancel(); pendingStart = nil
    pendingStop?.cancel(); pendingStop = nil
    if voicePhase == .starting || voicePhase == .listening {
      log("double-click during capture: cancelling voice")
      activeEngine?.cancel(); activeEngine = nil
      model.voiceState = .idle; model.captureEngine = nil
    }
    if voicePhase != .transcribing { voicePhase = .idle }
    openComposer(followUp: model.voiceFollowUp)
    model.voiceFollowUp = nil
  }

  // MARK: - Voice

  /// Starts a spoken follow-up to `conversation`.
  func startVoiceFollowUp(_ conversation: UUID) {
    guard voicePhase == .idle else { return }
    model.voiceFollowUp = conversation
    voicePhase = .pending
    startVoice()
  }

  private func startVoice() {
    pendingStart = nil
    guard voicePhase == .pending else { return }
    // Clicking the ball while a follow-up box is open continues that conversation by voice.
    if composerPanel.isVisible {
      if let f = composerState.followUp, model.voiceFollowUp == nil { model.voiceFollowUp = f }
      closeComposer(restore: false)
    }
    hideBubble()  // the previous answer closes before listening starts
    model.toast = nil
    voicePhase = .starting
    voiceStartedAt = Date()
    model.voiceState = .listening
    model.partialTranscript = ""
    let choice = VoiceRouter.choose(preferred: model.settings.voice, wispr: WisprEngine.state(), recentWisprFailures: model.wisprFailures)
    model.voiceWarning = choice.warning
    ballView.setWarning(choice.warning != nil)
    if let w = choice.warning { model.showToast(w) }
    let engine: SpeechEngine = choice.engine == .wispr ? wispr : apple
    model.captureEngine = choice.engine
    activeEngine = engine
    engine.onAutoStop = { [weak self] in
      guard let self, self.voicePhase == .listening else { return }
      log("voice: auto-stop on silence")
      self.stopVoice()
    }
    let anchor = NSPoint(x: ballPanel.frame.midX, y: ballPanel.frame.midY)
    log("voice: start via \(choice.engine.rawValue)\(model.voiceFollowUp.map { " (follow-up \($0.uuidString.prefix(8)))" } ?? "")")
    engine.start(near: anchor) { [weak self] err in
      guard let self, self.activeEngine === engine else { return }
      if let err {
        log("voice: start failed: \(err.message)")
        self.voicePhase = .idle; self.model.voiceState = .idle; self.activeEngine = nil
        self.model.captureEngine = nil; self.model.voiceFollowUp = nil
        self.model.showToast(err.message); self.model.flashBall(.error)
        return
      }
      if self.voicePhase == .starting { self.voicePhase = .listening }
    }
  }

  private func stopVoice() {
    guard let engine = activeEngine, voicePhase == .starting || voicePhase == .listening else { return }
    voicePhase = .transcribing
    model.voiceState = .transcribing
    log(String(format: "voice: stop after %.1fs", Date().timeIntervalSince(voiceStartedAt)))
    engine.stop { [weak self] result in
      guard let self else { return }
      self.voicePhase = .idle
      self.model.voiceState = .idle
      self.model.partialTranscript = ""
      self.activeEngine = nil
      let usedWispr = self.model.captureEngine == .wispr
      let follow = self.model.voiceFollowUp
      self.model.captureEngine = nil
      self.model.voiceFollowUp = nil
      switch result {
      case let .success(text):
        if usedWispr { self.model.wisprFailures = 0 }
        self.submit(text, followUp: follow)
      case let .failure(err):
        if usedWispr, case .timeout = err { self.model.wisprFailures += 1; self.refreshVoiceWarning() }
        self.model.showToast(err.message)
        if err != .nothingHeard { self.model.flashBall(.error) }
      }
    }
  }

  // MARK: - Submitting

  private func submit(_ text: String, followUp: UUID?) {
    if model.settings.slashCommands, let cmd = SlashCommands.parseBuiltin(text) {
      runBuiltin(cmd); return
    }
    switch service.submit(text, followUp: followUp) {
    case let .queued(id):
      showBubble(id, force: false)
    case .duplicate: break
    case .empty: model.showToast("Nothing to send")
    case let .unavailable(msg):
      model.showToast(msg); model.flashBall(.error)
    }
  }

  private func runBuiltin(_ cmd: BuiltinCommand) {
    switch cmd {
    case let .new(prompt):
      if let prompt { submit(prompt, followUp: nil) } else { openComposer(followUp: nil) }
    case let .agent(kind):
      model.settings.agent = kind; model.showToast("Agent: \(kind.displayName)")
    case let .access(mode):
      model.settings.access = mode; model.showToast(mode.displayName)
    case let .profile(name):
      if let p = model.profiles.first(where: { $0.name.lowercased() == name.lowercased() || $0.id == name.lowercased() }) {
        selectProfile(p)
      } else { model.showToast("No profile named \(name)") }
    case .doctor:
      runDoctor()
    case let .prompt(task):
      if let task {
        switch service.submit(task, followUp: nil, promptCreator: true) {
        case let .queued(id): showBubble(id, force: false)
        case let .unavailable(msg): model.showToast(msg)
        default: break
        }
      } else { togglePromptMode() }
    case .help:
      model.showToast("/new  /agent kiro|codex  /read  /full  /profile <name>  /doctor  · other /commands go to the agent")
    }
  }

  // MARK: - Attention (job finished or needs approval)

  private func attention(_ id: UUID) {
    guard let job = model.job(id) else { return }
    let showingThis = bubblePanel.isVisible && bubbleState.jobId == id
    if showingThis { return }
    let bubbleBusy = bubblePanel.isVisible && (bubbleState.pinned || bubbleState.hovering ||
      (bubbleState.jobId.flatMap { model.job($0)?.status.isActive } ?? false))
    let composerOpen = composerPanel.isVisible
    if job.status == .needsApproval {
      // Don't cover another pending approval or a pinned answer; the notification brings this one up.
      let showingOtherApproval = bubblePanel.isVisible && (bubbleState.jobId.map { cur in model.approvals.contains { $0.jobId == cur } } ?? false)
      if !composerOpen, !showingOtherApproval, !bubbleState.pinned { showBubble(id, force: true) }
      notify(title: "tama needs your OK", body: model.approvals.first { $0.jobId == id }?.title ?? job.prompt, jobId: id)
    } else if job.status.isFinished {
      if !bubbleBusy, !composerOpen { showBubble(id, force: true) }
      else { notify(title: "\(model.conversation(job.conversationId)?.agent.displayName ?? "Agent"): \(Theme.statusText(job.status))", body: job.prompt, jobId: id) }
    }
  }

  private func notify(title: String, body: String, jobId: UUID) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = String(body.prefix(140))
    content.userInfo = ["jobId": jobId.uuidString]
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: jobId.uuidString + "-\(Date().timeIntervalSince1970)", content: content, trigger: nil))
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
    if let s = response.notification.request.content.userInfo["jobId"] as? String, let id = UUID(uuidString: s) {
      DispatchQueue.main.async { self.showBubble(id, force: true) }
    }
    completionHandler()
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner])
  }

  // MARK: - Bubble

  private func buildBubble() {
    bubblePanel = makePanel(size: NSSize(width: 400, height: 200), activating: false, key: true)
    let view = BubbleView(model: model, state: bubbleState, service: service,
                          onFollowUp: { [weak self] conv in self?.openComposer(followUp: conv) },
                          onVoiceFollowUp: { [weak self] conv in self?.startVoiceFollowUp(conv) },
                          onFinishPrompt: { [weak self] conv in self?.finishPrompt(conv) },
                          onClose: { [weak self] in self?.hideBubble() })
    bubblePanel.contentView = NSHostingView(rootView: view)
  }

  private func showBubble(_ id: UUID, force: Bool) {
    if !force, bubblePanel.isVisible, let current = bubbleState.jobId, current != id,
       bubbleState.pinned || bubbleState.hovering || (model.job(current)?.status == .needsApproval) {
      return  // don't replace what the user is reading; the dot shows the new item
    }
    if bubbleState.jobId != id { bubbleState.pinned = false }
    bubbleState.jobId = id
    bubbleShownAt = Date()
    if let job = model.job(id), job.status.isFinished { model.updateJob(id) { $0.read = true } }
    layoutAttached()
    bubblePanel.orderFrontRegardless()
    layoutAttached()  // size is known only once it's on screen
  }

  private func hideBubble() {
    bubblePanel.orderOut(nil)
    bubbleState.pinned = false
  }

  /// Positions the bubble, pill and toast next to the ball.
  private func layoutAttached() {
    guard let ballPanel else { return }
    let ball = ballPanel.frame
    let screen = AppController.screen(for: ball).visibleFrame
    let gap: CGFloat = 8

    if bubblePanel.isVisible, let host = bubblePanel.contentView {
      let size = host.fittingSize
      var x = ballOnRight ? ball.minX - size.width - gap : ball.maxX + gap
      x = min(max(x, screen.minX + 4), screen.maxX - size.width - 4)
      var y = ball.maxY - size.height
      y = min(max(y, screen.minY + 4), screen.maxY - size.height - 4)
      bubblePanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    let listening = model.voiceState != .idle
    if listening, let host = pillPanel.contentView {
      let size = host.fittingSize
      var x = ballOnRight ? ball.minX - size.width - 2 : ball.maxX + 2
      x = min(max(x, screen.minX + 4), screen.maxX - size.width - 4)
      let y = ball.midY - size.height / 2
      pillPanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
      if !pillPanel.isVisible { pillPanel.orderFrontRegardless() }
    } else if pillPanel.isVisible {
      pillPanel.orderOut(nil)
    }
    positionToast()
  }

  // MARK: - Pill & toast

  private func buildPill() {
    pillPanel = makePanel(size: NSSize(width: 200, height: 30), activating: false, key: false)
    pillPanel.ignoresMouseEvents = true
    pillPanel.hasShadow = false
    pillPanel.contentView = NSHostingView(rootView: ListeningPill(model: model))
    toastPanel = makePanel(size: NSSize(width: 200, height: 30), activating: false, key: false)
    toastPanel.ignoresMouseEvents = true
    toastPanel.hasShadow = false
  }

  private var lastToast: String?
  private func updateToast() {
    guard model.toast != lastToast else { return }
    lastToast = model.toast
    guard let text = model.toast else { toastPanel.orderOut(nil); return }
    toastPanel.contentView = NSHostingView(rootView: ToastView(text: text))
    positionToast()
    toastPanel.orderFrontRegardless()
  }

  /// Below the ball, on its inner side, kept on screen.
  private func positionToast() {
    guard toastPanel.isVisible || model.toast != nil, let host = toastPanel.contentView else { return }
    let size = host.fittingSize
    let ball = ballPanel.frame
    let v = AppController.screen(for: ball).visibleFrame
    var x = ballOnRight ? ball.maxX - size.width - 6 : ball.minX + 6
    x = min(max(x, v.minX + 4), v.maxX - size.width - 4)
    var y = ball.minY - size.height + 6
    if y < v.minY + 4 { y = ball.maxY - 6 }
    toastPanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
  }

  // MARK: - Composer

  private func buildComposer() {
    composerPanel = makePanel(size: NSSize(width: 680, height: 160), activating: true, key: true)
    let view = ComposerView(model: model, state: composerState,
                            onSubmit: { [weak self] text, follow in
                              self?.composerState.text = ""
                              self?.closeComposer(restore: true)
                              self?.submit(text, followUp: follow)
                            },
                            onClose: { [weak self] in self?.closeComposer(restore: true) },
                            onVoice: { [weak self] follow in
                              guard let self else { return }
                              self.closeComposer(restore: false)
                              if let follow { self.startVoiceFollowUp(follow) } else { self.voicePhase = .pending; self.startVoice() }
                            })
    composerPanel.contentView = NSHostingView(rootView: view)
  }

  private func openComposer(followUp: UUID?) {
    // One thing at a time: an open answer bubble or toast closes before the
    // text box opens, whether it was opened by a click, a menu or a follow-up.
    hideBubble()
    model.toast = nil
    let front = NSWorkspace.shared.frontmostApplication
    if front?.bundleIdentifier != Bundle.main.bundleIdentifier { previousApp = front }
    // Keep an unsent draft if it's for the same conversation.
    if composerState.followUp != followUp { composerState.text = "" }
    composerState.followUp = followUp
    composerState.focusToken += 1
    let host = composerPanel.contentView!
    let size = host.fittingSize
    let screen = NSScreen.withMouse.frame
    // Centred on the screen with the mouse; grows downward from there.
    let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2 + 40)
    composerPanel.setFrame(NSRect(origin: origin, size: size), display: true)
    NSApp.activate(ignoringOtherApps: true)
    composerPanel.makeKeyAndOrderFront(nil)
    // Grow/shrink with content (suggestions, multi-line text).
    composerResize = model.objectWillChange.merge(with: composerState.objectWillChange)
      .debounce(for: .milliseconds(20), scheduler: RunLoop.main)
      .sink { [weak self] _ in
        guard let self, self.composerPanel.isVisible, let host = self.composerPanel.contentView else { return }
        let s = host.fittingSize
        let top = self.composerPanel.frame.maxY
        self.composerPanel.setFrame(NSRect(x: self.composerPanel.frame.minX, y: top - s.height, width: s.width, height: s.height), display: true)
      }
  }
  private var composerResize: AnyCancellable?

  private func closeComposer(restore: Bool) {
    composerPanel.orderOut(nil)
    composerResize = nil
    if restore, let prev = previousApp, !prev.isTerminated { prev.activate() }
    previousApp = nil
  }

  // MARK: - Menu

  private func showMenu(_ event: NSEvent) {
    let m = MenuBuilder(controller: self).build()
    NSMenu.popUpContextMenu(m, with: event, for: ballView)
  }

  func selectProfile(_ p: Profile) {
    model.settings.profileId = p.id
    model.settings.agent = p.agent
    model.settings.access = p.access
    model.settings.kiroMode = p.agentMode
    model.showToast("Profile: \(p.name)")
  }

  func openConversation(_ id: UUID) {
    if let last = model.jobs.filter({ $0.conversationId == id }).max(by: { $0.createdAt < $1.createdAt }) {
      showBubble(last.id, force: true)
    }
  }

  func continueConversation(_ id: UUID) { openComposer(followUp: id) }
  func newConversation() { openComposer(followUp: nil) }

  func editProfiles() {
    model.saveProfiles()
    NSWorkspace.shared.open(model.profilesURL)
  }

  func clearHistory() {
    let active = Set(model.jobs.filter { $0.status.isActive }.map(\.conversationId))
    for c in model.conversations where !active.contains(c.id) {
      service.discardSession(c.id)
      if let sid = c.agentSessionId { service.retire(c.agent, sid) }
    }
    model.jobs.removeAll { !$0.status.isActive }
    model.conversations.removeAll { !active.contains($0.id) }
    hideBubble()
    service.runCleanup(force: true)
  }

  /// Quick switch between asking the agent and creating a prompt.
  func togglePromptMode() {
    model.settings.promptMode.toggle()
    ballView.setPromptMode(model.settings.promptMode)
    model.showToast(model.settings.promptMode ? "Prompt creator on: tell me the task, I'll ask questions and write the prompt" : "Prompt creator off: back to asking your agent", seconds: 3.5)
    log("prompt mode \(model.settings.promptMode ? "on" : "off")")
  }

  /// Ends the interview: the agent writes the prompt now.
  func finishPrompt(_ conversation: UUID) {
    submit("That's all. Write the final prompt now.", followUp: conversation)
  }

  func cleanUpNow() {
    let n = service.runCleanup(force: true)
    model.showToast(n == 0 ? "Nothing to clean up" : "Archived \(n) quick question\(n == 1 ? "" : "s")")
  }

  func toggleKeep(_ id: UUID) {
    model.updateConversation(id) { $0.keep = !($0.keep ?? false) }
    model.showToast(model.conversation(id)?.keep == true ? "Kept: won't be auto-cleaned" : "Can be auto-cleaned")
  }

  func markAllRead() {
    for j in model.jobs where !j.read && j.status.isFinished { model.updateJob(j.id) { $0.read = true } }
  }
}
