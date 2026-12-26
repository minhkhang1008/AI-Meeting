import AppKit
import MeetingCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case names = "Gọi tên", topics = "Điều cần báo", reply = "Báo thức & trả lời", meeting = "Cuộc họp", codex = "AI", prompts = "Prompt", advanced = "Nâng cao"
        var id: Self { self }
        var icon: String {
            switch self {
            case .names: "person.wave.2"
            case .topics: "bell"
            case .reply: "paperplane"
            case .meeting: "video"
            case .codex: "sparkles"
            case .prompts: "text.quote"
            case .advanced: "slider.horizontal.3"
            }
        }
    }

    @ObservedObject var engine: MeetingEngine
    @State var page = Page.names
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var prompt = PromptKind.call
    @State private var confirmsReset = false
    @State private var preview = Alarm()
    @State private var apiResult = ""
    @State private var testingAPI = false

    var body: some View {
        TabView(selection: $page) {
            ForEach(Page.allCases) { page in
                Form { content(page) }.formStyle(.grouped).tabItem { Label(page.rawValue, systemImage: page.icon) }.tag(page)
            }
        }
        .frame(width: 660, height: 680)
    }

    @ViewBuilder private func content(_ page: Page) -> some View {
        switch page {
        case .names: names
        case .topics: topics
        case .reply: reply
        case .meeting: meeting
        case .codex: codex
        case .prompts: prompts
        case .advanced: advanced
        }
    }

    @ViewBuilder private var names: some View {
        Section("Cách người khác gọi bạn") {
            ListEditor(title: "Tên", items: $engine.config.names)
            ListEditor(title: "Cách gọi khác: đội, nhóm, dự án, danh xưng", items: $engine.config.teams,
                       hint: "Ví dụ: Khang design, Khang nhóm A, nhóm 12, dự án B. Chữ hoa, dấu và cách đọc số không quan trọng.")
            ListEditor(title: "Từ nghe nhầm của tên", items: $engine.config.soundAlikes)
            TextField("Phân biệt với người trùng tên", text: $engine.config.sameNameHint,
                      prompt: Text("Ví dụ: tôi làm giao diện, Khang kia ở đội thiết kế"), axis: .vertical)
        }
        Section("Bối cảnh") {
            TextField("Loại cuộc họp", text: $engine.config.setting, axis: .vertical).lineLimit(2...6)
        }
        Section("Khi nghe thấy tên") {
            Toggle("Báo ngay, không chờ AI xét", isOn: $engine.config.alertBeforeCheck)
            Toggle("Tự mở tiếng Zoom khi có người gọi", isOn: $engine.config.unmuteWhenCalled)
            Toggle("Mở tiếng cả khi chỉ mới nghe nhắc tên", isOn: $engine.config.unmuteOnMention).disabled(!engine.config.unmuteWhenCalled)
            NumberRow("Câu nói tiếp được tính vào cùng lần gọi trong", $engine.config.callFollowUpSeconds, 5...120, "giây")
            NumberRow("Tự đóng cảnh báo nhầm sau", $engine.config.wrongCallCloseSeconds, 3...300, "giây")
            if !engine.config.aiCall {
                Note("AI phân tích câu gọi đang tắt (Cài đặt > AI). Ứng dụng vẫn báo khi nghe rõ tên nhưng không kiểm tra từ nghe nhầm và không gợi ý trả lời.")
            }
        }
        Section("Chuông") {
            Toggle("Phát chuông", isOn: $engine.config.playSound)
            SoundPicker(title: "Âm thanh", name: $engine.config.callSound)
            CountRow("Số lần reo", $engine.config.callSoundRepeats, 1...20, "lần")
        }
    }

    @ViewBuilder private var topics: some View {
        Section("Điều cần báo tôi, dù không ai gọi tên") {
            ListEditor(title: "Chủ đề", items: $engine.config.watchFor, splitsAtCommas: false,
                       hint: "Các cụm cách nhau bằng dấu phẩy được báo ngay khi nghe thấy. AI tìm thêm những câu cùng ý. Để trống nếu không cần.")
            NumberRow("AI kiểm tra cách nhau ít nhất", $engine.config.watchGapSeconds, 2...600, "giây").disabled(!engine.config.aiWatch)
            CountRow("Số câu trước đó gửi kèm để hiểu ngữ cảnh", $engine.config.watchContextLines, 0...50, "câu").disabled(!engine.config.aiWatch)
            if !engine.config.aiWatch {
                Note("AI canh các điều cần báo đang tắt (Cài đặt > AI). Ứng dụng vẫn báo ngay khi nghe đúng cụm từ khóa.")
            }
        }
        Section("Cảnh báo") {
            NumberRow("Không báo lại cùng cụm từ trong", $engine.config.noticeRepeatSeconds, 0...600, "giây")
            CountRow("Số cảnh báo hiện cùng lúc", $engine.config.maxNotices, 1...10, "mục")
            Toggle("Phát chuông", isOn: $engine.config.playNoticeSound)
            SoundPicker(title: "Âm thanh", name: $engine.config.noticeSound)
        }
    }

    @ViewBuilder private var reply: some View {
        Section("Báo thức khi có người gọi mà tôi không phản hồi") {
            Toggle("Bật báo thức", isOn: $engine.config.alarm)
            NumberRow("Reo sau khi bị gọi", $engine.config.alarmAfterSeconds, 1...600, "giây")
            HStack {
                Picker("Âm thanh", selection: $engine.config.alarmSound) { ForEach(Alarm.sounds, id: \.self) { Text($0) } }
                Button("Nghe thử 3 giây") {
                    guard !preview.isRinging else { return preview.stop() }
                    do { try preview.start(engine.config) } catch { engine.problem = error.localizedDescription }
                    Task { try? await Task.sleep(nanoseconds: 3_000_000_000); preview.stop() }
                }
            }
            NumberRow("Âm lượng loa máy khi reo", $engine.config.alarmVolume, 1...100, "%")
            Toggle("Reo cả ở loa máy khi đang đeo tai nghe", isOn: $engine.config.alarmThroughSpeakers)
            Toggle("Chỉ tắt khi bấm nút, chạm chuột hay phím không đủ", isOn: $engine.config.alarmNeedsButton)
            NumberRow("Tự tắt sau", $engine.config.alarmMaxMinutes, 1...120, "phút")
            Note("Âm lượng tự trở về như cũ khi chuông tắt. Âm lượng tai nghe không bao giờ bị tăng.")
        }
        Section("Tự trả lời khi tôi không phản hồi") {
            Toggle("Bật", isOn: $engine.config.autoReply)
                .onChange(of: engine.config.autoReply) { _, on in if on, !ZoomChat.isAllowed { ZoomChat.askForPermission() } }
            TextField("Gửi riêng cho", text: $engine.config.autoReplyTo, prompt: Text("Tên đúng như trong Zoom"))
            NumberRow("Gửi sau khi báo thức bắt đầu", $engine.config.replyAfterAlarmSeconds, 0...900, "giây")
            Toggle("Chỉ gửi khi tôi không chạm phím hay chuột", isOn: $engine.config.autoReplyNeedsIdle)
            TextField("Nội dung của nút Gửi thử", text: $engine.config.testMessage)
            TextField("Câu an toàn", text: $engine.config.safeReply)
            CountRow("Câu trả lời dài nhất", $engine.config.maxReplyWords, 3...60, "từ")
            ListEditor(title: "Không được tự gửi nếu có cụm từ", items: $engine.config.riskyPhrases, hint: "Khi gặp, hoặc khi AI lỗi, ứng dụng gửi câu an toàn thay thế.")
            if !engine.config.replyExamples.isEmpty {
                HStack {
                    Text("\(engine.config.replyExamples.count) câu mẫu đã duyệt")
                    Spacer()
                    Button("Xóa hết câu mẫu") { engine.config.replyExamples = [] }
                }
            }
            Note("Cách viết câu trả lời nằm ở mục “short” trong tab Prompt, phần “\(PromptKind.call.title)”.")
            if engine.config.autoReply && !engine.config.aiCall {
                Note("AI trả lời đang tắt (Cài đặt > AI), nên ứng dụng sẽ luôn gửi câu an toàn khi bạn không phản hồi.")
            }
        }
    }

    @ViewBuilder private var meeting: some View {
        Section("Theo dõi") {
            Toggle("Tự theo dõi khi Zoom có tiếng", isOn: $engine.config.autoStart)
            NumberRow("Bắt đầu sau khi Zoom có tiếng", $engine.config.autoStartAfterSeconds, 2...120, "giây")
            Toggle("Tắt tiếng Zoom khi bắt đầu", isOn: $engine.config.muteOnStart)
        }
        Section(engine.config.aiSummary ? "Tự kết thúc và tóm tắt" : "Tự kết thúc") {
            NumberRow("Khi Zoom im tiếng", $engine.config.endAfterSilenceSeconds, 10...3600, "giây")
            NumberRow("Khi Zoom đã đóng", $engine.config.endAfterQuitSeconds, 4...600, "giây")
            NumberRow("Khi chưa ai nói câu nào", $engine.config.firstWordsWaitMinutes, 1...240, "phút")
        }
        Section("Tự vào họp") {
            CountRow("Vào sớm", $engine.config.joinEarlyMinutes, 0...60, "phút")
            NumberRow("Vẫn vào nếu trễ không quá", $engine.config.lateJoinMinutes, 1...180, "phút")
            Toggle("Mở link qua trình duyệt", isOn: $engine.config.openInBrowser)
            NumberRow("Mở thẳng Zoom nếu trình duyệt chưa mở được sau", $engine.config.browserWaitSeconds, 3...120, "giây").disabled(!engine.config.openInBrowser)
            NumberRow("Nhắc nếu vào rồi mà chưa có tiếng sau", $engine.config.soundCheckMinutes, 1...60, "phút")
            NumberRow("Giữ máy không tự ngủ trước giờ họp", $engine.config.awakeHours, 0...24, "giờ")
            Toggle("Mở AI Meeting khi đăng nhập máy", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
                        engine.problem = "Không đổi được chế độ mở khi đăng nhập: \(error.localizedDescription)"
                    }
                    opensAtLogin = SMAppService.mainApp.status == .enabled
                }
        }
        Section("Lưu trữ") {
            TextField("Thư mục", text: $engine.config.outputFolder)
        }
    }

    @ViewBuilder private var codex: some View {
        Section("Nguồn AI") {
            Picker("Dùng", selection: $engine.config.useAPI) {
                Text("Codex (tài khoản ChatGPT)").tag(false)
                Text("API tương thích OpenAI").tag(true)
            }
            if engine.config.useAPI {
                TextField("Base URL", text: $engine.config.apiBaseURL, prompt: Text("http://127.0.0.1:8080/v1"))
                SecureField("API key", text: $engine.config.apiKey, prompt: Text("Để trống nếu server không cần"))
                TextField("Model", text: $engine.config.apiModel, prompt: Text("Đúng tên model mà server dùng"))
                TextField("Tham số thêm (JSON)", text: $engine.config.apiExtra, prompt: Text("Không bắt buộc"), axis: .vertical)
                HStack {
                    Button("Kiểm tra kết nối") {
                        testingAPI = true
                        apiResult = "Đang kiểm tra"
                        Task {
                            do { apiResult = String(format: "Dùng được, trả lời sau %.1f giây.", try await engine.testAPI()) }
                            catch { apiResult = error.localizedDescription }
                            testingAPI = false
                        }
                    }
                    .disabled(testingAPI)
                    Text(apiResult).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Note("Mọi việc bên dưới dùng model này. Phần chữ của cuộc họp được gửi tới địa chỉ trên. API key được lưu trong config.json, chỉ tài khoản của bạn trên máy đọc được.")
            }
        }
        Section("Tính năng AI") {
            AIToggle("Trả lời khi có người gọi", isOn: $engine.config.aiCall,
                     hint: "Phân tích câu gọi tên, kiểm tra từ nghe nhầm và gợi ý câu trả lời.")
            AIToggle("Canh các điều cần báo", isOn: $engine.config.aiWatch,
                     hint: "Tìm câu cùng ý với các chủ đề cần báo (từ khóa chính xác vẫn tự báo).")
            AIToggle("Hỏi AI", isOn: $engine.config.aiChat,
                     hint: "Cho phép đặt câu hỏi cho AI về nội dung cuộc họp.")
            AIToggle("Ghi chú trong lúc họp", isOn: $engine.config.aiNotes,
                     hint: "Tự động cập nhật ghi chú định kỳ trong khi họp.")
            AIToggle("Tóm tắt sau buổi họp", isOn: $engine.config.aiSummary,
                     hint: "Tự động viết bản tóm tắt khi cuộc họp kết thúc.")
            if engine.config.enabledAIFeatureCount == 0 {
                Note("Mọi tính năng AI đều đang tắt. Ứng dụng vẫn chuyển giọng nói thành chữ trên máy, báo gọi tên trực tiếp và khớp từ khóa.")
            }
        }
        if engine.config.aiCall {
            AITask(usesAPI: engine.config.useAPI, title: "Trả lời khi có người gọi", model: $engine.config.urgentModel, effort: $engine.config.urgentEffort, timeout: $engine.config.urgentTimeout) {
                CountRow("Độ dài bản ghi gần nhất gửi kèm", $engine.config.callContextCharacters, 500...100_000, "ký tự")
            }
        }
        if engine.config.aiWatch {
            AITask(usesAPI: engine.config.useAPI, title: "Canh các điều cần báo", model: $engine.config.watchModel, effort: $engine.config.watchEffort, timeout: $engine.config.watchTimeout,
                   fallback: engine.config.urgentModel) {}
        }
        if engine.config.aiChat {
            AITask(usesAPI: engine.config.useAPI, title: "Hỏi AI", model: $engine.config.chatModel, effort: $engine.config.chatEffort, timeout: $engine.config.chatTimeout,
                   fallback: engine.config.urgentModel) {}
        }
        if engine.config.aiNotes {
            AITask(usesAPI: engine.config.useAPI, title: "Ghi chú trong lúc họp", model: $engine.config.notesModel, effort: $engine.config.notesEffort, timeout: $engine.config.notesTimeout) {
                NumberRow("Cập nhật mỗi (từ buổi họp sau)", $engine.config.notesIntervalSeconds, 10...3600, "giây")
            }
        }
        if engine.config.aiSummary {
            AITask(usesAPI: engine.config.useAPI, title: "Tóm tắt sau buổi họp", model: $engine.config.summaryModel, effort: $engine.config.summaryEffort, timeout: $engine.config.summaryTimeout) {}
        }
    }

    @ViewBuilder private var prompts: some View {
        Section {
            Picker("Chỉ dẫn", selection: $prompt) { ForEach(PromptKind.allCases) { Text($0.title).tag($0) } }
            if !engine.config.isAIEnabled(prompt) {
                Note(prompt == .common ? "Mọi tính năng AI đều đang tắt trong tab AI." : "Tính năng này hiện đang tắt trong tab AI.")
            }
            TextEditor(text: Binding(get: { engine.config.prompts[prompt.rawValue] ?? prompt.standard }, set: { engine.config.setPrompt(prompt, $0) }))
                .font(.body).frame(height: 390).accessibilityLabel(prompt.title).id(prompt)
            HStack {
                Note(engine.config.prompts[prompt.rawValue] == nil ? "Đang dùng bản mặc định." : "Đã chỉnh.")
                Spacer()
                Button("Khôi phục mặc định") { engine.config.prompts[prompt.rawValue] = nil }.disabled(engine.config.prompts[prompt.rawValue] == nil)
            }
            if prompt == .call || prompt == .watch {
                Note("Giữ nguyên các tên tiếng Anh như \(prompt == .call ? "verdict, question, short" : "hits, topic, note"), vì ứng dụng đọc kết quả theo các tên đó.")
            }
            Note("Tên bạn, các cách gọi và danh sách chủ đề được tự thêm vào. Quy tắc không làm theo mệnh lệnh nói trong cuộc họp cũng luôn được thêm và không tắt được.")
        }
    }

    @ViewBuilder private var advanced: some View {
        Section("Nhận giọng nói (áp dụng từ buổi họp sau)") {
            NumberRow("Im bao lâu thì ngắt câu", $engine.config.pauseSeconds, 0.1...3, "giây", digits: 2)
            NumberRow("Câu dài nhất", $engine.config.maxPhraseSeconds, 3...25, "giây")
            NumberRow("Bỏ qua tiếng ngắn hơn", $engine.config.minSpeechSeconds, 0.03...2, "giây", digits: 2)
            NumberRow("Âm lượng nhỏ nhất được coi là tiếng nói", $engine.config.quietestSpeech, 0.0002...0.05, "", digits: 4)
        }
        Section("Dấu hiệu đang gọi bạn") {
            ListEditor(title: "Từ đứng ngay sau tên", items: $engine.config.wordsAfter)
            ListEditor(title: "Từ đứng ngay sau tên, chỉ tính trong câu hỏi", items: $engine.config.wordsAfterInQuestion)
            ListEditor(title: "Từ đứng trước tên", items: $engine.config.wordsBefore)
            ListEditor(title: "Từ sau tên cho thấy đang nói về người khác", items: $engine.config.wordsNotAfter)
        }
        Section("Ứng dụng được nghe") {
            ListEditor(title: "Mã ứng dụng (bundle ID) bắt đầu bằng", items: $engine.config.targetBundlePrefixes, hint: "Mặc định là us.zoom.")
        }
        Section {
            Button("Khôi phục mọi thiết lập mặc định", role: .destructive) { confirmsReset = true }
                .confirmationDialog("Khôi phục mọi thiết lập mặc định?", isPresented: $confirmsReset) {
                    Button("Khôi phục", role: .destructive) { engine.config = engine.config.withDefaultBehavior }
                } message: {
                    Text("Prompt, thời gian, model và chuông trở về ban đầu. Tên, chủ đề, người nhận, lịch họp và thư mục lưu được giữ nguyên.")
                }
        }
    }
}

