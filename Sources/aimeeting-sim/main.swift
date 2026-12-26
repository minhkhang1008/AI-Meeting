import Combine
import Foundation
import MeetingCore

// aimeeting-sim --file talk.wav        full pipeline on a 16 kHz mono WAV, played at real speed
// aimeeting-sim --transcribe talk.wav  speech recognition only, as fast as possible
// aimeeting-sim --replies [rounds]     what Codex would send in classroom scenarios, using the saved settings
// aimeeting-sim --alarm-check          silent check of the alarm's volume handling
// aimeeting-sim --list                 processes that currently use audio
// aimeeting-sim --tap <pid> <seconds>  tap one process, muting it halfway, and report the level heard
setbuf(stdout, nil)
let args = Array(CommandLine.arguments.dropFirst())

/// The AI chosen in the app, or the one in SIM_API_URL, SIM_API_MODEL and SIM_API_KEY.
func chooseAI(_ config: inout Config) {
    let saved = (try? Config.load()) ?? Config(), env = ProcessInfo.processInfo.environment
    (config.useAPI, config.apiBaseURL, config.apiKey, config.apiModel, config.apiExtra) =
        (saved.useAPI, saved.apiBaseURL, saved.apiKey, saved.apiModel, saved.apiExtra)
    if let url = env["SIM_API_URL"] {
        (config.useAPI, config.apiBaseURL, config.apiKey, config.apiModel) = (true, url, env["SIM_API_KEY"] ?? "", env["SIM_API_MODEL"] ?? "")
    }
}

@MainActor func simulate(_ path: String) async throws {
    let source = try FileSource(url: URL(fileURLWithPath: path))
    var config = Config()
    chooseAI(&config)
    config.teams = ["đội giao diện"]
    config.notesIntervalSeconds = 20
    config.autoReply = true
    config.autoReplyTo = "Người nhận thử"
    config.alarmAfterSeconds = 6
    config.replyAfterAlarmSeconds = 6
    config.outputFolder = ProcessInfo.processInfo.environment["SIM_OUTPUT"] ?? NSTemporaryDirectory() + "aimeeting-sim"
    if let prompt = ProcessInfo.processInfo.environment["SIM_CALL_PROMPT"] { config.setPrompt(.call, PromptKind.call.standard + "\n" + prompt) }
    let engine = MeetingEngine(config: config, savesConfig: false) { _ in source }
    let began = Date()
    func log(_ text: String) { print(String(format: "%6.1fs  ", Date().timeIntervalSince(began)) + text) }

    // Never touches the real Zoom. SIM_ACTIVE=1 pretends that the user is at the keyboard.
    let active = ProcessInfo.processInfo.environment["SIM_ACTIVE"] == "1"
    engine.sendPrivately = { log("SEND   to \($1): \($0)") }
    engine.secondsSinceInput = { active ? 0 : 9_999 }
    engine.onAlarm = { on in
        log("ALARM  \(on ? "on" : "off")")
        // SIM_SEND=1: the user wakes up and presses the send button.
        if on, ProcessInfo.processInfo.environment["SIM_SEND"] != nil, let chat = engine.call?.answer?.chat {
            Task { @MainActor in try? await Task.sleep(nanoseconds: 1_000_000_000); engine.sendNow(chat) }
        }
    }
    engine.onNotice = { log("NOTICE \($0.topic) | \($0.note) | \($0.quote)") }

    engine.onCalled = { log("ALERT  \($0.quote)  muted=\(engine.muted)") }
    var bag = Set<AnyCancellable>()
    engine.$lines.dropFirst().sink { if let l = $0.last { log("TEXT   \(l.text)") } }.store(in: &bag)
    engine.$call.removeDuplicates().sink { if let c = $0 { log("CALL   \(c.state) \(c.answer.map { "\($0)" } ?? "")") } }.store(in: &bag)
    engine.$notes.dropFirst().sink { if !$0.isEmpty { log("NOTES  \($0.count) characters") } }.store(in: &bag)
    engine.$autoReply.removeDuplicates().sink { if let a = $0 { log("REPLY  \(a)") } }.store(in: &bag)
    engine.$notices.dropFirst().removeDuplicates().sink { for n in $0 where !n.note.isEmpty { log("NOTE   \(n.note)") } }.store(in: &bag)
    engine.$problem.sink { if let p = $0 { log("PROBLEM \(p)") } }.store(in: &bag)

    await engine.start()
    log("started, \(engine.phase), audio \(Int(source.seconds))s")
    let playing = Date()
    while Date().timeIntervalSince(playing) < source.seconds + 1 { try await Task.sleep(nanoseconds: 200_000_000) }
    let waitUntil = Date().addingTimeInterval(25)
    while Date() < waitUntil {
        if case .waiting = engine.autoReply {} else if engine.autoReply != .sending, engine.call?.state != .thinking { break }
        try await Task.sleep(nanoseconds: 200_000_000)
    }
    engine.send("Hạn chót của báo cáo là khi nào?")
    while engine.chatBusy { try await Task.sleep(nanoseconds: 100_000_000) }
    log("CHAT   \(engine.chat.last?.text ?? "")")
    engine.dismissCall()
    await engine.finish()
    log("done \(engine.folder?.path ?? "")")
    print(engine.summary)
    engine.shutDown()
}

