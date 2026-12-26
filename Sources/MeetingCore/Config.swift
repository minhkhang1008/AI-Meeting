import Foundation

public struct Config: Codable, Equatable {
    public var names: [String] = []
    /// Spellings the recognizer may produce for the name. These never alert on their own; Codex checks first.
    public var soundAlikes: [String] = []
    /// Other ways people call the user: teams, groups, projects, or the name with one of them ("Khang nhóm 12").
    public var teams: [String] = []
    /// Topics to alert about even when nobody says the name. Commas separate phrases that alert the moment they are heard;
    /// Codex also looks for the same meaning in other words.
    public var watchFor = [
        "Hạn nộp, thời hạn, deadline",
        "Giao việc, giao bài tập, nộp bài, chia nhóm",
        "Điểm danh, gọi tên từng người",
        "Trả lời vào khung chat, nhắn vào chat, bật mic, bật camera",
        "Đổi lịch, đổi link, lịch họp sau, buổi sau",
    ]
    /// Shortest time between two Codex checks for these topics.
    public var watchGapSeconds = 8.0
    /// Free text that helps Codex tell the user apart from someone with the same name.
    public var sameNameHint = ""

    /// Answers a call with a private Zoom message when the user does not react, for example because they fell asleep.
    public var autoReply = false
    /// Exactly as the person's name appears in Zoom.
    public var autoReplyTo = ""
    /// Counted from the moment the alarm is due.
    public var replyAfterAlarmSeconds = 15.0
    public var maxReplyWords = 20
    /// Sent instead when Codex fails or writes something from `riskyPhrases`.
    public var safeReply = "Dạ em xin phép trả lời sau ạ."
    /// Claims nobody should make for a user who may be asleep.
    public var riskyPhrases = ["có mặt", "em đây", "đang nghe", "nghe rõ", "vẫn nghe", "đã nộp", "nộp rồi", "đã làm", "làm xong", "đã xong", "xong rồi",
                               "mạng", "mất mic", "em hứa", "em nhận", "em đồng ý", "đang ngủ", "ngủ quên"]
    /// Answers the user wrote or approved, shown to Codex as models.
    public var replyExamples: [ReplyExample] = []
    /// What kind of meetings these are.
    public var setting = "Thường là buổi học online ở giảng đường đại học: thầy cô giảng bài và gọi sinh viên trả lời. Người dùng là sinh viên, xưng em, gọi thầy hoặc cô theo cách người nói tự xưng."

    /// Rings loudly when somebody calls and the user does not touch the Mac.
    public var alarm = true
    public var alarmAfterSeconds = 10.0
    public var alarmSound = "Dồn dập"
    public var alarmVolume = 100.0
    public var alarmThroughSpeakers = true
    /// Off: any key or mouse movement stops the alarm.
    public var alarmNeedsButton = false
    public var alarmMaxMinutes = 5.0

    public var autoStart = true
    public var muteOnStart = true
    public var unmuteWhenCalled = true
    public var playSound = true

    /// On: every task goes to an OpenAI-style API with `apiModel`, and Codex is not used.
    public var useAPI = false
    public var apiBaseURL = ""
    public var apiKey = ""
    public var apiModel = ""
    /// JSON object added to every API request, for options only that server knows.
    public var apiExtra = ""

    public var aiCall = true
    public var aiWatch = true
    public var aiChat = true
    public var aiNotes = true
    public var aiSummary = true

    public var urgentModel = "gpt-6.2-sol"
    public var notesModel = "gpt-6.2-sol"
    public var summaryModel = "gpt-6.3-astra"
    public var notesIntervalSeconds = 180.0

    public var meetings: [ScheduledMeeting] = []
    public var joinEarlyMinutes = 0

    public var outputFolder = "~/AI Meeting Notes"
    public var targetBundlePrefixes = ["us.zoom."]