private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary) }
}

/// A number to type or step through, kept within a range that the app can work with.
private struct NumberRow: View {
    let title: String, range: ClosedRange<Double>, unit: String, digits: Int
    @Binding var value: Double

    init(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ unit: String, digits: Int = 0) {
        (self.title, _value, self.range, self.unit, self.digits) = (title, value, range, unit, digits)
    }

    var body: some View {
        let limited = Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) })
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: limited, format: .number.precision(.fractionLength(0...max(digits, 1))))
                    .labelsHidden().multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder).frame(width: 80)
                Stepper(title, value: limited, in: range, step: digits == 0 ? 1 : pow(10, -Double(digits))).labelsHidden()
                Text(unit).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
            }
        }
    }
}

private struct CountRow: View {
    let title: String, range: ClosedRange<Double>, unit: String
    @Binding var value: Int

    init(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Double>, _ unit: String) {
        (self.title, _value, self.range, self.unit) = (title, value, range, unit)
    }

    var body: some View { NumberRow(title, Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }), range, unit) }
}

private struct SoundPicker: View {
    let title: String
    @Binding var name: String
    private static let names = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]

    var body: some View {
        HStack {
            Picker(title, selection: $name) { ForEach(Self.names, id: \.self) { Text($0) } }
            Button { NSSound(named: name)?.play() } label: { Image(systemName: "play.fill") }.help("Nghe thử").accessibilityLabel("Nghe thử")
        }
    }
}

