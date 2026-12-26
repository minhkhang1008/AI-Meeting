import AppKit
import Combine
import Foundation

public struct ActiveCall: Identifiable, Equatable {
    public enum State: Equatable { case thinking, ready, mentioned, notForUser, failed(String) }
    public let id = UUID()
    public let time: Date
    public var quote: String
    public var state: State = .thinking
    public var answer: CallAnswer?
}

/// Something the user asked to be told about, heard without their name.
public struct Notice: Identifiable, Equatable {
    public let id = UUID()
    public let time: Date
    public let topic: String
    public var quote: String
    /// What AI says it is about. Empty while only the wording has matched.
    public var note = ""
}

public struct ChatMessage: Identifiable, Equatable {
    public let id = UUID()
    public let fromUser: Bool
    public var text: String
}

/// Runs one meeting at a time: sound -> phrases -> text -> name check -> AI, plus notes and the final summary.
@MainActor
public final class MeetingEngine: ObservableObject {
    public enum Phase { case idle, starting, running, finishing }

    @Published public private(set) var phase = Phase.idle
    @Published public private(set) var lines: [TranscriptLine] = []
    @Published public private(set) var notes = ""
    @Published public private(set) var summary = ""
    @Published public private(set) var call: ActiveCall?
    @Published public private(set) var notices: [Notice] = []
    @Published public private(set) var chat: [ChatMessage] = []
    @Published public private(set) var chatBusy = false
    @Published public private(set) var muted = true
    @Published public private(set) var zoomIsPlaying = false
    @Published public private(set) var hearsAudio = false
    @Published public private(set) var folder: URL?
    @Published public var problem: String?
    @Published public var config: Config {
        didSet {
            guard config != oldValue else { return }
            matcher = NameMatcher(config: config)
            topics = Self.topics(config)
            if activity != nil, (config.autoReply || config.alarm) != (oldValue.autoReply || oldValue.alarm) { stayActive() }
            if !config.aiNotes, oldValue.aiNotes {
                notesGen += 1
                notesTask?.cancel()
                notesTask = nil
            } else if config.aiNotes, !oldValue.aiNotes, phase == .running {
                updateNotes()
            }
            if !config.aiWatch, oldValue.aiWatch {
                watchGen += 1
                watchTask?.cancel()
                watchTask = nil
                watchedLines = lines.count
            } else if config.aiWatch, !oldValue.aiWatch {
                watchedLines = lines.count
            }
            if !config.aiCall, oldValue.aiCall {
                callGen += 1
                callTask?.cancel()
                callTask = nil
                callNeedsUpdate = false
                if call?.state == .thinking {
                    if let answer = call?.answer {
                        settle(answer)
                    } else {
                        call?.state = callLevel == .called ? .ready : .mentioned
                    }
                }
            }
            if !config.aiChat, oldValue.aiChat {
                chatGen += 1
                chatTask?.cancel()
                chatTask = nil
                chatBusy = false
                if chat.last?.fromUser == false, chat.last?.text.isEmpty == true {
                    chat.removeLast()
                }
            }
            if savesConfig { do { try config.save() } catch { problem = "Không lưu được cài đặt: \(error.localizedDescription)" } }
        }
    }

    /// Fires once when the user should be alerted, not on later updates of the same call.
    public var onCalled: ((ActiveCall) -> Void)?

