import AppKit
import MagicBallCore

/// Right-click menu. Built fresh each time so it reflects current state.
final class MenuBuilder: NSObject {
  private let c: AppController
  private var model: AppModel { c.model }
  private var actions: [() -> Void] = []

  init(controller: AppController) { self.c = controller }

  func build() -> NSMenu {
    let m = NSMenu()
    m.autoenablesItems = false
    m.addItem(item("New conversation…", icon: "plus.bubble") { [c] in c.newConversation() })
    m.addItem(toggle("Prompt creator (⌥-click the ball)", icon: "pencil.and.outline", on: model.settings.promptMode) { [c] in c.togglePromptMode() })
    m.addItem(.separator())
    m.addItem(sub("Conversations", icon: "bubble.left.and.bubble.right", conversationsMenu()))
    m.addItem(sub("Agent", icon: "cpu", agentMenu(), detail: model.settings.agent.displayName))
    m.addItem(sub("Profile", icon: "person.crop.circle", profileMenu(), detail: model.currentProfile.name))
    m.addItem(sub("Access", icon: model.settings.access == .readOnly ? "eye" : "bolt.fill", accessMenu(), detail: model.settings.access.displayName))
    m.addItem(sub("Voice", icon: model.voiceWarning == nil ? "waveform" : "exclamationmark.triangle", voiceMenu(), detail: model.voiceWarning == nil ? model.settings.voice.displayName : "Apple (Wispr unavailable)"))
    m.addItem(sub("Appearance", icon: "paintpalette", appearanceMenu(), detail: model.settings.skin.displayName))
    let pm2 = NSMenu(); pm2.autoenablesItems = false
    pm2.addItem(toggle("Use my agent memory files", icon: "brain", on: model.settings.promptUsesMemory) { [model] in model.settings.promptUsesMemory.toggle() })
    pm2.addItem(item("Add memory folders…", icon: "folder.badge.plus") {
      let url = MemoryScanner.extraSourcesURL
      if !FileManager.default.fileExists(atPath: url.path) {
        try? "# One folder or file per line. tama reads .md, .txt and .mdc files here, read-only, for the prompt creator.\n".write(to: url, atomically: true, encoding: .utf8)
      }
      NSWorkspace.shared.open(url)
    })
    m.addItem(sub("Prompt creator", icon: "pencil.and.outline", pm2))
    m.addItem(toggle("Slash commands", icon: "command", on: model.settings.slashCommands) { [model] in model.settings.slashCommands.toggle() })
    let active = model.jobs.filter { $0.status.isActive }
    if !active.isEmpty {
      m.addItem(.separator())
      m.addItem(item("Stop all (\(active.count) running)", icon: "stop.circle") { [c] in c.service.cancelAll() })
    }
    m.addItem(.separator())
    m.addItem(item("Mark all as read", icon: "checkmark.circle") { [c] in c.markAllRead() })
    m.addItem(item("Doctor…", icon: "stethoscope") { [c] in c.runDoctor() })
    m.addItem(item("Open log", icon: "doc.text.magnifyingglass") { NSWorkspace.shared.open(logURL) })
    m.addItem(item("Quit tama", icon: "power") { NSApp.terminate(nil) })
    objc_setAssociatedObject(m, "builder", self, .OBJC_ASSOCIATION_RETAIN)
    return m
  }