private struct AIToggle: View {
    let title: String
    @Binding var isOn: Bool
    let hint: String

    init(_ title: String, isOn: Binding<Bool>, hint: String) {
        (self.title, _isOn, self.hint) = (title, isOn, hint)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle(title, isOn: $isOn)
            Note(hint)
        }
    }
}

private struct AITask<Extra: View>: View {
    let usesAPI: Bool
    let title: String
    @Binding var model: String
    @Binding var effort: String
    @Binding var timeout: Double
    var fallback = ""
    @ViewBuilder let extra: Extra

    var body: some View {
        Section(title) {
            if !usesAPI {
                TextField("Model", text: $model, prompt: Text(fallback.isEmpty ? "" : "Giống phần trả lời: \(fallback)"))
                Picker("Mức suy nghĩ", selection: $effort) {
                    Text("Thấp, nhanh nhất").tag("low")
                    Text("Vừa").tag("medium")
                    Text("Cao, chậm nhất").tag("high")
                }
            }
            NumberRow("Chờ tối đa", $timeout, 5...1800, "giây")
            extra
        }
    }
}

/// Edits a list with one entry per line. Keeps its own text so an unfinished line is not eaten while typing.
private struct ListEditor: View {
    let title: String
    @Binding var items: [String]
    var splitsAtCommas = true
    var hint = ""
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            TextEditor(text: $text)
                .font(.body).frame(minHeight: 60, maxHeight: 120).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(title)
            Note(("Mỗi dòng một mục. " + hint).trimmingCharacters(in: .whitespaces))
        }
        .onAppear { text = items.joined(separator: "\n") }
        .onChange(of: text) { _, new in if parse(new) != items { items = parse(new) } }
        .onChange(of: items) { _, new in if parse(text) != new { text = new.joined(separator: "\n") } }
    }

    private func parse(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: splitsAtCommas ? ",\n" : "\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
