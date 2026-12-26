import MeetingCore
import SwiftUI

struct MainView: View {
    private enum Tab: String, CaseIterable { case notes = "Ghi chú", chat = "Hỏi AI", trials = "Thử trả lời", schedule = "Lịch họp" }
    @ObservedObject var engine: MeetingEngine
    let scheduler: MeetingScheduler
    @AppStorage("tab") private var tab = Tab.notes
    @State private var question = ""
    @State private var testResult = ""
    @State private var testing = false
    @State private var showAIFeatures = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Circle().fill(engine.phase == .running ? .green : .secondary).frame(width: 9, height: 9)
                Text(engine.statusText).font(.headline)
                Spacer()
                if engine.phase == .running {
                    Button { engine.setMuted(!engine.muted) } label: {
                        Label(engine.muted ? "Mở tiếng Zoom" : "Tắt tiếng Zoom", systemImage: engine.muted ? "speaker.slash" : "speaker.wave.2")
                    }
                }
                if engine.phase == .idle {
                    Button("Chạy thử") { Task { await engine.runDemo() } }
                        .help("Phát một cuộc họp giả ngắn để kiểm tra quyền, cảnh báo và tự mở tiếng")
                }
                if engine.phase == .idle {
                    Button("Diễn tập ngủ quên") { Task { await engine.runDemo(asleep: true) } }
                        .help("Giả làm lớp học gọi tên bạn. Đừng chạm máy để nghe báo thức và xem câu trả lời; không gửi tin thật.")
                }
                if let folder = engine.folder {
                    Button("Mở thư mục") { NSWorkspace.shared.open(folder) }
                }
                Button { showAIFeatures.toggle() } label: {
                    Label(aiFeaturesLabel, systemImage: "sparkles")
                }
                .popover(isPresented: $showAIFeatures, arrowEdge: .bottom) { aiFeaturesPopover }
                .help("Bật/tắt nhanh từng tính năng AI")
                MeetingButton(engine: engine).buttonStyle(.borderedProminent)
            }
            .padding(12)

            if let problem = engine.problem {
                HStack(alignment: .top) {
                    Label(problem, systemImage: "exclamationmark.triangle").textSelection(.enabled)
                    Spacer()
                    Button("Đóng") { engine.problem = nil }
                }
                .padding(10).background(.orange.opacity(0.15))
            }
            autoReply
            Divider()
            HSplitView {
                VStack(spacing: 0) {
                    HStack {
                        Text("Bản ghi lời nói").font(.headline)
                        Spacer()
                        ExportMenu(engine: engine)
                    }.padding(10)
                    Divider()
                    transcript
                }.frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                side.frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 720, minHeight: 420)
    }

    private var aiFeaturesLabel: String {
        let count = engine.config.enabledAIFeatureCount
        switch count {
        case 5: return "AI"
        case 0: return "AI (tắt)"
        default: return "AI (\(count)/5)"
        }
    }

    private var aiFeaturesPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tính năng AI").font(.headline)
            Toggle("Trả lời khi có người gọi", isOn: $engine.config.aiCall)
            Toggle("Canh các điều cần báo", isOn: $engine.config.aiWatch)
            Toggle("Hỏi AI", isOn: $engine.config.aiChat)
            Toggle("Ghi chú trong lúc họp", isOn: $engine.config.aiNotes)
            Toggle("Tóm tắt sau buổi họp", isOn: $engine.config.aiSummary)
        }
        .toggleStyle(.switch)
        .padding(14)
        .frame(width: 260, alignment: .leading)
    }

    private var autoReply: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Tự trả lời khi tôi không phản hồi", isOn: $engine.config.autoReply)
                    .onChange(of: engine.config.autoReply) { _, on in if on, !ZoomChat.isAllowed { ZoomChat.askForPermission() } }
                TextField("Gửi riêng cho: tên đúng như trong Zoom", text: $engine.config.autoReplyTo).textFieldStyle(.roundedBorder)
                Button("Gửi thử") {
                    testing = true
                    testResult = "Đang gửi thử"
                    Task {
                        do {
                            try await ZoomChat.send(engine.config.testMessage, to: engine.config.autoReplyTo)
                            testResult = "Đã gửi thử cho \(engine.config.autoReplyTo)."
                        } catch { testResult = "Chưa gửi được: \(error.localizedDescription)" }
                        testing = false
                    }
                }
                .disabled(testing || engine.config.autoReplyTo.isEmpty)
                .help("Gửi một tin thật trong cuộc họp Zoom đang mở")
            }
            if !testResult.isEmpty { Text(testResult).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
        }
        .padding(.horizontal, 12).padding(.bottom, 10)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if engine.lines.isEmpty {
                        Text("Bản ghi lời nói sẽ hiện ở đây khi cuộc họp bắt đầu.").foregroundStyle(.secondary)
                    }
                    ForEach(engine.lines) { line in
                        HStack(alignment: .firstTextBaseline) {
                            Text(line.time, format: .dateTime.hour().minute()).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(line.text).textSelection(.enabled)
                        }
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: engine.lines.last?.id) { _, id in if let id { proxy.scrollTo(id, anchor: .bottom) } }
        }
    }

    private var side: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden().padding(10)
            switch tab {
            case .notes: notes
            case .chat: chat
            case .trials: ReplyTrialsView(engine: engine)
            case .schedule: ScheduleView(engine: engine, scheduler: scheduler)
            }
        }
    }

    private var notes: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if engine.summary.isEmpty && engine.notes.isEmpty {
                    Text(notesEmptyMessage).foregroundStyle(.secondary)
                    if !engine.config.aiNotes || !engine.config.aiSummary {
                        HStack {
                            if !engine.config.aiNotes {
                                Button("Bật ghi chú") { engine.config.aiNotes = true }
                            }
                            if !engine.config.aiSummary {
                                Button("Bật tóm tắt") { engine.config.aiSummary = true }
                            }
                        }
                    }
                }
                MarkdownText(source: engine.summary.isEmpty ? engine.notes : engine.summary)
                if engine.phase == .idle, engine.summary.isEmpty, !engine.lines.isEmpty, engine.config.aiSummary {
                    Button("Tóm tắt lại") { Task { await engine.summarize() } }
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var notesEmptyMessage: String {
        switch (engine.config.aiNotes, engine.config.aiSummary) {
        case (true, true): "Ghi chú tự cập nhật vài phút một lần trong lúc họp. Bản tóm tắt thay thế ghi chú khi họp xong."
        case (true, false): "Ghi chú tự cập nhật vài phút một lần trong lúc họp. Tính năng tóm tắt sau buổi họp đang tắt."
        case (false, true): "Tính năng ghi chú trong lúc họp đang tắt. Bản tóm tắt sẽ được tạo khi họp xong."
        case (false, false): "Cả ghi chú trong lúc họp và tóm tắt sau buổi họp đều đang tắt."
        }
    }

    private var chat: some View {
        VStack(spacing: 0) {
            if !engine.config.aiChat {
                HStack {
                    Label("Tính năng Hỏi AI đang tắt.", systemImage: "sparkles")
                    Spacer()
                    Button("Bật lại") { engine.config.aiChat = true }
                }
                .font(.callout)
                .padding(10)
                .background(.secondary.opacity(0.12))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if engine.chat.isEmpty {
                        Text("Ví dụ: “Nãy giờ họp nói gì?”, “Hạn chót là khi nào?”").foregroundStyle(.secondary)
                    }
                    ForEach(engine.chat) { message in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(message.fromUser ? "Bạn" : "AI").font(.caption).foregroundStyle(.secondary)
                            if message.text.isEmpty { ProgressView().controlSize(.small) } else { MarkdownText(source: message.text) }
                        }
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
            TextField("Hỏi về cuộc họp", text: $question)
                .textFieldStyle(.roundedBorder).padding(10)
                .disabled(!engine.config.aiChat)
                .onSubmit { if engine.config.aiChat, !engine.chatBusy { engine.send(question); question = "" } }
        }
    }
}

/// Headings, bullets and inline styles are all that the notes use.
struct MarkdownText: View {
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(source.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in row(line) }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder private func row(_ line: String) -> some View {
        let text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") {
            let level = text.prefix { $0 == "#" }.count
            Text(inline(String(text.dropFirst(level)).trimmingCharacters(in: .whitespaces)))
                .font(level == 1 ? .title2.bold() : level == 2 ? .headline : .subheadline.bold()).padding(.top, 6)
        } else if text.hasPrefix("- ") || text.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) { Text("•"); Text(inline(String(text.dropFirst(2)))) }
                .padding(.leading, CGFloat(line.prefix { $0 == " " }.count) * 6)
        } else if !text.isEmpty {
            Text(inline(text))
        }
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
