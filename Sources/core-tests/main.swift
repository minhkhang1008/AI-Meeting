import Foundation
import MeetingCore

var failures = 0
func expect<T: Equatable>(_ got: T, _ want: T, _ label: String) {
    if got != want { failures += 1; print("FAIL \(label): got \(got), want \(want)") }
}

do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let transcript = dir.appendingPathComponent("transcript.md")
    try "# Bản ghi thử\n\n".write(to: transcript, atomically: true, encoding: .utf8)
    expect(try? MeetingExport.combined.content(in: dir), nil, "empty export")
    try "[09:10] Xin chào".write(to: transcript, atomically: true, encoding: .utf8)
    expect(try? MeetingExport.notes.content(in: dir), nil, "missing notes")
    try "Ghi chú thử".write(to: dir.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
    let combined = try MeetingExport.combined.content(in: dir)
    expect(combined.contains("Ghi chú thử") && combined.contains("[09:10] Xin chào"), true, "combined export")
    do {
        try MeetingExport.save(combined, to: transcript, source: dir)
        expect(true, false, "source overwrite")
    } catch {}
    expect(try? MeetingExport.transcript.content(in: dir), "[09:10] Xin chào", "original preserved")
    let output = dir.appendingPathComponent("export.md")
    try MeetingExport.save(combined, to: output, source: dir)
    expect(try? String(contentsOf: output, encoding: .utf8), combined, "markdown roundtrip")
} catch { failures += 1; print("FAIL export", error) }

var config = Config()
config.names = ["Khang", "Minh Khang"]
config.soundAlikes = ["Khăng", "Khăn", "Khan", "Kháng", "Kang", "Khàng"]
config.teams = ["đội giao diện", "team design"]
let matcher = NameMatcher(config: config)
let cases: [(String, MatchLevel?)] = [
    ("Phần này thì Khang ơi, em cập nhật tiến độ giúp anh nhé.", .called),
    ("Minh Khang cho mọi người biết khi nào xong báo cáo được không?", .called),
    ("Anh Khang nghĩ sao về phương án này?", .called),
    ("Mời bạn Khang trình bày.", .called),
    ("Rồi, tiếp theo là nhờ em Minh Khang.", .called),
    ("KHANG ƠI", .called),
    ("Đội giao diện có ý kiến gì không?", .called),
    ("Team design nghĩ sao?", .called),
    ("Doi giao dien ơi", .called),
    ("Khang đang làm phần đó rồi.", .mentioned),
    ("Cái này chắc phải hỏi bạn Khang bên đội thiết kế.", .mentioned),
    ("Nhà mình xây khang trang quá.", .possible),
    ("Anh khăn nghĩ sao về phương án này.", .called),
    ("Thuốc kháng sinh tăng giá.", .possible),
    ("Khánh ơi, em gửi file chưa?", nil),
    ("Khách hàng muốn đổi lịch.", nil),
    ("", nil),
]
for (text, want) in cases { expect(matcher.match(text), want, text) }
expect(matcher.match("Mời Khang".decomposedStringWithCanonicalMapping), .called, "decomposed Unicode")

// The recognizer gives no punctuation.
let spoken: [(String, MatchLevel?)] = [
    ("minh khang cho mọi người biết khi nào xong báo cáo được không", .called),
    ("khang làm xong phần đó chưa ạ", .called),
    ("khang đang làm đến đâu rồi", .called),
    ("khang đang làm phần đó rồi", .mentioned),
    ("khang làm không kịp nên lùi sang ba giờ", .mentioned),
]
for (text, want) in spoken { expect(matcher.match(text), want, text) }