  private func conversationsMenu() -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false
    let recent = model.conversations.filter { $0.archivedAt == nil }.sorted { $0.updatedAt > $1.updatedAt }.prefix(12)
    let archived = model.conversations.filter { $0.archivedAt != nil }.sorted { ($0.archivedAt ?? .distantPast) > ($1.archivedAt ?? .distantPast) }.prefix(15)
    if recent.isEmpty { m.addItem(disabled("No conversations yet")) }
    for conv in recent {
      let jobs = model.jobs.filter { $0.conversationId == conv.id }
      let last = jobs.max { $0.createdAt < $1.createdAt }
      let status = last.map { Theme.statusText($0.status) } ?? ""
      let unread = jobs.contains { !$0.read && $0.status.isFinished }
      let sm = NSMenu(); sm.autoenablesItems = false
      sm.addItem(item("Open", icon: "text.bubble") { [c] in c.openConversation(conv.id) })
      sm.addItem(item("Continue…", icon: "arrowshape.turn.up.left") { [c] in c.continueConversation(conv.id) })
      sm.addItem(item("Continue by voice", icon: "mic") { [c] in c.startVoiceFollowUp(conv.id) })
      let keep = item("Keep (don't auto-clean)", icon: "bookmark") { [c] in c.toggleKeep(conv.id) }
      keep.state = conv.keep == true ? .on : .off
      sm.addItem(keep)
      if let last, last.status.isActive {
        sm.addItem(item("Stop", icon: "stop.fill") { [c] in c.service.cancel(last.id) })
      }
      sm.addItem(.separator())
      sm.addItem(disabled("\(conv.agent.displayName) · \(conv.access.displayName) · \(jobs.count) message\(jobs.count == 1 ? "" : "s")"))
      let life = model.lifespan(conv)
      sm.addItem(disabled(life.lifespan == .ephemeral && conv.keep != true ? "Quick question: archived after a day" : "Kept (\(life.reason))"))
      let title = (unread ? "● " : "") + conv.title
      m.addItem(sub(title, icon: icon(for: last?.status), sm, detail: status))
    }
    if !archived.isEmpty {
      let am = NSMenu(); am.autoenablesItems = false
      am.addItem(disabled("Agent sessions deleted. Continue starts a fresh one with a recap."))
      for conv in archived {
        let sm = NSMenu(); sm.autoenablesItems = false
        sm.addItem(item("Open", icon: "text.bubble") { [c] in c.openConversation(conv.id) })
        sm.addItem(item("Continue…", icon: "arrowshape.turn.up.left") { [c] in c.continueConversation(conv.id) })
        am.addItem(sub(conv.title, icon: "archivebox", sm))
      }
      m.addItem(.separator())
      m.addItem(sub("Archived", icon: "archivebox", am, detail: "\(archived.count)"))
    }
    m.addItem(.separator())
    m.addItem(toggle("Auto-clean quick questions", icon: "sparkles", on: model.settings.autoClean) { [model] in model.settings.autoClean.toggle() })
    m.addItem(item("Clean up now", icon: "wand.and.stars") { [c] in c.cleanUpNow() })
    if !recent.isEmpty {
      m.addItem(item("Clear history", icon: "trash") { [c] in c.clearHistory() })
    }
    return m
  }

  private func icon(for status: JobStatus?) -> String {
    switch status {
    case .running, .queued: "ellipsis.circle"
    case .needsApproval: "exclamationmark.circle"
    case .failed: "xmark.circle"
    case .done: "checkmark.circle"
    default: "circle"
    }
  }

  private func agentMenu() -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false
    for kind in AgentKind.allCases {
      let st = model.agentStatus[kind] ?? AgentStatus()
      let label = st.label.isEmpty ? kind.displayName : "\(kind.displayName) — \(st.label)"
      let i = item(label, icon: kind == .kiro ? "k.circle" : "c.circle") { [model] in model.settings.agent = kind }
      i.state = model.settings.agent == kind ? .on : .off
      i.isEnabled = st.ready
      if let note = st.note { i.toolTip = note }
      m.addItem(i)
    }
    m.addItem(.separator())
    for name in ["Claude Code", "Cursor Agent"] {
      m.addItem(disabled("\(name) — coming next"))
    }
    m.addItem(.separator())
    m.addItem(item("Refresh agents", icon: "arrow.clockwise") { [c] in AgentDiscovery.discover(into: c.model) })
    return m
  }

  private func profileMenu() -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false
    for p in model.profiles {
      let i = item("\(p.name)", icon: "person") { [c] in c.selectProfile(p) }
      i.state = model.settings.profileId == p.id ? .on : .off
      i.toolTip = "\(p.agent.displayName) · \(p.access.displayName)\n\(p.instructions)"
      m.addItem(i)
    }
    m.addItem(.separator())
    if !model.kiroModes.isEmpty {
      let km = NSMenu(); km.autoenablesItems = false
      let def = item("Kiro default", icon: "circle.dashed") { [model] in model.settings.kiroMode = nil }
      def.state = model.settings.kiroMode == nil ? .on : .off
      km.addItem(def)
      km.addItem(.separator())
      for mode in model.kiroModes {
        let i = item(mode.name, icon: "person.crop.square") { [model] in model.settings.kiroMode = mode.id }
        i.state = model.settings.kiroMode == mode.id ? .on : .off
        km.addItem(i)
      }
      let name = model.kiroModes.first { $0.id == model.settings.kiroMode }?.name ?? "Default"
      m.addItem(sub("Kiro agent", icon: "k.circle", km, detail: name))
      m.addItem(.separator())
    }
    m.addItem(item("Edit profiles…", icon: "square.and.pencil") { [c] in c.editProfiles() })
    m.addItem(item("Reload profiles", icon: "arrow.clockwise") { [model] in model.loadProfiles(); model.showToast("Profiles reloaded") })
    return m
  }

  private func accessMenu() -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false
    let ro = item("Read only", icon: "eye") { [model] in model.settings.access = .readOnly }
    ro.state = model.settings.access == .readOnly ? .on : .off
    ro.toolTip = "Reads run automatically. Changes are blocked."
    let full = item("Full access", icon: "bolt.fill") { [model] in model.settings.access = .full }
    full.state = model.settings.access == .full ? .on : .off
    full.toolTip = "Reads and edits run automatically. Destructive actions ask first."
    m.addItem(ro); m.addItem(full)
    if !model.settings.alwaysAllowed.isEmpty {
      m.addItem(.separator())
      m.addItem(item("Forget \(model.settings.alwaysAllowed.count) always-allowed action(s)", icon: "arrow.uturn.backward") { [model] in model.settings.alwaysAllowed.removeAll() })
    }
    return m
  }

  private func appearanceMenu() -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false
    m.addItem(disabled("Ball"))
    for skin in BallSkin.allCases {
      let i = item(skin.displayName, icon: skin.icon) { [c] in c.setSkin(skin) }
      i.state = model.settings.skin == skin ? .on : .off
      m.addItem(i)
    }
    m.addItem(.separator())
    let pm = NSMenu(); pm.autoenablesItems = false
    let p = model.settings.placement
    let l = item("Left edge", icon: "arrow.left.to.line") { [c] in c.moveBall(edge: .left) }; l.state = p?.edge == .left ? .on : .off
    let r = item("Right edge", icon: "arrow.right.to.line") { [c] in c.moveBall(edge: .right) }; r.state = p?.edge != .left ? .on : .off
    pm.addItem(l); pm.addItem(r); pm.addItem(.separator())
    for (name, f, icon) in [("Top", 0.95, "arrow.up.to.line"), ("Middle", 0.5, "minus"), ("Bottom", 0.05, "arrow.down.to.line")] {
      pm.addItem(item(name, icon: icon) { [c] in c.moveBall(fraction: f) })
    }
    pm.addItem(.separator())
    pm.addItem(disabled("Or drag the ball anywhere; it snaps to the nearest edge."))
    m.addItem(sub("Position", icon: "arrow.up.and.down.and.arrow.left.and.right", pm))
    m.addItem(.separator())
    m.addItem(disabled("Size"))
    for size in BallSize.allCases {
      let i = item(size.displayName, icon: size == .small ? "circle.fill" : (size == .medium ? "circle.circle" : "largecircle.fill.circle")) { [c] in c.setBallSize(size) }
      i.state = model.settings.ballSize == size ? .on : .off
      m.addItem(i)
    }
    m.addItem(.separator())
    let cm = NSMenu(); cm.autoenablesItems = false
    let current = model.settings.ballColorHex
    let def = item("Default (Violet)", icon: "circle.dashed") { [c] in c.setBallColor(nil) }
    def.state = current == nil && model.settings.skin == .orb ? .on : .off
    cm.addItem(def)
    cm.addItem(.separator())
    for (name, hex) in BallColors.presets {
      let h = String(format: "%06X", hex)
      let i = item(name) { [c] in c.setBallColor(h) }
      i.image = swatch(NSColor(hex: hex))
      i.state = current == h && model.settings.skin == .orb ? .on : .off
      cm.addItem(i)
    }
    cm.addItem(.separator())
    cm.addItem(item("Custom…", icon: "eyedropper") { [c] in c.pickCustomColor() })
    let colorItem = sub("Orb colour", icon: "drop.fill", cm)
    if let current, let col = NSColor.fromHex(current) { colorItem.image = swatch(col) }
    m.addItem(colorItem)
    m.addItem(.separator())
    m.addItem(toggle("Bounce when idle", icon: "arrow.up.and.down", on: model.settings.bounce) { [model] in model.settings.bounce.toggle() })
    return m
  }

  private func swatch(_ color: NSColor) -> NSImage {
    NSImage(size: NSSize(width: 14, height: 14), flipped: false) { r in
      color.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
      NSColor.white.withAlphaComponent(0.5).setStroke(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).stroke()
      return true
    }
  }

  private func voiceMenu() -> NSMenu {
    let m = NSMenu(); m.autoenablesItems = false
    for v in VoiceEngineKind.allCases {
      let label = v == .wispr ? "Wispr Flow (uses Wispr's own dictation bar)" : "Apple on-device (uses your Wispr dictionary words)"
      let i = item(label, icon: v == .wispr ? "w.circle" : "apple.logo") { [c] in c.model.settings.voice = v; c.refreshVoiceWarning() }
      i.state = model.settings.voice == v ? .on : .off
      if v == .wispr, !WisprEngine.isInstalled { i.isEnabled = false; i.title += " — not installed" }
      m.addItem(i)
    }
    if let w = model.voiceWarning { m.addItem(.separator()); m.addItem(disabled("⚠︎ \(w)")) }
    m.addItem(.separator())
    m.addItem(toggle("Stop on silence (Apple)", icon: "speaker.slash", on: model.settings.stopOnSilence) { [model] in model.settings.stopOnSilence.toggle() })
    return m
  }

  // MARK: item helpers

  private func item(_ title: String, icon: String? = nil, _ action: @escaping () -> Void) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: "")
    i.target = self
    i.tag = actions.count
    actions.append(action)
    if let icon { i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
    return i
  }

  private func toggle(_ title: String, icon: String, on: Bool, _ action: @escaping () -> Void) -> NSMenuItem {
    let i = item(title, icon: icon, action)
    i.state = on ? .on : .off
    return i
  }

  private func sub(_ title: String, icon: String, _ menu: NSMenu, detail: String? = nil) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
    if let detail, !detail.isEmpty {
      let s = NSMutableAttributedString(string: title)
      s.append(NSAttributedString(string: "   \(detail)", attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.menuFont(ofSize: 12)]))
      i.attributedTitle = s
    }
    i.submenu = menu
    return i
  }

  private func disabled(_ title: String) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    i.isEnabled = false
    return i
  }

  @objc private func run(_ sender: NSMenuItem) {
    guard sender.tag < actions.count else { return }
    actions[sender.tag]()
  }
}