/// Asks Codex about every classroom scenario, several rounds, and prints what would be sent.
@MainActor func replies(_ rounds: Int) async {
    var config = (try? Config.load()) ?? Config()
    config.meetings = []
    chooseAI(&config)
    let engine = MeetingEngine(config: config, savesConfig: false)
    let jobs = (0..<rounds).flatMap { _ in ReplyScenario.all(name: "Khang") }
    var out: [String: [String]] = [:]
    await withTaskGroup(of: Void.self) { group in
        for lane in 0..<6 {
            group.addTask { @MainActor in
                for i in stride(from: lane, to: jobs.count, by: 6) {
                    let s = jobs[i]
                    do {
                        let t = try await engine.tryReply(s.transcript)
                        out[s.title, default: []].append("\(s.expected.contains(t.answer.verdict) ? "ok " : "BAD") \(t.level.map { "\($0)" } ?? "UNHEARD") \(t.answer.verdict) \(String(format: "%.1fs", t.seconds)) | \(t.message ?? "-")\(t.answer.verdict == .called ? "  || BẤM: \(t.answer.chat)" : "")\(t.replaced.map { "  <= \($0)" } ?? "")")
                    } catch { out[s.title, default: []].append("ERROR \(error.localizedDescription)") }
                }
            }
        }
    }
    for s in ReplyScenario.all(name: "Khang") { print("# \(s.title)"); out[s.title]?.forEach { print("   \($0)") } }
    engine.shutDown()
}

func transcribe(_ path: String) async throws {
    let source = try FileSource(url: URL(fileURLWithPath: path))
    var phrases: [AudioSegment] = []
    let segmenter = Segmenter { phrases.append($0) }
    segmenter.push(source.samples)
    segmenter.flush()
    let recognizer = SpeechRecognizer()
    try await recognizer.start(names: Config().names)
    let began = Date()
    for phrase in phrases { print(try await recognizer.transcribe(phrase.samples)) }
    let took = Date().timeIntervalSince(began)
    FileHandle.standardError.write(Data(String(format: "%d phrases, %.0f s of audio in %.1f s\n", phrases.count, source.seconds, took).utf8))
    recognizer.stop()
}

func tap(_ pid: pid_t, _ seconds: Double) throws {
    let source = ProcessTap(muted: false) { $0.pid == pid }
    var levels: [Float] = []
    let lock = NSLock()
    try source.start { samples in
        lock.lock(); levels.append(samples.map(abs).max() ?? 0); lock.unlock()
    }
    for (name, muted) in [("audible", false), ("muted", true)] {
        try source.setMuted(muted)
        lock.lock(); levels = []; lock.unlock()
        Thread.sleep(forTimeInterval: seconds / 2)
        lock.lock(); print("\(name): \(levels.count) buffers, peak \(levels.max() ?? 0)"); lock.unlock()
    }
    source.stop()
}

switch args.first {
case "--file" where args.count == 2:
    Task { do { try await simulate(args[1]); exit(0) } catch { print(error.localizedDescription); exit(1) } }
    RunLoop.main.run()
case "--transcribe" where args.count == 2:
    Task { do { try await transcribe(args[1]); exit(0) } catch { print(error.localizedDescription); exit(1) } }
    RunLoop.main.run()
case "--replies":
    Task { await replies(args.count > 1 ? Int(args[1]) ?? 1 : 1); exit(0) }
    RunLoop.main.run()
case "--alarm-check": // Silent: checks that the speakers are found and the volume returns.
    Task { @MainActor in
        let alarm = Alarm(), config = Config()
        print("before", Alarm.speakerReport)
        do { try alarm.start(config, gain: 0) } catch { print(error.localizedDescription) }
        try? await Task.sleep(nanoseconds: 500_000_000)
        print("during", Alarm.speakerReport)
        alarm.stop()
        print("after ", Alarm.speakerReport)
        exit(0)
    }
    RunLoop.main.run()
case "--tap" where args.count == 3:
    do { try tap(pid_t(args[1]) ?? 0, Double(args[2]) ?? 4) } catch { print(error.localizedDescription); exit(1) }
case "--list":
    for p in AudioProcess.all() { print(p.pid, p.bundleID, p.isPlaying ? "playing" : "") }
default:
    print("aimeeting-sim --file <wav> | --transcribe <wav> | --tap <pid> <seconds> | --list")
    exit(2)
}