var many = Config()
many.names = ["Khang", "Minh Khang"]
many.soundAlikes = ["Khăng", "Khăn", "Khan", "Kháng", "Kang", "Khàng"]
many.teams = ["Khang design", "Khang nhóm A", "Khang nhóm 12", "Minh Khang", "Khang dự án B", "K65", "tổ 21"]
let aliases = NameMatcher(config: many)
let called: [(String, MatchLevel?)] = [
    ("khang nhóm mười hai lên trình bày", .called),
    ("bạn khang dự án bờ cập nhật tiến độ", .called),
    ("khang dự án bê có đây không", .called),
    ("khang nhóm bảy ơi báo cáo đến đâu", .called),
    ("khang đi dài gửi file rồi", .mentioned),
    ("nhóm mười hai lên trình bày", .mentioned),
    ("mời nhóm mười hai", .called),
    ("nhóm 12 nộp bài", .mentioned),
    ("dự án bê thì sao rồi", .called),
    ("ca sáu lăm nộp bài", .mentioned),
    ("tổ hai mươi mốt họp riêng", .mentioned),
    ("minh khang đã nộp", .mentioned),
    ("phần design làm lại", nil),
    ("nhóm mười ba lên trình bày", nil),
    ("việc này khó khăn lắm", nil),
]
for (text, want) in called { expect(aliases.match(text), want, text) }

var one = Config()
one.teams = ["tin", "lớp tin", "11 tin"]
let loose = NameMatcher(config: one)
expect(loose.match("thông tin trên slide hơi mờ"), .possible, "one ordinary word waits for Codex")
expect(loose.match("lớp tin nộp bài"), .mentioned, "group of two words alerts")
expect(loose.match("mười một tin ơi"), .called, "group with a number")

let taught = Config()
expect(taught.blockedPhrase(in: "Dạ em có mặt ạ"), "có mặt", "claim of being present")
expect(taught.blockedPhrase(in: "Dạ máy em không có mic ạ"), nil, "harmless sample")
expect(Config.isSilence("[Không trả lời]"), true, "typed silence")
expect(Config.isSilence("Dạ em không trả lời được ạ"), false, "a sentence is not silence")

func recipient(_ label: String) -> Bool { ZoomChat.isRecipient(label, "Nguyễn Văn An") }
expect(recipient("To: Nguyễn Văn An (Direct Message)"), true, "chosen person")
expect(recipient("Everyone"), false, "everyone")
expect(recipient("Nguyễn Văn Anh"), false, "similar name")
expect(recipient("Nguyễn Văn An, Everyone"), false, "group")

func tidy(_ text: String) -> String { SpeechRecognizer.tidy(text, names: ["Khang", "Minh Khang"]) }
expect(tidy(" MỜI BẠN MINH KHANG  TRÌNH BÀY "), "Mời bạn Minh Khang trình bày", "names keep their capitals")
expect(tidy("KHÁNG SINH KHANGX"), "Kháng sinh khangx", "only whole names")
expect(tidy(" . "), "", "nothing said")

func tone(_ seconds: Double, _ level: Float) -> [Float] {
    (0..<Int(seconds * 16_000)).map { level * sin(Float($0) * 0.08) }
}
func segments(_ audio: [Float], chunk: Int = 700) -> [Double] {
    var out: [Double] = []
    let s = Segmenter { out.append($0.seconds) }
    for i in stride(from: 0, to: audio.count, by: chunk) { s.push(Array(audio[i..<min(i + chunk, audio.count)])) }
    s.flush()
    return out
}
expect(segments(tone(5, 0)).count, 0, "silence")
expect(segments(tone(1, 0) + tone(0.1, 0.2) + tone(1, 0)).count, 0, "short click")
expect(segments(tone(1, 0) + tone(2, 0.2) + tone(1, 0) + tone(2, 0.2) + tone(1, 0)).count, 2, "two phrases")
let long = segments(tone(1, 0) + tone(25, 0.2) + tone(1, 0))
expect(long.allSatisfy { $0 <= 10 }, true, "long speech is split")
expect(abs(long.reduce(0, +) - 25.8) < 0.5, true, "splitting loses nothing (\(long))")
var closed = 0
let idle = Segmenter { _ in closed += 1 }
let now = Date()
idle.push(tone(1, 0.2), now: now)
idle.closeIfIdle(now: now.addingTimeInterval(0.3)); expect(closed, 0, "phrase still open")
idle.closeIfIdle(now: now.addingTimeInterval(1)); expect(closed, 1, "phrase closed when input stops")

