import AppKit
import SwiftUI
import MagicBallCore

// MARK: - Shared style

enum Theme {
  static let corner: CGFloat = 18
  static let accent = Color(red: 0.93, green: 0.16, blue: 0.24)
  /// Text stays fully opaque; only surfaces are translucent.
  static let text = Color(red: 0.98, green: 0.95, blue: 0.95)
  /// Opacity of every popup surface (bubble, composer, pill, toast).
  static let surfaceOpacity: Double = 0.5
  static let border = LinearGradient(colors: [Color(red: 1.0, green: 0.27, blue: 0.33).opacity(0.85), .white.opacity(0.18), Color(red: 0.6, green: 0.05, blue: 0.1).opacity(0.7)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
  static func statusColor(_ s: JobStatus) -> Color {
    switch s {
    case .queued: .gray
    case .running: .cyan
    case .needsApproval: .orange
    case .done: .green
    case .failed: .red
    case .cancelled: .gray
    }
  }
  static func statusText(_ s: JobStatus) -> String {
    switch s {
    case .queued: "Queued"
    case .running: "Working"
    case .needsApproval: "Needs your OK"
    case .done: "Done"
    case .failed: "Failed"
    case .cancelled: "Stopped"
    }
  }
}

struct Chip: View {
  var icon: String
  var text: String
  var tint: Color = .secondary
  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: icon).font(.system(size: 10, weight: .semibold))
      Text(text).font(.system(size: 11, weight: .medium))
    }
    .padding(.horizontal, 8).padding(.vertical, 4)
    .foregroundStyle(tint)
    .background(Capsule().fill(Theme.accent.opacity(0.14)))
    .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.45)))
  }
}

/// Frosted surface at 50% opacity with a soft gradient border. Only the
/// surface is translucent; content drawn on top keeps full opacity.
struct GlassBackground: View {
  var corner: CGFloat = Theme.corner
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
    ZStack {
      VisualEffect(material: .hudWindow).opacity(Theme.surfaceOpacity)
      shape.fill(Color(red: 0.06, green: 0.02, blue: 0.03).opacity(Theme.surfaceOpacity * 0.6))
      LinearGradient(colors: [.white.opacity(0.08), .clear], startPoint: .top, endPoint: .bottom)
    }
    .clipShape(shape)
    .overlay(shape.strokeBorder(Theme.border, lineWidth: 1.2))
  }
}

struct GlassCapsule: View {
  var body: some View {
    ZStack {
      VisualEffect(material: .hudWindow).opacity(Theme.surfaceOpacity)
      Capsule().fill(Color(red: 0.06, green: 0.02, blue: 0.03).opacity(Theme.surfaceOpacity * 0.6))
    }
    .clipShape(Capsule())
    .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
  }
}

struct VisualEffect: NSViewRepresentable {
  var material: NSVisualEffectView.Material
  func makeNSView(context: Context) -> NSVisualEffectView {
    let v = NSVisualEffectView(); v.material = material; v.blendingMode = .behindWindow; v.state = .active
    return v
  }
  func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

// MARK: - Answer bubble

final class BubbleState: ObservableObject {
  @Published var jobId: UUID?
  @Published var pinned = false
  @Published var hovering = false
}

struct BubbleView: View {
  @ObservedObject var model: AppModel
  @ObservedObject var state: BubbleState
  var service: AgentService
  var onFollowUp: (UUID) -> Void
  var onVoiceFollowUp: (UUID) -> Void
  var onFinishPrompt: (UUID) -> Void
  var onClose: () -> Void

  var body: some View {
    Group {
      if let id = state.jobId, let job = model.job(id) {
        content(job)
      } else {
        EmptyView()
      }
    }
    .frame(width: 400)
    .foregroundStyle(Theme.text)
    .background(GlassBackground())
    .onHover { state.hovering = $0 }
    .environment(\.colorScheme, .dark)
  }

  private func content(_ job: Job) -> some View {
    let conv = model.conversation(job.conversationId)
    let approvals = model.approvals.filter { $0.jobId == job.id }
    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Circle().fill(Theme.statusColor(job.status)).frame(width: 8, height: 8)
          .shadow(color: Theme.statusColor(job.status), radius: 4)
        Text(Theme.statusText(job.status)).font(.system(size: 12, weight: .semibold))
        if let conv {
          Text(conv.isPromptCreator ? "· ✎ Prompt creator · \(conv.agent.displayName)" : "· \(conv.agent.displayName) · \(conv.access.displayName)")
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Spacer()
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
          Text(elapsed(job, now: ctx.date)).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
        }
        iconButton(state.pinned ? "pin.fill" : "pin", help: "Keep open") { state.pinned.toggle() }
        iconButton("xmark", help: "Close") { onClose() }
      }

