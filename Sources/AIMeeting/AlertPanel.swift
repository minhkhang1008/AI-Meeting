import AppKit
import MeetingCore
import SwiftUI

/// Floats above every app, including full-screen ones, without taking keyboard focus from the current work.
@MainActor
final class AlertPanel: NSObject, NSWindowDelegate {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true } // Needed to type in the text field.
    }

    private let engine: MeetingEngine
    private let panel: Panel

    init(engine: MeetingEngine) {
        self.engine = engine
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300),
                      styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        super.init()
        panel.title = "AI Meeting"
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        // Letting SwiftUI resize the window itself crashes when the content changes during a layout pass.
        let host = NSHostingView(rootView: AlertView(engine: engine, resize: { [weak self] in self?.fit($0) }, hide: { [weak self] in
            self?.panel.orderOut(nil)
        }))
        host.sizingOptions = []
        panel.contentView = host
    }

    func show() {
        if panel.isVisible { return panel.orderFrontRegardless() } // The user may have moved it.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: area.maxX - panel.frame.width - 16, y: area.maxY - 16))
        }
        panel.orderFrontRegardless()
    }

    /// Grows downwards so the top of the alert stays where the user is looking.
    private func fit(_ size: CGSize) {
        DispatchQueue.main.async { [panel] in
            guard size.height > 0, let content = panel.contentView else { return }
            let extra = size.height + content.safeAreaInsets.top - content.frame.height
            guard abs(extra) > 0.5 else { return }
            var frame = panel.frame
            frame.origin.y -= extra
            frame.size.height += extra
            panel.setFrame(frame, display: true)
        }
    }

    func windowWillClose(_ notification: Notification) {
        engine.dismissCall()
        engine.dismissNotices()
    }
}

struct AlertView: View {
    @ObservedObject var engine: MeetingEngine
    let resize: (CGSize) -> Void
    let hide: () -> Void
    @State private var fact = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let call = engine.call { content(call) }
            if engine.call != nil, !engine.notices.isEmpty { Divider() }
            ForEach(engine.notices.reversed()) { notice($0) }
        }
        .padding(16)
        .frame(width: 440, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self, of: \.size, action: resize)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: engine.call == nil && engine.notices.isEmpty) { _, gone in if gone { hide() } }
    }

    private func notice(_ notice: Notice) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Label(notice.topic, systemImage: "bell").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(notice.note.isEmpty ? (engine.config.aiWatch ? "Có thể khớp, AI đang xem" : "Khớp từ khóa cần báo") : notice.note).font(.headline)
                Text("“\(notice.quote)”").font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button { engine.dismissNotice(notice.id) } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Đóng").accessibilityLabel("Đóng")
        }
    }

    @ViewBuilder private var autoReply: some View {
        switch engine.autoReply {
        case .waiting(let end):
            HStack {
                Text(engine.rehearsing ? "Diễn tập: sẽ giả vờ gửi sau " : "Tự gửi riêng cho \(engine.config.autoReplyTo) sau ") + Text(end, style: .timer)
                Spacer()
                Button("Đừng gửi") { engine.iAmHere() }
            }
            .font(.callout)
        case .sending: Text("Đang gửi cho \(engine.config.autoReplyTo)").font(.callout)
        case .sent(let text): Label((engine.rehearsing ? "Diễn tập, không gửi thật" : "Đã gửi cho \(engine.config.autoReplyTo)") + ": “\(text)”", systemImage: "checkmark.circle").font(.callout)
        case .failed(let reason): Text("Không gửi được: \(reason)").font(.callout).foregroundStyle(.red)
        case .silent: Text("Theo câu mẫu của bạn, không gửi gì.").font(.callout)
        case .stopped, nil: EmptyView()
        }
    }

    @ViewBuilder private func content(_ call: ActiveCall) -> some View {
        if engine.alarmRinging {
            Button { engine.iAmHere() } label: { Label("Tôi đây, tắt báo thức", systemImage: "alarm").font(.title3).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
        }
        if engine.canSendNow, let chat = call.answer?.chat, !chat.isEmpty, call.state == .ready {
            Button { engine.sendNow(chat) } label: { Label("Gửi: “\(chat)”", systemImage: "paperplane").frame(maxWidth: .infinity) }
                .controlSize(.large).disabled(engine.autoReply == .sending)
                .help("Tắt báo thức và gửi riêng cho \(engine.config.autoReplyTo)")
        }
        Text("“\(call.quote)”").font(.callout).foregroundStyle(.secondary).lineLimit(3)

        if let answer = call.answer, answer.verdict == .mentioned {
            Text(answer.question).font(.headline)
        } else if let answer = call.answer {
            Text(answer.question).font(.headline)
            if !answer.todo.isEmpty {
                section("Việc cần làm") {
                    ForEach(answer.todo, id: \.self) { Text("• \($0)") }
                }
            }
            section("Nói ngay") {
                Text(answer.spoken).font(.title3.weight(.medium)).textSelection(.enabled)
            }
            section("Gửi vào chat") {
                HStack(alignment: .top) {
                    Text(answer.chat).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Sao chép") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(answer.chat, forType: .string)
                    }
                }
            }
            if !answer.missing.isEmpty {
                Label("Cần bạn bổ sung: \(answer.missing)", systemImage: "questionmark.circle").font(.callout).foregroundStyle(.orange)
            }
        }

        switch call.state {
        case .thinking:
            HStack { ProgressView().controlSize(.small); Text(call.answer == nil ? "AI đang soạn câu trả lời" : "AI đang soạn lại") }
        case .mentioned: Text("Họ nhắc tới bạn, có thể không cần trả lời.").foregroundStyle(.secondary)
        case .notForUser: Text("Có vẻ họ không gọi bạn. Cửa sổ này sẽ tự đóng.").font(.headline)
        case .failed(let reason): Text("AI chưa trả lời được: \(reason)").foregroundStyle(.red)
        case .ready:
            if call.answer == nil, !engine.config.aiCall {
                Text("Đã tắt AI phân tích và gợi ý trả lời.").font(.callout).foregroundStyle(.secondary)
            }
        }
        autoReply
        let quick = engine.config.replyExamples.map(\.reply).filter { !Config.isSilence($0) }
        if !quick.isEmpty, engine.canSendNow {
            Menu("Gửi nhanh câu của tôi") { ForEach(Array(Set(quick)).sorted(), id: \.self) { text in Button(text) { engine.sendNow(text) } } }
                .disabled(engine.autoReply == .sending)
        }

        if engine.config.aiCall {
            TextField("Thêm thông tin để soạn lại, ví dụ: thứ Năm xong", text: $fact)
                .textFieldStyle(.roundedBorder)
                .onSubmit { engine.addFact(fact); fact = "" }
        }

        HStack {
            Button(engine.muted ? "Mở tiếng Zoom" : "Tắt tiếng Zoom") { engine.setMuted(!engine.muted) }
            Spacer()
            Button(engine.muted ? "Xong" : "Xong và tắt tiếng") {
                if !engine.muted { engine.setMuted(true) }
                engine.dismissCall()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            content()
        }
    }
}