let old = try JSONDecoder().decode(Config.self, from: Data(#"{"names":["An"]}"#.utf8))
expect(old.names, ["An"], "config value kept")
expect(old.autoStart, true, "missing config key uses default")

expect(old.alarmAfterSeconds, 10, "missing alarm setting uses the default")
expect(try JSONDecoder().decode(Config.self, from: Data(#"{"playSound":false}"#.utf8)).playNoticeSound, false, "silence chosen earlier covers notices")

var own = Config()
own.names = ["An"]
own.setPrompt(.call, "Trả lời thật vui.")
own.pauseSeconds = 1.5
own.wordsAfter = ["đọc"]
own = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(own))
expect(own.prompt(.call), "Trả lời thật vui.", "own prompt survives saving")
expect(own.prompt(.notes), PromptKind.notes.standard, "other prompts stay standard")
own.setPrompt(.call, PromptKind.call.standard)
expect(own.prompts.isEmpty, true, "typing the standard text again is no change")
own.setPrompt(.common, "  ")
expect(own.prompt(.common), PromptKind.common.standard, "an empty prompt falls back")
expect(NameMatcher(config: own).match("an đọc"), .called, "own cue word")
expect(NameMatcher(config: own).match("an ý kiến"), .mentioned, "removed cue word")
expect(own.withDefaultBehavior.names, ["An"], "reset keeps the name")
expect(own.withDefaultBehavior.pauseSeconds, 0.45, "reset restores timing")
var slow = 0
let patient = Segmenter(config: own) { _ in slow += 1 }
patient.push(tone(2, 0.2) + tone(1, 0) + tone(2, 0.2) + tone(2, 0))
expect(slow, 1, "a longer pause setting joins phrases")

// Own API
var api = Config()
(api.useAPI, api.apiBaseURL, api.apiKey, api.apiModel) = (true, "http://127.0.0.1:8080/v1", "k", "m")
expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(api)), api, "API settings survive saving")
expect(api.withDefaultBehavior.apiKey, "k", "reset keeps the API")

// Zoom links
func url(_ text: String) -> String? { ZoomLink(text)?.url.absoluteString }
expect(url("https://us05web.zoom.us/j/81234567890?pwd=aB3.x_1&from=addon"), "zoommtg://us05web.zoom.us/join?action=join&confno=81234567890&pwd=aB3.x_1", "join link")
expect(url("""
An is inviting you to a scheduled Zoom meeting.
Join Zoom Meeting
https://zoom.us/j/81234567890
Meeting ID: 812 3456 7890
Passcode: a&b+c
"""), "zoommtg://zoom.us/join?action=join&confno=81234567890&pwd=a%26b%2Bc", "invitation")
expect(url("ID cuộc họp: 812 3456 7890\nMật mã: 123456"), "zoommtg://zoom.us/join?action=join&confno=81234567890&pwd=123456", "Vietnamese invitation without a link")
expect(ZoomLink("https://us05web.zoom.us/j/81234567890?pwd=aB3cD4eF5gH6.1")?.webURL?.absoluteString, "https://us05web.zoom.us/j/81234567890?pwd=aB3cD4eF5gH6.1", "browser link")
expect(ZoomLink("ID: 81234567890\nPasscode: 123456")?.webURL, nil, "typed passcode cannot go in a browser link")
expect(url("https://zoom.us/my/khang"), nil, "personal link")
expect(url("https://zoom.us.evil.com/j/81234567890"), nil, "other site")
expect(url("Gọi 0912345678 nhé"), nil, "unrelated number")

// Schedule
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { // December 2026; the 22nd is a Tuesday
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}
let link = ZoomLink("ID: 81234567890")!
var once = ScheduledMeeting(title: "Một lần", link: link, start: at(23, 9))
expect(once.due(at: at(23, 8, 59), calendar: calendar), nil, "too early")
expect(once.due(at: at(23, 8, 59), early: 120, calendar: calendar), at(23, 9), "joins early when asked")
expect(once.due(at: at(23, 9), calendar: calendar), at(23, 9), "on time")
expect(once.due(at: at(23, 9, 19), calendar: calendar), at(23, 9), "late after sleep")
expect(once.due(at: at(23, 9, 20), calendar: calendar), nil, "too late")
once.lastJoined = at(23, 9)
expect(once.due(at: at(23, 9, 1), calendar: calendar), nil, "not joined twice")
var weekly = ScheduledMeeting(title: "Hằng tuần", link: link, start: at(22, 9), weekdays: [2, 4])
expect(weekly.next(after: at(22, 10), calendar: calendar), at(23, 9), "next weekday")
expect(weekly.due(at: at(28, 9), calendar: calendar), at(28, 9), "Monday")
expect(weekly.due(at: at(29, 9), calendar: calendar), nil, "Tuesday is off")
expect(weekly.due(at: at(21, 9), calendar: calendar), nil, "before the first date")
weekly.lastJoined = at(23, 9)
expect(weekly.next(after: at(23, 8), calendar: calendar), at(28, 9), "skips the joined occurrence")
weekly.enabled = false
expect(weekly.due(at: at(28, 9), calendar: calendar), nil, "disabled")

var saved = Config()
saved.meetings = [once]
expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(saved)).meetings, [once], "meetings survive saving")

