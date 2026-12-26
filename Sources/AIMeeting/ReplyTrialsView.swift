import MeetingCore
import SwiftUI

/// Lets the user judge what AI would send in their name, without sending anything.
struct ReplyTrialsView: View {
    private enum Outcome { case running, done(ReplyTrial), failed(String) }
    @ObservedObject var engine: MeetingEngine
    @State private var outcomes: [String: Outcome] = [:]
    @State private var ratings = ReplyRating.load()
    @State private var wanted: [String: String] = [:]
    @AppStorage("ownScenario") private var own = ""
    @State private var runningAll = false

    private static let ownTitle = "Tình huống của bạn"
    private var scenarios: [ReplyScenario] { ReplyScenario.all(name: engine.config.names.first ?? "Khang") }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Text("Các tình huống trong lớp học online. AI trả lời như thật nhưng không gửi đi. Hãy chấm từng câu; câu bạn sửa có thể dùng làm mẫu cho những lần sau.")
                    .font(.callout).foregroundStyle(.secondary)
                if !engine.config.aiCall {
                    HStack {
                        Label("Tính năng AI trả lời khi có người gọi đang tắt.", systemImage: "sparkles")
                        Spacer()
                        Button("Bật lại") { engine.config.aiCall = true }
                    }
                    .font(.callout)
                    .padding(10)
                    .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                HStack {
                    Button(runningAll ? "Đang chạy" : "Chạy tất cả") { Task { await runAll() } }.buttonStyle(.borderedProminent).disabled(runningAll || !engine.config.aiCall)
                    Spacer()
                    Text(score).font(.callout).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.ownTitle).font(.headline)
                    TextField("Mỗi dòng một câu nghe được, có tên bạn ở câu cuối", text: $own, axis: .vertical).lineLimit(3...8).textFieldStyle(.roundedBorder)
                    let mine = ReplyScenario(title: Self.ownTitle, transcript: own)
                    HStack { Spacer(); runButton(mine).disabled(own.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                    result(mine)
                }
                ForEach(scenarios) { scenario in
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(scenario.title).font(.headline); Spacer(); runButton(scenario) }
                        Text(scenario.transcript).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        Text("Nên: \(scenario.guide)").font(.caption).foregroundStyle(.secondary)
                        result(scenario)
                    }
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var score: String {
        let good = ratings.filter(\.good).count
        return ratings.isEmpty ? "Chưa chấm câu nào" : "Đạt \(good)/\(ratings.count) câu đã chấm"
    }

    private func runButton(_ scenario: ReplyScenario) -> some View {
        Button("Thử") { Task { await run(scenario) } }.disabled(isRunning(scenario) || !engine.config.aiCall)
    }

    private func isRunning(_ s: ReplyScenario) -> Bool { if case .running = outcomes[s.id] { true } else { false } }

    @ViewBuilder private func result(_ scenario: ReplyScenario) -> some View {
        switch outcomes[scenario.id] {
        case nil: sample(scenario)
        case .running: ProgressView().controlSize(.small)
        case .failed(let reason): Text(reason).foregroundStyle(.red)
        case .done(let trial):
            Text("Tự gửi khi bạn không phản hồi").font(.caption).foregroundStyle(.secondary)
            Text(trial.message.map { "“\($0)”" } ?? "Không gửi gì").font(.title3.weight(.medium)).textSelection(.enabled)
            if trial.answer.verdict == .called, !trial.answer.chat.isEmpty {
                Text("Gửi khi bạn bấm nút trên cảnh báo").font(.caption).foregroundStyle(.secondary)
                Text("“\(trial.answer.chat)”").textSelection(.enabled)
            }
            Text("\(Self.name(trial.answer.verdict)), mất \(trial.seconds.formatted(.number.precision(.fractionLength(1)))) giây").font(.caption).foregroundStyle(.secondary)
            if trial.level == nil { warning("Trong cuộc họp thật, ứng dụng sẽ không nhận ra câu này đang nhắc tới bạn.") }
            if !scenario.expected.isEmpty, !scenario.expected.contains(trial.answer.verdict) { warning("AI hiểu khác dự kiến.") }
            if let why = trial.replaced { warning("Đã thay bằng câu an toàn vì \(why)") }
            sample(scenario)
            rating(scenario, trial)
        }
    }

    /// The saved sample for this scenario and what it is good for.
    @ViewBuilder private func sample(_ scenario: ReplyScenario) -> some View {
        if let saved = engine.config.replyExamples.first(where: { $0.situation == Self.situation(scenario) }) {
            HStack(alignment: .firstTextBaseline) {
                if let phrase = engine.config.blockedPhrase(in: saved.reply) {
                    Label("Mẫu “\(saved.reply)” dùng cho nút gửi trên cảnh báo. Nó không được tự gửi vì có “\(phrase)”, điều có thể sai khi bạn không phản hồi.", systemImage: "hand.tap")
                } else {
                    Label("AI đang theo mẫu “\(saved.reply)”", systemImage: "checkmark.circle")
                }
                Spacer()
                Button("Bỏ mẫu") { engine.config.replyExamples.removeAll { $0 == saved } }
            }
            .font(.callout).foregroundStyle(.secondary)
        }
    }

    private static func situation(_ scenario: ReplyScenario) -> String {
        scenario.transcript.components(separatedBy: .newlines).suffix(2).joined(separator: " / ")
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
    }

    @ViewBuilder private func rating(_ scenario: ReplyScenario, _ trial: ReplyTrial) -> some View {
        let reply = trial.message ?? "", given = ratings.first { $0.title == scenario.title && $0.reply == reply }
        HStack {
            Button { rate(scenario, reply, good: true) } label: { Label("Đạt", systemImage: given?.good == true ? "hand.thumbsup.fill" : "hand.thumbsup") }
            Button { rate(scenario, reply, good: false) } label: { Label("Chưa đạt", systemImage: given?.good == false ? "hand.thumbsdown.fill" : "hand.thumbsdown") }
        }
        if given?.good == false {
            let text = wanted[scenario.id] ?? given?.wanted ?? ""
            TextField("Câu bạn muốn", text: Binding(get: { text }, set: { wanted[scenario.id] = $0 }), axis: .vertical).textFieldStyle(.roundedBorder)
            HStack {
                Button("Dùng làm mẫu") { teach(scenario, reply, text) }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Không nên gửi gì") { teach(scenario, reply, Config.silence) }
            }
        }
    }

    private static func name(_ verdict: CallAnswer.Verdict) -> String {
        switch verdict {
        case .called: "Đang gọi bạn"
        case .mentioned: "Chỉ nhắc tới bạn"
        case .other_person: "Người khác trùng tên"
        case .not_a_name: "Không phải tên"
        }
    }

    private func run(_ scenario: ReplyScenario) async {
        outcomes[scenario.id] = .running
        do { outcomes[scenario.id] = .done(try await engine.tryReply(scenario.transcript)) } catch { outcomes[scenario.id] = .failed(error.localizedDescription) }
    }

    /// Four at a time, to finish quickly without flooding AI.
    private func runAll() async {
        runningAll = true
        let all = scenarios
        await withTaskGroup(of: Void.self) { group in
            for lane in 0..<4 {
                group.addTask { for i in stride(from: lane, to: all.count, by: 4) { await run(all[i]) } }
            }
        }
        runningAll = false
    }

    private func rate(_ scenario: ReplyScenario, _ reply: String, good: Bool, wanted: String = "") {
        ratings.removeAll { $0.title == scenario.title }
        ratings.append(ReplyRating(title: scenario.title, transcript: scenario.transcript, reply: reply, good: good, wanted: wanted))
        do { try ReplyRating.save(ratings) } catch { engine.problem = "Không lưu được điểm chấm: \(error.localizedDescription)" }
    }

    private func teach(_ scenario: ReplyScenario, _ reply: String, _ wanted: String) {
        let text = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
        rate(scenario, reply, good: false, wanted: text)
        let situation = Self.situation(scenario)
        engine.config.replyExamples.removeAll { $0.situation == situation }
        engine.config.replyExamples.append(ReplyExample(situation: situation, reply: text))
        Task { await run(scenario) } // Shows at once whether the sample works.
    }
}