    /// Off: send even while the user is typing or moving the mouse.
    public var autoReplyNeedsIdle = true
    public var testMessage = "Tin nhắn thử từ AI Meeting"
    /// Alert as soon as the name is heard. Off: wait until Codex agrees, unless the wording clearly addresses the user.
    public var alertBeforeCheck = true
    public var unmuteOnMention = false
    /// Speech within this time after an alert belongs to the same call.
    public var callFollowUpSeconds = 25.0
    public var wrongCallCloseSeconds = 15.0
    /// The same topic wording again within this time does not alert twice.
    public var noticeRepeatSeconds = 30.0
    public var maxNotices = 4
    public var playNoticeSound = true
    public var callSound = "Glass"
    public var callSoundRepeats = 2
    public var noticeSound = "Ping"
    public var autoStartAfterSeconds = 6.0
    public var endAfterSilenceSeconds = 90.0
    public var endAfterQuitSeconds = 16.0
    /// How long to stay with a meeting in which nobody has spoken yet.
    public var firstWordsWaitMinutes = 30.0
    /// Empty means the same model as `urgentModel`. So does `chatModel`.
    public var watchModel = ""
    public var chatModel = ""
    public var urgentEffort = "low"
    public var watchEffort = "low"
    public var chatEffort = "low"
    public var notesEffort = "low"
    public var summaryEffort = "medium"
    public var urgentTimeout = 25.0
    public var watchTimeout = 25.0
    public var chatTimeout = 60.0
    public var notesTimeout = 90.0
    public var summaryTimeout = 300.0
    public var callContextCharacters = 5_000
    public var watchContextLines = 8
    /// Prompts the user has changed, by `PromptKind`. The others follow the app's defaults.
    public var prompts = [String: String]()
    public var openInBrowser = true
    public var browserWaitSeconds = 20.0
    public var lateJoinMinutes = 20.0
    public var soundCheckMinutes = 3.0
    public var awakeHours = 2.0
    /// Silence that ends a phrase.
    public var pauseSeconds = 0.45
    public var maxPhraseSeconds = 10.0
    public var minSpeechSeconds = 0.24
    /// Sound level below which nothing counts as speech.
    public var quietestSpeech = 0.0025
    /// Words after or before the name that show someone is addressing the user.
    public var wordsAfter = ["ơi", "à", "ạ", "này", "nhé", "nha", "đâu", "nghĩ", "thấy", "giúp", "sao", "ý", "nghe", "bật", "please", "can", "could", "what", "how"]
    public var wordsAfterInQuestion = ["cho", "xem", "trình", "báo", "cập", "chia", "nói", "trả", "phát", "có", "còn", "đang", "làm", "lên", "mở", "thì", "check", "update", "share", "confirm", "do", "are"]
    public var wordsBefore = ["mời", "nhờ", "hỏi", "gọi", "hey", "hi", "hello", "alo", "thế", "vậy", "còn", "để"]
    public var wordsNotAfter = ["bên", "trang", "kia", "nào", "đã", "vừa", "gửi", "hôm", "bảo"]

    public init() {}