// AI feature toggles
expect(Config().enabledAIFeatureCount, 5, "all AI features enabled by default")
expect(Config().isAIEnabled(.common), true, "common prompt enabled when any AI feature is on")
expect(old.aiCall && old.aiWatch && old.aiChat && old.aiNotes && old.aiSummary, true, "missing ai flags default to true")

var mixed = Config()
mixed.aiNotes = false
mixed.aiSummary = false
let decodedMixed = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(mixed))
expect(decodedMixed.aiNotes, false, "aiNotes false survives saving")
expect(decodedMixed.aiSummary, false, "aiSummary false survives saving")
expect(decodedMixed.aiCall && decodedMixed.aiWatch && decodedMixed.aiChat, true, "other AI flags stay true")
expect(decodedMixed.enabledAIFeatureCount, 3, "enabledAIFeatureCount counts enabled flags")
expect(decodedMixed.isAIEnabled(.notes), false, "isAIEnabled(.notes) false")
expect(decodedMixed.isAIEnabled(.common), true, "isAIEnabled(.common) still true")
expect(decodedMixed.withDefaultBehavior.enabledAIFeatureCount, 5, "reset restores all AI features")

var allOff = Config()
(allOff.aiCall, allOff.aiWatch, allOff.aiChat, allOff.aiNotes, allOff.aiSummary) = (false, false, false, false, false)
(allOff.useAPI, allOff.apiBaseURL, allOff.apiModel) = (true, "not a url", "")
expect(allOff.enabledAIFeatureCount, 0, "allOff count is 0")
expect(allOff.isAIEnabled(.common), false, "isAIEnabled(.common) false when all AI off")

Task { @MainActor in
    let engine = MeetingEngine(config: allOff, savesConfig: false)
    engine.send("Xin chào")
    expect(engine.chat.isEmpty, true, "send is a no-op when aiChat is off")
    expect(engine.chatBusy, false, "chatBusy stays false when aiChat is off")
    await engine.summarize()
    expect(engine.problem, nil, "summarize is a no-op when aiSummary is off")
    do {
        _ = try await engine.tryReply("Khang ơi")
        failures += 1
        print("FAIL tryReply should throw when aiCall is off")
    } catch {
        expect(error.localizedDescription, "Tính năng AI trả lời khi có người gọi đang tắt.", "tryReply disabled error")
    }
    engine.addFact("xong rồi")
    expect(engine.call == nil, true, "addFact is a no-op when aiCall is off")

    print(failures == 0 ? "All checks passed" : "\(failures) failed")
    exit(failures == 0 ? 0 : 1)
}
RunLoop.main.run()