      Text(job.prompt)
        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(3)
        .frame(maxWidth: .infinity, alignment: .leading)

      if job.status == .queued, let pos = Scheduler.queuePosition(of: job.id, in: model.jobs) {
        Label(pos > 1 ? "Waiting for \(pos - 1) earlier request\(pos > 2 ? "s" : "") in this conversation" : "Waiting for a free slot", systemImage: "clock")
          .font(.system(size: 12)).foregroundStyle(.secondary)
      }

      if conv?.isPromptCreator == true, !job.answer.isEmpty, job.status == .done {
        promptCreatorBody(job)
      } else if !job.answer.isEmpty {
        ScrollView {
          Text(markdown(job.answer))
            .font(.system(size: 13.5)).lineSpacing(2)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 300)
        .fixedSize(horizontal: false, vertical: true)
      } else if job.status == .running {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text(model.activity[job.id] ?? "Thinking…").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
      }

      if job.status == .running, !job.answer.isEmpty, let act = model.activity[job.id] {
        Text(act).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
      }

      if let err = job.error {
        Text(err).font(.system(size: 12)).foregroundStyle(.red.opacity(0.9)).textSelection(.enabled)
      }

      ForEach(approvals) { a in approvalCard(a) }

      HStack(spacing: 8) {
        if job.status.isActive {
          Button { service.cancel(job.id) } label: { Label("Stop", systemImage: "stop.fill") }
            .buttonStyle(PillButton(tint: .red))
        }
        if !job.answer.isEmpty {
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(job.answer, forType: .string)
            model.showToast("Copied")
          } label: { Label("Copy", systemImage: "doc.on.doc") }
            .buttonStyle(PillButton())
        }
        Button { onFollowUp(job.conversationId) } label: { Label("Follow up", systemImage: "arrowshape.turn.up.left") }
          .buttonStyle(PillButton())
        Button { onVoiceFollowUp(job.conversationId) } label: { Image(systemName: "mic.fill") }
          .buttonStyle(PillButton()).help("Say your follow-up")
        Spacer()
        let count = model.jobs.filter { $0.conversationId == job.conversationId }.count
        if count > 1 { Text("\(count) messages").font(.system(size: 11)).foregroundStyle(.secondary) }
      }
    }
    .padding(16)
  }

  /// Questions with a readiness bar, or the finished prompt with Copy.
  @ViewBuilder private func promptCreatorBody(_ job: Job) -> some View {
    switch PromptCraft.parse(job.answer) {
    case let .questions(qs, readiness):
      VStack(alignment: .leading, spacing: 8) {
        if let r = readiness {
          HStack(spacing: 8) {
            Text("Ready \(r)%").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            GeometryReader { g in
              ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.1))
                Capsule().fill(Theme.accent).frame(width: g.size.width * CGFloat(min(max(r, 0), 100)) / 100)
              }
            }.frame(height: 5)
          }
        }
        ForEach(Array(qs.enumerated()), id: \.offset) { i, q in
          HStack(alignment: .top, spacing: 8) {
            Text("\(i + 1)").font(.system(size: 11, weight: .bold)).frame(width: 18, height: 18)
              .background(Circle().fill(Theme.accent.opacity(0.25)))
            Text(q).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          }
        }
        HStack(spacing: 8) {
          Button { onFollowUp(job.conversationId) } label: { Label("Answer", systemImage: "keyboard") }.buttonStyle(PillButton(tint: Theme.accent, filled: true))
          Button { onVoiceFollowUp(job.conversationId) } label: { Label("Say it", systemImage: "mic.fill") }.buttonStyle(PillButton())
          Spacer()
          Button { onFinishPrompt(job.conversationId) } label: { Label("Write it now", systemImage: "wand.and.stars") }.buttonStyle(PillButton())
        }
      }
    case let .final(prompt):
      VStack(alignment: .leading, spacing: 8) {
        Label("Prompt ready", systemImage: "checkmark.seal.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
        ScrollView {
          Text(prompt).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        }
        .frame(maxHeight: 280).fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.35)))
        HStack {
          Button {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(prompt, forType: .string)
            model.showToast("Prompt copied")
          } label: { Label("Copy prompt", systemImage: "doc.on.doc.fill") }.buttonStyle(PillButton(tint: Theme.accent, filled: true))
          Button { onFollowUp(job.conversationId) } label: { Label("Change something", systemImage: "pencil") }.buttonStyle(PillButton())
          Spacer()
          Text("\(prompt.count) chars").font(.system(size: 11)).foregroundStyle(.secondary)
        }
      }
    case let .other(text):
      Text(markdown(text)).font(.system(size: 13.5)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func approvalCard(_ a: ApprovalRequest) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Label("Allow this action?", systemImage: "exclamationmark.shield.fill")
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.orange)
      Text(a.title).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.3 * Theme.surfaceOpacity * 2)))
      Text(a.reason).font(.system(size: 11)).foregroundStyle(.secondary)
      HStack {
        Button("Deny") { service.resolve(a.id, allow: false, always: false) }.buttonStyle(PillButton(tint: .red))
        Spacer()
        Button("Always allow") { service.resolve(a.id, allow: true, always: true) }.buttonStyle(PillButton())
        Button("Allow once") { service.resolve(a.id, allow: true, always: false) }.buttonStyle(PillButton(tint: .orange, filled: true))
      }
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 12).fill(.orange.opacity(0.08)))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.orange.opacity(0.35)))
  }

  private func iconButton(_ name: String, help: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Image(systemName: name).font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 22) }
      .buttonStyle(.plain).foregroundStyle(.secondary).help(help)
      .background(Circle().fill(.white.opacity(0.06)))
  }

  private func elapsed(_ job: Job, now: Date) -> String {
    let start = job.startedAt ?? job.createdAt
    let end = job.finishedAt ?? now
    let s = Int(end.timeIntervalSince(start))
    return s < 60 ? "\(s)s" : "\(s / 60)m \(s % 60)s"
  }

  private func markdown(_ s: String) -> AttributedString {
    (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
  }
}