    public enum AutoReply: Equatable { case waiting(until: Date), sending, sent(String), silent, stopped, failed(String) }
    @Published public private(set) var autoReply: AutoReply?
    /// Replaced in tests.
    public var sendPrivately: (_ message: String, _ person: String) async throws -> Void = { try await ZoomChat.send($0, to: $1) }
    public var secondsSinceInput: () -> Double = {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
    @Published public private(set) var alarmRinging = false
    /// Starts and stops the alarm sound.
    public var onAlarm: ((Bool) -> Void)?
    private var vigil: Task<Void, Never>?
    /// A practice run: everything happens except sending the message.
    @Published public private(set) var rehearsing = false

    /// Fires for each new notice.
    public var onNotice: ((Notice) -> Void)?

    private let makeSource: (Config) -> AudioSource
    private let savesConfig: Bool
    private let codex = CodexClient()
    private let recognizer = SpeechRecognizer()
    private let audioQueue = DispatchQueue(label: "segmenter")
    private var matcher: NameMatcher
    private var topics: [(title: String, phrases: [[String]])] = []
    private var watchTask: Task<Void, Never>?
    private var watchGen = 0
    private var watchedLines = 0
    private var reported: [Notice] = []
    private var source: AudioSource?
    private var segmenter: Segmenter?
    private var transcriber: Transcriber?
    private var watchTimer: Timer?
    private var meetingTimers: [Timer] = []
    private var notesTask: Task<Void, Never>?
    private var notesGen = 0
    private var notedLines = 0
    private var calls: [ActiveCall] = []
    private var callTask: Task<Void, Never>?
    private var callGen = 0
    private var callNeedsUpdate = false
    private var chatTask: Task<Void, Never>?
    private var chatGen = 0
    private var callLevel = MatchLevel.mentioned
    private var unmutedByCall = false
    private var extraFacts: [String] = []
    private var playingTicks = 0
    private var silentTicks = 0
    private var waitForSilenceBeforeAutoStart = false
    private var startedAt = Date()
    private var title = ""
    private var isDemo = false
    private var activity: NSObjectProtocol?

    public init(config: Config, savesConfig: Bool = true, makeSource: ((Config) -> AudioSource)? = nil) {
        self.config = config
        self.savesConfig = savesConfig
        self.makeSource = makeSource ?? { config in
            ProcessTap(muted: config.muteOnStart) { process in
                config.targetBundlePrefixes.contains { process.bundleID.hasPrefix($0) }
            }
        }
        matcher = NameMatcher(config: config)
        topics = Self.topics(config)
    }

    // MARK: Following Zoom

    public func watchZoom() {
        watchTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkZoom() }
        }
    }

    private func checkZoom() {
        let zoom = AudioProcess.all().filter { p in config.targetBundlePrefixes.contains { p.bundleID.hasPrefix($0) } }
        zoomIsPlaying = zoom.contains(where: \.isPlaying)
        playingTicks = zoomIsPlaying ? playingTicks + 1 : 0
        silentTicks = zoomIsPlaying ? 0 : silentTicks + 1
        if silentTicks >= 5 { waitForSilenceBeforeAutoStart = false }

        switch phase {
        case .idle where config.autoStart && playingTicks >= Self.ticks(config.autoStartAfterSeconds) && !waitForSilenceBeforeAutoStart:
            Task { await start() }
        case .running where !isDemo:
            do { try source?.refresh() } catch { problem = error.localizedDescription }
            // A new tap can stay silent although Zoom is playing. Setting the mute state again replaces it.
            if !hearsAudio, playingTicks > 0, playingTicks % 5 == 0 {
                do { try source?.setMuted(muted) } catch { problem = error.localizedDescription }
            }
            if !hearsAudio, playingTicks > 30, Date().timeIntervalSince(startedAt) > 60 {
                problem = Self.permissionHint
            }
            if silentTicks >= silenceLimit() { Task { await finish() } }
        default: break
        }
    }

    private static func ticks(_ seconds: Double) -> Int { max(1, Int((seconds / 2).rounded(.up))) }

    /// How many 2-second checks without Zoom sound mean that the meeting is over.
    private func silenceLimit() -> Int {
        let zoomIsOpen = NSWorkspace.shared.runningApplications.contains { app in
            config.targetBundlePrefixes.contains { app.bundleIdentifier?.hasPrefix($0) == true }
        }
        // Before anyone speaks, Zoom may still be opening or the host may be late.
        if lines.isEmpty {
            return zoomIsOpen || Date().timeIntervalSince(startedAt) < 180
                ? Self.ticks(config.firstWordsWaitMinutes * 60) : Self.ticks(config.endAfterQuitSeconds)
        }
        return Self.ticks(zoomIsOpen ? config.endAfterSilenceSeconds : config.endAfterQuitSeconds)
    }

    // MARK: Meeting lifecycle

    public func start(title: String = "") async { await start(source: makeSource(config), title: title) }

    /// Plays a short fake meeting through the real path: tap, mute, recognition, alert, unmute, summary.
    /// Also makes macOS ask for the audio permission before a real meeting depends on it.
    /// With `asleep`, the call is followed by a long silence so the alarm and the automatic answer can be checked.
    public func runDemo(asleep: Bool = false) async {
        guard phase == .idle else { return }
        rehearsing = asleep
        defer { rehearsing = false }
        let sound = FileManager.default.temporaryDirectory.appendingPathComponent("aimeeting-demo.aiff")
        let name = config.names.first ?? "bạn"
        let silence = Int((config.alarmAfterSeconds + config.replyAfterAlarmSeconds + 20) * 1000)
        let script = asleep ? """
        [[slnc 1500]] Các em nhớ nhé, độ phức tạp trung bình của thuật toán sắp xếp nhanh là en lốc en. [[slnc 1500]]
        \(name) ơi, em nhắc lại giúp cô độ phức tạp trung bình là bao nhiêu? [[slnc \(silence)]] Rồi, mình học tiếp.
        """ : """
        [[slnc 1500]] Chào mọi người, hôm nay mình họp về trang báo cáo. Hạn nộp là ba giờ chiều thứ Sáu. [[slnc 1500]]
        \(name) ơi, em sửa lỗi biểu đồ khi nào xong, có kịp trước thứ Sáu không? [[slnc 6000]]
        Rồi, nếu bạn nghe được câu này thì phần tự mở tiếng đã hoạt động. [[slnc 1500]]
        """
        do {
            try await Self.run("/usr/bin/say", ["-v", "Linh", "-o", sound.path, script])
            let player = Process()
            player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            player.arguments = [sound.path]
            isDemo = true
            defer { isDemo = false }
            let source = ProcessTap(muted: true) { $0.pid == player.processIdentifier && player.isRunning }
            await start(source: source)
            guard phase == .running else { return }
            muted = true
            try player.run()
            for _ in 0..<20 { // afplay needs a moment before Core Audio knows about it.
                try await Task.sleep(nanoseconds: 50_000_000)
                try source.refresh()
            }
            while player.isRunning, phase == .running { try await Task.sleep(nanoseconds: 200_000_000) }
            player.terminate()
            let heard = hearsAudio
            try await Task.sleep(nanoseconds: 4_000_000_000)
            await finish()
            if !heard { problem = Self.permissionHint }
        } catch { problem = error.localizedDescription }
    }

    private static let permissionHint = "Chưa nghe được âm thanh. Hãy bật AI Meeting trong Cài đặt hệ thống > Quyền riêng tư & Bảo mật > Ghi màn hình & âm thanh hệ thống, rồi mở lại ứng dụng."

    private static func run(_ path: String, _ arguments: [String]) async throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        let status: Int32 = try await withCheckedThrowingContinuation { done in
            p.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { p.terminationHandler = nil; done.resume(throwing: error) }
        }
        if status != 0 { throw AppError("Lệnh \(path) bị lỗi (mã \(status)).") }
    }

    private func start(source: AudioSource, title: String = "") async {
        guard phase == .idle else { return }
        phase = .starting
        problem = nil
        do {
            startedAt = Date()
            self.title = title
            let safeTitle = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: " ")
            let name = (Self.stamp("yyyy-MM-dd HHmmss", startedAt) + " " + safeTitle.prefix(60)).trimmingCharacters(in: .whitespaces)
            let folder = config.outputURL.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            (lines, notes, summary, chat, calls, call) = ([], "", "", [], [], nil)
            (notices, reported, watchedLines) = ([], [], 0)
            (notedLines, hearsAudio, muted, unmutedByCall) = (0, false, config.muteOnStart, false)
            self.folder = folder
            try "# Bản ghi \(name)\n\n".write(to: file("transcript.md"), atomically: true, encoding: .utf8)

            try await recognizer.start(names: config.names)
            let transcriber = Transcriber(recognizer: recognizer,
                                          onLine: { [weak self] in await self?.add($0) },
                                          onError: { [weak self] in await self?.report($0) })
            self.transcriber = transcriber
            let segmenter = Segmenter(config: config) { segment in Task { await transcriber.add(segment) } }
            self.segmenter = segmenter

            self.source = source
            var heard = false
            try source.start { [audioQueue, weak self] samples in
                audioQueue.async {
                    segmenter.push(samples)
                    if !heard, samples.contains(where: { abs($0) > 0.0005 }) {
                        heard = true
                        Task { @MainActor in self?.hearsAudio = true }
                    }
                }
            }
            meetingTimers.append(Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [audioQueue] _ in
                audioQueue.async { segmenter.closeIfIdle() }
            })
            meetingTimers.append(Timer.scheduledTimer(withTimeInterval: max(10, config.notesIntervalSeconds), repeats: true) { [weak self] _ in
                Task { @MainActor in self?.updateNotes() }
            })
            // Without this macOS may slow the app down while the user works in another window.
            stayActive()
            phase = .running
        } catch {
            problem = error.localizedDescription
            releaseAudio()
            waitForSilenceBeforeAutoStart = true
            phase = .idle
        }
    }

    public func finish() async {
        guard phase == .running else { return }
        phase = .finishing
        waitForSilenceBeforeAutoStart = true
        source?.stop()
        await withCheckedContinuation { done in
            audioQueue.async { [segmenter] in segmenter?.flush(); done.resume() }
        }
        try? await Task.sleep(nanoseconds: 100_000_000) // Let the flushed phrase reach the transcriber.
        await transcriber?.drain()
        releaseAudio()
        callTask?.cancel()
        watchTask?.cancel()
        dismissCall()
        await notesTask?.value
        if lines.isEmpty, let empty = folder { // Nobody spoke, so there is nothing worth keeping.
            try? FileManager.default.removeItem(at: empty)
            folder = nil
        }
        if config.aiSummary { await summarize() }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        phase = .idle
    }

    /// For quitting mid-meeting: the transcript is already on disk, so only the audio and helpers need closing.
    public func shutDown() {
        releaseAudio()
        codex.stop()
    }

    private func stayActive() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        // Zoom cannot be operated once the screen has gone to sleep and locked.
        activity = ProcessInfo.processInfo.beginActivity(
            options: config.autoReply || config.alarm ? [.userInitiated, .idleDisplaySleepDisabled] : .userInitiatedAllowingIdleSystemSleep, reason: "Theo dõi cuộc họp")
    }

    private func releaseAudio() {
        source?.stop()
        source = nil
        segmenter = nil
        transcriber = nil
        recognizer.stop()
        meetingTimers.forEach { $0.invalidate() }
        meetingTimers = []
    }

    public func setMuted(_ value: Bool) {
        do {
            try source?.setMuted(value)
            muted = value
            unmutedByCall = false
        } catch { problem = error.localizedDescription }
    }

    private func report(_ message: String) { problem = message }

    // MARK: Transcript and calls

    private func add(_ line: TranscriptLine) {
        lines.append(line)
        append("[\(Self.stamp("HH:mm:ss", line.time))] \(line.text)\n", to: "transcript.md")

        watch(line)

        var level = matcher.match(line.text)
        if level == .mentioned, !config.alertBeforeCheck { level = .possible }
        let recent = call.map { Date().timeIntervalSince($0.time) < config.callFollowUpSeconds } ?? false
        if recent, !(level == .called && callLevel < .called) {
            // The question often comes after the name, so keep refining the open alert.
            if let level, level > .possible { call?.quote = line.text }
            if config.aiCall { answerCall() }
        } else if let level, level > .possible {
            // An older alert may still be open because the user missed it, so this one must make a sound again.
            dismissCall()
            var active = ActiveCall(time: line.time, quote: line.text)
            if !config.aiCall { active.state = level == .called ? .ready : .mentioned }
            raise(active, level)
            if config.aiCall { answerCall() }
        } else if level == .possible, config.aiCall {
            checkQuietly(line)
        }
    }

    private func raise(_ new: ActiveCall, _ level: MatchLevel) {
        call = new
        callLevel = level
        extraFacts = []
        if level == .called || config.unmuteOnMention { unmuteForCall() }
        onCalled?(new)
        startVigil()
    }

    private func unmuteForCall() {
        guard config.unmuteWhenCalled, muted else { return }
        setMuted(false)
        unmutedByCall = !muted
    }

    /// Something sounded like the name. Alert as soon as AI thinks it may be the user.
    private func checkQuietly(_ line: TranscriptLine) {
        guard config.aiCall else { return }
        let prompt = callPrompt()
        let config = config
        Task {
            do {
                let raw = try await ask(prompt, instructions: Prompts.full(.call, config), model: config.urgentModel, effort: config.urgentEffort,
                                              schema: CallAnswer.schema, timeout: config.urgentTimeout) { partial in
                    let text = partial.replacingOccurrences(of: " ", with: "")
                    if text.contains("\"verdict\":\"called\"") {
                        Task { @MainActor in if self.config.aiCall { self.raiseIfNew(line, .called) } }
                    } else if text.contains("\"verdict\":\"mentioned\"") {
                        Task { @MainActor in if self.config.aiCall { self.raiseIfNew(line, .mentioned) } }
                    }
                }
                guard self.config.aiCall else { return }
                let answer = try Self.decode(raw)
                guard answer.verdict == .called || answer.verdict == .mentioned else { return }
                raiseIfNew(line, answer.verdict == .called ? .called : .mentioned)
                if call?.time == line.time, call?.state == .thinking { settle(answer) }
            } catch {
                guard self.config.aiCall else { return }
                raiseIfNew(line, .mentioned) // Better a false alarm than a missed call.
                if call?.time == line.time { call?.state = .failed(error.localizedDescription) }
            }
        }
    }

    private func raiseIfNew(_ line: TranscriptLine, _ level: MatchLevel) {
        guard phase == .running, call == nil, !calls.contains(where: { $0.time == line.time }) else { return }
        raise(ActiveCall(time: line.time, quote: line.text), level)
    }

    private func answerCall(retry: Bool = false) {
        guard config.aiCall else { return }
        if retry { call?.state = .thinking }
        guard callTask == nil else { callNeedsUpdate = true; return }
        callGen += 1
        let gen = callGen
        callTask = Task {
            defer { if callGen == gen { callTask = nil } }
            repeat {
                callNeedsUpdate = false
                guard let id = call?.id else { break }
                do {
                    let raw = try await ask(callPrompt(), instructions: Prompts.full(.call, config), model: config.urgentModel, effort: config.urgentEffort,
                                                  schema: CallAnswer.schema, timeout: config.urgentTimeout)
                    guard !Task.isCancelled, callGen == gen, config.aiCall else { break }
                    let answer = try Self.decode(raw)
                    if call?.id == id { settle(answer) }
                } catch {
                    guard !Task.isCancelled, callGen == gen, config.aiCall else { break }
                    if call?.id == id, call?.answer == nil { call?.state = .failed(error.localizedDescription) }
                }
            } while callNeedsUpdate && !Task.isCancelled && callGen == gen && config.aiCall
        }
    }

    private func settle(_ answer: CallAnswer) {
        if answer.verdict == .called {
            call?.answer = answer
            call?.state = .ready
            if callLevel < .called {
                callLevel = .called
                unmuteForCall()
            }
        } else if answer.verdict == .mentioned, call?.answer?.verdict != .called {
            call?.answer = answer
            call?.state = .mentioned
            if unmutedByCall { setMuted(true) }
        } else if call?.answer == nil, extraFacts.isEmpty {
            call?.state = .notForUser
            if unmutedByCall { setMuted(true) }
            let id = call?.id
            Task {
                try? await Task.sleep(nanoseconds: UInt64(config.wrongCallCloseSeconds * 1e9))
                if call?.id == id, call?.state == .notForUser { dismissCall() }
            }
        }
    }

    /// Adds something only the user knows ("xong thứ Năm") and rewrites the suggested answer with it.
    public func addFact(_ fact: String) {
        guard config.aiCall else { return }
        let fact = fact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fact.isEmpty, call != nil else { return }
        iAmHere()
        extraFacts.append(fact)
        call?.state = .thinking
        answerCall()
    }

    // MARK: Answering for a user who does not react

    /// Follows one alert until it closes: first the alarm, then the message, as long as the user does not touch the Mac.
    private func startVigil() {
        endVigil()
        autoReply = nil
        guard let id = call?.id, !isDemo || rehearsing else { return }
        let raised = Date()
        let person = config.autoReplyTo.trimmingCharacters(in: .whitespacesAndNewlines)
        vigil = Task {
            var ignoreInputUntil = raised.addingTimeInterval(0.5) // A key already on its way down is not a reaction.
            var present = false, replied = false, retried = false
            var rangSince: Date?
            while !Task.isCancelled, phase == .running, call?.id == id {
                if Date().addingTimeInterval(-secondsSinceInput()) > ignoreInputUntil { present = true }
                let waited = Date().timeIntervalSince(raised)
                let state = call?.state
                // Before AI has judged, or if it cannot, clear wording is enough to ring.
                let isCall = state == .ready || (call?.answer?.verdict == .called && state == .thinking)
                    || (state == .thinking && callLevel == .called) || Self.isFailure(state)

                let stopsRinging = present && !(config.alarmNeedsButton && alarmRinging)
                let expired = rangSince.map { Date().timeIntervalSince($0) > config.alarmMaxMinutes * 60 } ?? false
                let shouldRing = config.alarm && isCall && !stopsRinging && !expired && waited >= config.alarmAfterSeconds
                if shouldRing != alarmRinging {
                    if shouldRing, rangSince == nil { rangSince = Date() }
                    ring(shouldRing)
                }

                let canReply = rehearsing || (config.autoReply && !person.isEmpty)
                if canReply, !replied, isCall {
                    let due = raised.addingTimeInterval(config.alarmAfterSeconds + config.replyAfterAlarmSeconds)
                    if present, config.autoReplyNeedsIdle {
                        autoReply = .stopped
                        replied = true
                    } else if Date() < due {
                        autoReply = .waiting(until: due)
                    } else if Self.isFailure(state), !retried, config.aiCall {
                        retried = true
                        answerCall(retry: true)
                    } else if state != .thinking {
                        replied = true
                        await reply(to: person, id: id)
                        // Sending presses keys itself, which must not count as the user waking up.
                        ignoreInputUntil = Date().addingTimeInterval(0.5)
                    }
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    private static func isFailure(_ state: ActiveCall.State?) -> Bool { if case .failed = state { true } else { false } }

    private func reply(to person: String, id: ActiveCall.ID) async {
        guard case .send(let message, let replaced) = call?.answer.map(config.unattendedReply) ?? .send(config.safeReply, replaced: config.aiCall ? "AI chưa trả lời được" : "đã tắt AI trả lời") else {
            append("- [\(Self.stamp("HH:mm:ss", Date()))] Không gửi gì, theo câu mẫu của bạn\n\n", to: "calls.md")
            return autoReply = .silent
        }
        guard !message.isEmpty else { return autoReply = .failed("Chưa có câu an toàn để gửi.") }
        autoReply = .sending
        let why = replaced.map { " (dùng câu an toàn vì \($0))" } ?? ""
        do {
            if !rehearsing { try await sendPrivately(message, person) }
            append("- [\(Self.stamp("HH:mm:ss", Date()))] \(rehearsing ? "Diễn tập, không gửi thật" : "Đã tự gửi riêng cho \(person)"): “\(message)”\(why)\n\n", to: "calls.md")
            if call?.id == id { autoReply = .sent(message) }
        } catch {
            append("- [\(Self.stamp("HH:mm:ss", Date()))] Không tự gửi được cho \(person): \(error.localizedDescription)\n\n", to: "calls.md")
            // Nobody has answered yet, so ring again.
            if call?.id == id, let call { autoReply = .failed(error.localizedDescription); onCalled?(call) }
        }
    }

    public var canSendNow: Bool { rehearsing || !config.autoReplyTo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Sends a text the user picked in the alert. Picking it also shows that they are awake.
    public func sendNow(_ text: String) {
        guard let id = call?.id, autoReply != .sending else { return }
        endVigil()
        let person = config.autoReplyTo.trimmingCharacters(in: .whitespacesAndNewlines)
        autoReply = .sending
        Task {
            var result = AutoReply.sent(text)
            do {
                if !rehearsing { try await sendPrivately(text, person) }
                append("- [\(Self.stamp("HH:mm:ss", Date()))] Bạn đã gửi riêng cho \(person): “\(text)”\n\n", to: "calls.md")
            } catch { result = .failed(error.localizedDescription) }
            if call?.id == id { autoReply = result }
        }
    }

    private func ring(_ on: Bool) {
        guard on != alarmRinging else { return }
        alarmRinging = on
        onAlarm?(on)
    }

    private func endVigil() {
        vigil?.cancel()
        vigil = nil
        ring(false)
    }

    /// The user pressed the button: no more ringing and no message for this call.
    public func iAmHere() {
        endVigil()
        if case .waiting = autoReply { autoReply = .stopped }
    }

    // MARK: Trying out answers

    /// Asks AI exactly as in a meeting, without sending anything.
    public func tryReply(_ transcript: String) async throws -> ReplyTrial {
        guard config.aiCall else { throw AppError("Tính năng AI trả lời khi có người gọi đang tắt.") }
        let heard = transcript.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let levels = heard.map(matcher.match)
        guard let last = heard.last else { throw AppError("Chưa có câu nào để thử.") }
        let quote = heard.indices.last { levels[$0] != nil }.map { heard[$0] } ?? last
        let began = Date()
        let text = heard.enumerated().map { "[\(Self.stamp("HH:mm:ss", began.addingTimeInterval(Double($0.offset - heard.count) * 5)))] \($0.element)" }.joined(separator: "\n")
        let raw = try await ask(Self.callPrompt(notes: "", transcript: text, quote: quote, facts: []), instructions: Prompts.full(.call, config),
                                      model: config.urgentModel, effort: config.urgentEffort, schema: CallAnswer.schema, timeout: config.urgentTimeout)
        let answer = try Self.decode(raw)
        var message: String?, replaced: String?
        if case .send(let text, let why) = config.unattendedReply(answer) { (message, replaced) = (text, why) }
        return ReplyTrial(answer: answer, level: levels.compactMap { $0 }.max(), seconds: Date().timeIntervalSince(began), message: message, replaced: replaced)
    }

    public func dismissCall() {
        endVigil()
        if case .waiting = autoReply { autoReply = .stopped }
        if let call {
            calls.append(call)
            let answer = call.answer
            let kind = switch call.state {
            case .notForUser: " (AI cho là không phải gọi bạn)"
            case .mentioned: " (chỉ nhắc tới)"
            default: ""
            }
            if answer == nil, !config.aiCall {
                append("""
                ## \(Self.stamp("HH:mm:ss", call.time))\(kind)
                > \(call.quote)

                - Đã tắt AI phân tích câu gọi.


                """, to: "calls.md")
            } else {
                append("""
                ## \(Self.stamp("HH:mm:ss", call.time))\(kind)
                > \(call.quote)

                - Được hỏi: \(answer?.question ?? "chưa rõ")
                - Việc cần làm: \(answer.map { $0.todo.isEmpty ? "không có" : $0.todo.joined(separator: "; ") } ?? "chưa rõ")
                - Gợi ý trả lời: \(answer?.spoken ?? "không có")


                """, to: "calls.md")
            }
        }
        call = nil
    }

    // MARK: Topics to watch

    private static func topics(_ config: Config) -> [(title: String, phrases: [[String]])] {
        config.watchFor.map { topic in
            (topic, topic.components(separatedBy: CharacterSet(charactersIn: ",;/")).map(NameMatcher.tokens).filter { !$0.isEmpty })
        }
    }

    /// Exact wording alerts at once. AI then reads every new line for the same meaning in other words.
    private func watch(_ line: TranscriptLine) {
        guard !topics.isEmpty else { return }
        let words = NameMatcher.tokens(line.text)
        for topic in topics where topic.phrases.contains(where: { !NameMatcher.positions(of: $0, in: words).isEmpty }) {
            notify(Notice(time: line.time, topic: topic.title, quote: line.text))
        }
        guard config.aiWatch else {
            watchedLines = lines.count
            return
        }
        guard watchTask == nil else { return }
        watchGen += 1
        let gen = watchGen
        watchTask = Task {
            defer { if watchGen == gen { watchTask = nil } }
            var failures = 0
            while phase == .running, watchedLines < lines.count, failures < 3, !Task.isCancelled, watchGen == gen, config.aiWatch {
                let began = Date()
                do {
                    try await checkTopics(gen: gen)
                    failures = 0
                } catch {
                    failures += 1
                    if failures == 3, !Task.isCancelled, watchGen == gen, config.aiWatch {
                        problem = "AI chưa kiểm tra được các điều cần báo: \(error.localizedDescription)"
                    }
                }
                try? await Task.sleep(nanoseconds: UInt64(max(1, config.watchGapSeconds - Date().timeIntervalSince(began)) * 1e9))
            }
        }
    }

    private func checkTopics(gen: Int) async throws {
        let from = watchedLines, upTo = lines.count, titles = topics.map(\.title)
        func text(_ range: Range<Int>) -> String {
            lines[range].map { "[\(Self.stamp("HH:mm:ss", $0.time))] \($0.text)" }.joined(separator: "\n")
        }
        // A notice without a note comes from wording alone, so AI should still explain it.
        let known = reported.suffix(12).filter { !$0.note.isEmpty }.map { "- \($0.topic): \($0.note)" }.joined(separator: "\n")
        let raw = try await ask("""
        <reported>\n\(known)\n</reported>
        <before>\n\(text(max(0, from - config.watchContextLines)..<from))\n</before>
        <new>\n\(text(from..<upTo))\n</new>
        """, instructions: Prompts.full(.watch, config), model: config.watchModel.isEmpty ? config.urgentModel : config.watchModel,
           effort: config.watchEffort, schema: WatchAnswer.schema, timeout: config.watchTimeout)
        guard let answer = try? JSONDecoder().decode(WatchAnswer.self, from: Data(raw.utf8)) else { throw AppError("AI trả lời sai định dạng.") }
        guard phase == .running, watchGen == gen, config.aiWatch else { return }
        watchedLines = upTo
        for hit in answer.hits where titles.indices.contains(hit.topic - 1) {
            let topic = titles[hit.topic - 1]
            if let i = reported.lastIndex(where: { $0.topic == topic && $0.note.isEmpty }) {
                reported[i].note = hit.note
                if let shown = notices.firstIndex(where: { $0.id == reported[i].id }) { notices[shown].note = hit.note }
                log(reported[i])
            } else {
                notify(Notice(time: lines[upTo - 1].time, topic: topic, quote: hit.quote, note: hit.note))
            }
        }
    }

    private func notify(_ notice: Notice) {
        // The same words again before AI has explained them are the same event.
        if notice.note.isEmpty, let last = reported.last(where: { $0.topic == notice.topic }), notice.time.timeIntervalSince(last.time) < config.noticeRepeatSeconds { return }
        reported.append(notice)
        notices.append(notice)
        notices = notices.suffix(max(1, config.maxNotices))
        log(notice)
        onNotice?(notice)
    }

    private func log(_ notice: Notice) {
        append("- [\(Self.stamp("HH:mm:ss", notice.time))] \(notice.topic): \(notice.note.isEmpty ? "" : notice.note + " ")“\(notice.quote)”\n", to: "alerts.md")
    }

    public func dismissNotice(_ id: Notice.ID) { notices.removeAll { $0.id == id } }
    public func dismissNotices() { notices = [] }

    private func callPrompt() -> String {
        var recent = transcript(from: 0)
        if recent.count > config.callContextCharacters { recent = "...\n" + recent.suffix(config.callContextCharacters) }
        return Self.callPrompt(notes: notes, transcript: recent, quote: call?.quote, facts: extraFacts)
    }

    private static func callPrompt(notes: String, transcript: String, quote: String?, facts: [String]) -> String {
        var text = "<notes>\n\(notes)\n</notes>\n<transcript>\n\(transcript)\n</transcript>"
        if let quote { text += "\nCâu nhắc tới người dùng: \(quote)" }
        if !facts.isEmpty {
            text += "\nChính người dùng vừa bổ sung thông tin sau. Hãy dùng nó để trả lời, verdict là \"called\":\n- " + facts.joined(separator: "\n- ")
        }
        return text
    }

    private static func decode(_ raw: String) throws -> CallAnswer {
        do { return try JSONDecoder().decode(CallAnswer.self, from: Data(raw.utf8)) } catch {
            throw AppError("AI trả lời sai định dạng.")
        }
    }

    // MARK: Notes, chat, summary

    private func updateNotes() {
        guard config.aiNotes else { return }
        let fresh = transcript(from: notedLines)
        guard notesTask == nil, phase == .running, fresh.count > 300 else { return }
        let upTo = lines.count
        notesGen += 1
        let gen = notesGen
        notesTask = Task {
            defer { if notesGen == gen { notesTask = nil } }
            do {
                let updated = try await ask("<notes>\n\(notes)\n</notes>\n<transcript>\n\(fresh)\n</transcript>",
                                            instructions: Prompts.full(.notes, config), model: config.notesModel, effort: config.notesEffort, timeout: config.notesTimeout)
                guard !Task.isCancelled, notesGen == gen, config.aiNotes else { return }
                notes = updated
                notedLines = upTo
                try notes.write(to: file("notes.md"), atomically: true, encoding: .utf8)
            } catch {
                guard !Task.isCancelled, notesGen == gen, config.aiNotes else { return }
                problem = "Chưa cập nhật được ghi chú, sẽ thử lại: \(error.localizedDescription)"
            }
        }
    }

    public func send(_ question: String) {
        guard config.aiChat else { return }
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !chatBusy else { return }
        let history = chat.suffix(8).map { ($0.fromUser ? "Người dùng: " : "Bạn: ") + $0.text }.joined(separator: "\n")
        let prompt = """
        <notes>\n\(summary.isEmpty ? notes : summary)\n</notes>
        <transcript>\n\(transcript(from: 0))\n</transcript>
        Trao đổi trước đó:\n\(history)
        Câu hỏi của người dùng: \(question)
        """
        chat.append(ChatMessage(fromUser: true, text: question))
        let reply = ChatMessage(fromUser: false, text: "")
        chat.append(reply)
        chatBusy = true
        chatGen += 1
        let gen = chatGen
        func show(_ text: String) {
            if let i = chat.firstIndex(where: { $0.id == reply.id }) { chat[i].text = text }
        }
        chatTask = Task {
            defer {
                if chatGen == gen {
                    chatBusy = false
                    chatTask = nil
                }
            }
            do {
                let result = try await ask(prompt, instructions: Prompts.full(.chat, config), model: config.chatModel.isEmpty ? config.urgentModel : config.chatModel,
                                           effort: config.chatEffort, timeout: config.chatTimeout) { partial in
                    Task { @MainActor in if self.chatBusy, self.chatGen == gen, self.config.aiChat { show(partial) } }
                }
                guard !Task.isCancelled, chatGen == gen, config.aiChat else { return }
                show(result)
            } catch {
                guard !Task.isCancelled, chatGen == gen, config.aiChat else { return }
                show("Lỗi: \(error.localizedDescription)")
            }
        }
    }

    public func summarize() async {
        guard config.aiSummary, !lines.isEmpty else { return }
        let callText = (try? String(contentsOf: file("calls.md"), encoding: .utf8)) ?? ""
        let prompt = """
        \(title.isEmpty ? "" : "Tên cuộc họp trong lịch: \(title). ")Bắt đầu lúc \(Self.stamp("HH:mm 'ngày' dd/MM/yyyy", startedAt)).
        <notes>\n\(notes)\n</notes>
        <calls>\n\(callText)\n</calls>
        <transcript>\n\(transcript(from: 0))\n</transcript>
        """
        do {
            summary = try await ask(prompt, instructions: Prompts.full(.summary, config), model: config.summaryModel, effort: config.summaryEffort, timeout: config.summaryTimeout)
            try summary.write(to: file("summary.md"), atomically: true, encoding: .utf8)
        } catch {
            problem = "Chưa tóm tắt được (bản ghi vẫn còn trong thư mục buổi họp): \(error.localizedDescription)"
        }
    }

    // MARK: Helpers

    /// Sends one question to whichever AI is chosen. `model` and `effort` are only for Codex.
    private func ask(_ prompt: String, instructions: String, model: String, effort: String, schema: [String: Any]? = nil,
                     timeout: Double, onDelta: (@Sendable (String) -> Void)? = nil) async throws -> String {
        let config = config
        if config.useAPI {
            return try await APIClient().ask(prompt, instructions: instructions, config: config, schema: schema, timeout: timeout, onDelta: onDelta)
        }
        return try await codex.ask(prompt, instructions: instructions, model: model, effort: effort, schema: schema, timeout: timeout, onDelta: onDelta)
    }

    /// Asks the API for a tiny structured answer, so a wrong address, key or model shows before a meeting.
    public func testAPI() async throws -> Double {
        let began = Date()
        let schema: [String: Any] = ["type": "object", "additionalProperties": false, "required": ["ok"],
                                     "properties": ["ok": ["type": "boolean"]]]
        let raw = try await APIClient().ask("Trả về ok là true.", instructions: "Đây là lần kiểm tra kết nối.",
                                            config: config, schema: schema, timeout: config.urgentTimeout)
        guard (try? JSONDecoder().decode([String: Bool].self, from: Data(raw.utf8)))?["ok"] != nil else {
            throw AppError("API trả lời được nhưng không đúng định dạng JSON: \(raw.prefix(100))")
        }
        return Date().timeIntervalSince(began)
    }

    private func transcript(from index: Int) -> String {
        lines[min(index, lines.count)...].map { "[\(Self.stamp("HH:mm:ss", $0.time))] \($0.text)" }.joined(separator: "\n")
    }

    private func file(_ name: String) -> URL { (folder ?? config.outputURL).appendingPathComponent(name) }

    private func append(_ text: String, to name: String) {
        do {
            let url = file(name)
            if !FileManager.default.fileExists(atPath: url.path) { try Data().write(to: url) }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
        } catch { problem = "Không ghi được file \(name): \(error.localizedDescription)" }
    }

    private static func stamp(_ format: String, _ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f.string(from: date)
    }
}