    // Missing keys fall back to defaults, so older config files keep loading.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T {
            try c.decodeIfPresent(T.self, forKey: key) ?? fallback
        }
        let d = Config()
        names = try get(.names, d.names)
        soundAlikes = try get(.soundAlikes, d.soundAlikes)
        teams = try get(.teams, d.teams)
        watchFor = try get(.watchFor, d.watchFor)
        watchGapSeconds = try get(.watchGapSeconds, d.watchGapSeconds)
        autoReply = try get(.autoReply, d.autoReply)
        autoReplyTo = try get(.autoReplyTo, d.autoReplyTo)
        replyAfterAlarmSeconds = try get(.replyAfterAlarmSeconds, d.replyAfterAlarmSeconds)
        maxReplyWords = try get(.maxReplyWords, d.maxReplyWords)
        safeReply = try get(.safeReply, d.safeReply)
        riskyPhrases = try get(.riskyPhrases, d.riskyPhrases)
        replyExamples = try get(.replyExamples, d.replyExamples)
        setting = try get(.setting, d.setting)
        alarm = try get(.alarm, d.alarm)
        alarmAfterSeconds = try get(.alarmAfterSeconds, d.alarmAfterSeconds)
        alarmSound = try get(.alarmSound, d.alarmSound)
        alarmVolume = try get(.alarmVolume, d.alarmVolume)
        alarmThroughSpeakers = try get(.alarmThroughSpeakers, d.alarmThroughSpeakers)
        alarmNeedsButton = try get(.alarmNeedsButton, d.alarmNeedsButton)
        alarmMaxMinutes = try get(.alarmMaxMinutes, d.alarmMaxMinutes)
        sameNameHint = try get(.sameNameHint, d.sameNameHint)
        autoStart = try get(.autoStart, d.autoStart)
        muteOnStart = try get(.muteOnStart, d.muteOnStart)
        unmuteWhenCalled = try get(.unmuteWhenCalled, d.unmuteWhenCalled)
        playSound = try get(.playSound, d.playSound)
        useAPI = try get(.useAPI, d.useAPI)
        apiBaseURL = try get(.apiBaseURL, d.apiBaseURL)
        apiKey = try get(.apiKey, d.apiKey)
        apiModel = try get(.apiModel, d.apiModel)
        apiExtra = try get(.apiExtra, d.apiExtra)
        aiCall = try get(.aiCall, d.aiCall)
        aiWatch = try get(.aiWatch, d.aiWatch)
        aiChat = try get(.aiChat, d.aiChat)
        aiNotes = try get(.aiNotes, d.aiNotes)
        aiSummary = try get(.aiSummary, d.aiSummary)
        urgentModel = try get(.urgentModel, d.urgentModel)
        notesModel = try get(.notesModel, d.notesModel)
        summaryModel = try get(.summaryModel, d.summaryModel)
        notesIntervalSeconds = try get(.notesIntervalSeconds, d.notesIntervalSeconds)
        meetings = try get(.meetings, d.meetings)
        joinEarlyMinutes = try get(.joinEarlyMinutes, d.joinEarlyMinutes)
        outputFolder = try get(.outputFolder, d.outputFolder)
        targetBundlePrefixes = try get(.targetBundlePrefixes, d.targetBundlePrefixes)
        autoReplyNeedsIdle = try get(.autoReplyNeedsIdle, d.autoReplyNeedsIdle)
        testMessage = try get(.testMessage, d.testMessage)
        alertBeforeCheck = try get(.alertBeforeCheck, d.alertBeforeCheck)
        unmuteOnMention = try get(.unmuteOnMention, d.unmuteOnMention)
        callFollowUpSeconds = try get(.callFollowUpSeconds, d.callFollowUpSeconds)
        wrongCallCloseSeconds = try get(.wrongCallCloseSeconds, d.wrongCallCloseSeconds)
        noticeRepeatSeconds = try get(.noticeRepeatSeconds, d.noticeRepeatSeconds)
        maxNotices = try get(.maxNotices, d.maxNotices)
        playNoticeSound = try get(.playNoticeSound, playSound)
        callSound = try get(.callSound, d.callSound)
        callSoundRepeats = try get(.callSoundRepeats, d.callSoundRepeats)
        noticeSound = try get(.noticeSound, d.noticeSound)
        autoStartAfterSeconds = try get(.autoStartAfterSeconds, d.autoStartAfterSeconds)
        endAfterSilenceSeconds = try get(.endAfterSilenceSeconds, d.endAfterSilenceSeconds)
        endAfterQuitSeconds = try get(.endAfterQuitSeconds, d.endAfterQuitSeconds)
        firstWordsWaitMinutes = try get(.firstWordsWaitMinutes, d.firstWordsWaitMinutes)
        watchModel = try get(.watchModel, d.watchModel)
        chatModel = try get(.chatModel, d.chatModel)
        urgentEffort = try get(.urgentEffort, d.urgentEffort)
        watchEffort = try get(.watchEffort, d.watchEffort)
        chatEffort = try get(.chatEffort, d.chatEffort)
        notesEffort = try get(.notesEffort, d.notesEffort)
        summaryEffort = try get(.summaryEffort, d.summaryEffort)
        urgentTimeout = try get(.urgentTimeout, d.urgentTimeout)
        watchTimeout = try get(.watchTimeout, d.watchTimeout)
        chatTimeout = try get(.chatTimeout, d.chatTimeout)
        notesTimeout = try get(.notesTimeout, d.notesTimeout)
        summaryTimeout = try get(.summaryTimeout, d.summaryTimeout)
        callContextCharacters = try get(.callContextCharacters, d.callContextCharacters)
        watchContextLines = try get(.watchContextLines, d.watchContextLines)
        prompts = try get(.prompts, d.prompts)
        openInBrowser = try get(.openInBrowser, d.openInBrowser)
        browserWaitSeconds = try get(.browserWaitSeconds, d.browserWaitSeconds)
        lateJoinMinutes = try get(.lateJoinMinutes, d.lateJoinMinutes)
        soundCheckMinutes = try get(.soundCheckMinutes, d.soundCheckMinutes)
        awakeHours = try get(.awakeHours, d.awakeHours)
        pauseSeconds = try get(.pauseSeconds, d.pauseSeconds)
        maxPhraseSeconds = try get(.maxPhraseSeconds, d.maxPhraseSeconds)
        minSpeechSeconds = try get(.minSpeechSeconds, d.minSpeechSeconds)
        quietestSpeech = try get(.quietestSpeech, d.quietestSpeech)
        wordsAfter = try get(.wordsAfter, d.wordsAfter)
        wordsAfterInQuestion = try get(.wordsAfterInQuestion, d.wordsAfterInQuestion)
        wordsBefore = try get(.wordsBefore, d.wordsBefore)
        wordsNotAfter = try get(.wordsNotAfter, d.wordsNotAfter)
    }

    /// The defaults for how the app behaves, keeping what the user told it about themselves and their meetings.
    public var withDefaultBehavior: Config {
        var c = Config()
        (c.names, c.soundAlikes, c.teams, c.sameNameHint, c.watchFor) = (names, soundAlikes, teams, sameNameHint, watchFor)
        (c.autoReply, c.autoReplyTo, c.meetings, c.outputFolder) = (autoReply, autoReplyTo, meetings, outputFolder)
        c.replyExamples = replyExamples
        (c.useAPI, c.apiBaseURL, c.apiKey, c.apiModel, c.apiExtra) = (useAPI, apiBaseURL, apiKey, apiModel, apiExtra)
        return c
    }

    public var enabledAIFeatureCount: Int {
        [aiCall, aiWatch, aiChat, aiNotes, aiSummary].filter { $0 }.count
    }

    public var outputURL: URL { URL(fileURLWithPath: (outputFolder as NSString).expandingTildeInPath) }

    public static var supportURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AI Meeting")
    }
    public static var fileURL: URL { supportURL.appendingPathComponent("config.json") }
    public static var modelURL: URL {
        let relative = "models/gipformer1.5-68M-rnnt"
        let required = ["encoder.onnx", "decoder.onnx", "joiner.onnx", "tokens.txt"]
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent(relative),
           required.allSatisfy({ FileManager.default.fileExists(atPath: bundled.appendingPathComponent($0).path) }) {
            return bundled
        }
        return supportURL.appendingPathComponent(relative)
    }

    public static func load() throws -> Config {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return Config() }
        return try JSONDecoder().decode(Config.self, from: Data(contentsOf: fileURL))
    }

    public func save() throws {
        try FileManager.default.createDirectory(at: Self.supportURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: Self.fileURL, options: .atomic)
        // Meeting passcodes and the API key are in here.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.fileURL.path)
    }
}

public struct AppError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

enum Tools {
    static let searchPath = ["\(NSHomeDirectory())/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]

    /// Apps opened from Finder do not inherit the shell PATH, so look in the usual places.
    static func find(_ name: String) throws -> String {
        for dir in searchPath where FileManager.default.isExecutableFile(atPath: "\(dir)/\(name)") {
            return "\(dir)/\(name)"
        }
        throw AppError("Không tìm thấy lệnh \(name). Hãy chạy lại scripts/setup.sh.")
    }

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath.joined(separator: ":")
        return env
    }
}