struct PillButton: ButtonStyle {
  var tint: Color = .white
  var filled = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 12, weight: .medium))
      .padding(.horizontal, 10).padding(.vertical, 5)
      .foregroundStyle(filled ? .black : tint.opacity(0.95))
      .background(Capsule().fill(filled ? AnyShapeStyle(tint) : AnyShapeStyle(Theme.accent.opacity(configuration.isPressed ? 0.3 : 0.15))))
      .overlay(Capsule().strokeBorder(Theme.accent.opacity(filled ? 0 : 0.45)))
  }
}

// MARK: - Composer (double-click)

final class ComposerState: ObservableObject {
  @Published var text = ""
  @Published var followUp: UUID?
  @Published var selected = 0
  @Published var focusToken = 0
}

struct ComposerView: View {
  @ObservedObject var model: AppModel
  @ObservedObject var state: ComposerState
  var onSubmit: (String, UUID?) -> Void
  var onClose: () -> Void
  var onVoice: (UUID?) -> Void
  @FocusState private var focused: Bool

  private var suggestions: [SlashCommand] {
    guard model.settings.slashCommands, let q = SlashCommands.activeQuery(state.text) else { return [] }
    return SlashCommands.suggestions(for: q, commands: model.commands(for: model.settings.agent))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: "sparkles").foregroundStyle(Theme.accent)
        if let id = state.followUp, let conv = model.conversation(id) {
          Chip(icon: "arrowshape.turn.up.left", text: "Continue: \(conv.title)", tint: .primary)
          Button { state.followUp = nil } label: { Image(systemName: "xmark.circle.fill") }
            .buttonStyle(.plain).foregroundStyle(.secondary).help("Start a new conversation instead")
        } else if model.settings.promptMode {
          Button { model.settings.promptMode = false } label: { Chip(icon: "pencil.and.outline", text: "Prompt creator", tint: Theme.accent) }
            .buttonStyle(.plain).help("Writes a prompt for an AI agent. Click to switch back to asking your agent.")
        } else {
          Button { model.settings.promptMode = true } label: { Chip(icon: "plus.bubble", text: "New conversation", tint: .primary) }
            .buttonStyle(.plain).help("Click (or ⌥-click the ball) to switch to the prompt creator")
        }
        Spacer()
        Button { onVoice(state.followUp) } label: { Image(systemName: "mic.fill").font(.system(size: 12, weight: .semibold)) }
          .buttonStyle(PillButton()).help(state.followUp == nil ? "Say it instead" : "Say your follow-up")
        let agent = state.followUp.flatMap { model.conversation($0)?.agent } ?? model.settings.agent
        let access = state.followUp.flatMap { model.conversation($0)?.access } ?? model.settings.access
        Chip(icon: "person.crop.circle", text: model.currentProfile.name)
        Chip(icon: "cpu", text: agent.displayName)
        Chip(icon: access == .readOnly ? "eye" : "bolt.fill", text: access.displayName, tint: access == .readOnly ? .secondary : .orange)
      }

      TextField(state.followUp.flatMap { model.conversation($0) }?.isPromptCreator == true ? "Your answers…"
                : (state.followUp == nil && model.settings.promptMode ? "Describe the task you want a prompt for…" : "Ask anything…"),
                text: $state.text, axis: .vertical)
        .textFieldStyle(.plain)
        .font(.system(size: 20, weight: .regular))
        .lineLimit(1...8)
        .focused($focused)
        .onKeyPress(.return, phases: .down) { press in
          if press.modifiers.contains(.shift) { state.text += "\n"; return .handled }
          if !suggestions.isEmpty { complete(); return .handled }
          submit(); return .handled
        }
        .onKeyPress(.tab) { if !suggestions.isEmpty { complete(); return .handled }; return .ignored }
        .onKeyPress(.downArrow) { if !suggestions.isEmpty { state.selected = min(state.selected + 1, suggestions.count - 1); return .handled }; return .ignored }
        .onKeyPress(.upArrow) { if !suggestions.isEmpty { state.selected = max(state.selected - 1, 0); return .handled }; return .ignored }
        .onKeyPress(.escape) { onClose(); return .handled }
        .onChange(of: state.text) { state.selected = 0 }

      if !suggestions.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          ForEach(Array(suggestions.enumerated()), id: \.element.id) { i, cmd in
            HStack(spacing: 10) {
              Text("/\(cmd.name)").font(.system(size: 13, weight: .semibold, design: .monospaced))
              Text(cmd.description).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
              Spacer()
              Text(cmd.source == .builtin ? "tama" : model.settings.agent.displayName)
                .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(i == state.selected ? Theme.accent.opacity(0.28) : .clear))
            .contentShape(Rectangle())
            .onTapGesture { state.selected = i; complete() }
          }
        }
      }

      HStack(spacing: 14) {
        hint("return", "Send"); hint("shift return", "New line")
        if model.settings.slashCommands { hint("/", "Commands") }
        hint("esc", "Close")
        Spacer()
        let active = model.jobs.filter { $0.status.isActive }.count
        if active > 0 { Text("\(active) running").font(.system(size: 11)).foregroundStyle(.cyan) }
      }
    }
    .padding(20)
    .frame(width: 680)
    .foregroundStyle(Theme.text)
    .background(GlassBackground())
    .environment(\.colorScheme, .dark)
    .onAppear { focused = true }
    .onChange(of: state.focusToken) { focused = true }
  }

  private func hint(_ key: String, _ label: String) -> some View {
    HStack(spacing: 4) {
      Text(key).font(.system(size: 10, weight: .semibold, design: .monospaced))
        .padding(.horizontal, 5).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.accent.opacity(0.18)))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.accent.opacity(0.4)))
      Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
    }
  }

  private func complete() {
    guard state.selected < suggestions.count else { return }
    state.text = "/\(suggestions[state.selected].name) "
  }

  private func submit() {
    let text = state.text
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    onSubmit(text, state.followUp)
  }
}

// MARK: - Listening pill (next to the ball while capturing voice)

struct ListeningPill: View {
  @ObservedObject var model: AppModel
  var body: some View {
    HStack(spacing: 8) {
      Circle().fill(model.voiceState == .transcribing ? .orange : .red).frame(width: 7, height: 7)
      Text(label).font(.system(size: 12, weight: .medium)).lineLimit(1)
    }
    .foregroundStyle(Theme.text)
    .padding(.horizontal, 12).padding(.vertical, 7)
    .background(GlassCapsule())
    .environment(\.colorScheme, .dark)
    .fixedSize()
  }

  private var label: String {
    if model.voiceState == .transcribing { return "Transcribing…" }
    if !model.partialTranscript.isEmpty { return String(model.partialTranscript.suffix(48)) }
    let follow = model.voiceFollowUp.flatMap { model.conversation($0) }.map { $0.isPromptCreator ? "Answer · " : "Follow-up · " }
      ?? (model.settings.promptMode ? "Prompt task · " : "")
    return (model.captureEngine == .wispr ? "\(follow)Listening with Wispr" : "\(follow)Listening") + " · click to send"
  }
}

struct ToastView: View {
  var text: String
  var body: some View {
    Text(text).font(.system(size: 12, weight: .medium))
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 12).padding(.vertical, 7)
      .background(GlassCapsule())
      .environment(\.colorScheme, .dark)
      .fixedSize()
  }
}
