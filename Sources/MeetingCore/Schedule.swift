import AppKit
import Combine
import Foundation

public struct ScheduledMeeting: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var title: String
    public var link: ZoomLink
    /// The only occurrence, or the first possible one when `weekdays` is set.
    public var start: Date
    /// Calendar weekdays (1 = Sunday). Empty means the meeting happens once.
    public var weekdays: Set<Int> = []
    public var enabled = true
    /// The occurrence already handled, so a restart does not join it twice.
    public var lastJoined: Date?

    public init(title: String, link: ZoomLink, start: Date, weekdays: Set<Int> = []) {
        self.title = title
        self.link = link
        self.start = start
        self.weekdays = weekdays
    }

    /// The occurrence to join now. It stays due for a while in case the Mac was asleep at the start time.
    public func due(at now: Date, early: TimeInterval = 0, grace: TimeInterval = 20 * 60, calendar: Calendar = .current) -> Date? {
        guard enabled else { return nil }
        return occurrences(days: -1...1, around: now, calendar: calendar).first {
            $0 != lastJoined && $0.addingTimeInterval(-early) <= now && now < $0.addingTimeInterval(grace)
        }
    }

    public func next(after now: Date, calendar: Calendar = .current) -> Date? {
        guard enabled else { return nil }
        return occurrences(days: 0...7, around: now, calendar: calendar).first { $0 > now && $0 != lastJoined }
    }

    private func occurrences(days: ClosedRange<Int>, around now: Date, calendar: Calendar) -> [Date] {
        guard !weekdays.isEmpty else { return [start] }
        let time = calendar.dateComponents([.hour, .minute], from: start)
        return days.compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: now), weekdays.contains(calendar.component(.weekday, from: day)),
                  let date = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day), date >= start else { return nil }
            return date
        }
    }
}

public struct ZoomLink: Codable, Equatable {
    public var host: String
    public var number: String
    public var passcode: String?

    /// Accepts a join link or a whole pasted invitation, in English or Vietnamese.
    public init?(_ text: String) {
        func find(_ pattern: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[range])
        }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let links = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url) ?? []
        let spoken = find(#"(?:passcode|password|mật mã|mật khẩu)\s*:\s*(\S+)"#)

        for url in links {
            guard let host = url.host?.lowercased(), Self.isZoom(host) else { continue }
            let parts = url.pathComponents
            guard let i = parts.firstIndex(where: { ["j", "w"].contains($0) }), i + 1 < parts.count,
                  Self.isNumber(parts[i + 1]) else { continue }
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            self.host = host
            number = parts[i + 1]
            passcode = query?.first { $0.name == "pwd" }?.value ?? spoken
            return
        }
        guard let id = find(#"(?:meeting id|id cuộc họp|id)\s*:?\s*(\d[\d \-]{7,14}\d)"#)?.filter(\.isNumber), Self.isNumber(id) else { return nil }
        host = "zoom.us"
        number = id
        passcode = spoken
    }

    /// The ordinary link, which goes through the browser. Nil when only a typed passcode is known: a web link needs
    /// Zoom's long code instead, and typed passcodes have at most 10 characters.
    public var webURL: URL? {
        if let passcode, passcode.count <= 10 { return nil }
        var c = URLComponents()
        c.scheme = "https"
        c.host = host
        c.path = "/j/\(number)"
        if let passcode { c.queryItems = [URLQueryItem(name: "pwd", value: passcode)] }
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }

    /// Opens the Zoom app directly, without the browser page that asks for a click.
    public var url: URL {
        var c = URLComponents()
        c.scheme = "zoommtg"
        c.host = host
        c.path = "/join"
        c.queryItems = [URLQueryItem(name: "action", value: "join"), URLQueryItem(name: "confno", value: number)]
        if let passcode { c.queryItems?.append(URLQueryItem(name: "pwd", value: passcode)) }
        // URLComponents leaves "+" alone, but many readers take it for a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }

    private static func isZoom(_ host: String) -> Bool {
        ["zoom.us", "zoom.com", "zoomgov.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
    private static func isNumber(_ text: String) -> Bool { (9...12).contains(text.count) && text.allSatisfy { $0.isASCII && $0.isNumber } }
}

/// Opens Zoom at the right time and starts following the meeting.
@MainActor
public final class MeetingScheduler: ObservableObject {
    /// Something the user should know even when the app window is hidden.
    public var onAttention: ((String) -> Void)?

    private let engine: MeetingEngine
    private let open: (ZoomLink) async throws -> Void
    private var timer: Timer?
    private var announcedWaits: Set<Date> = []
    private var soundCheck: (title: String, deadline: Date)?
    private var stayAwake: NSObjectProtocol?
    private var joining = false // Zoom is opening but the engine has not started yet.

    public init(engine: MeetingEngine, open: ((ZoomLink) async throws -> Void)? = nil) {
        self.engine = engine
        self.open = open ?? { try await Self.openInZoom($0, engine.config) }
    }

    public func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    public var next: (meeting: ScheduledMeeting, date: Date)? {
        engine.config.meetings.compactMap { m in m.next(after: Date()).map { (m, $0) } }.min { $0.1 < $1.1 }
    }

    public func tick(now: Date = Date()) {
        keepAwake(next.map { $0.date.timeIntervalSince(now) < engine.config.awakeHours * 3600 } ?? false)
        if let check = soundCheck, now >= check.deadline {
            soundCheck = nil
            if engine.phase == .running, !engine.hearsAudio {
                attention("Đã mở Zoom cho \(check.title) nhưng \(engine.config.soundCheckMinutes.formatted()) phút rồi chưa nghe thấy tiếng. Có thể bạn đang ở phòng chờ, hoặc Zoom đang hỏi cách nối âm thanh.")
            }
        }
        let early = Double(engine.config.joinEarlyMinutes) * 60
        for meeting in engine.config.meetings {
            guard let occurrence = meeting.due(at: now, early: early, grace: engine.config.lateJoinMinutes * 60) else { continue }
            if joining || engine.phase != .idle || engine.zoomIsPlaying {
                // Joining would pull the user out of the current meeting, so wait for it to end.
                if announcedWaits.insert(occurrence).inserted {
                    attention("Đến giờ \(meeting.title) nhưng cuộc họp trước chưa kết thúc. Ứng dụng sẽ vào khi cuộc họp đó xong, nếu chưa quá \(engine.config.lateJoinMinutes.formatted()) phút.")
                }
                continue
            }
            join(meeting, occurrence: occurrence)
            return
        }
    }

    public func join(_ meeting: ScheduledMeeting, occurrence: Date? = nil) {
        guard !joining else { return }
        joining = true
        if let i = engine.config.meetings.firstIndex(where: { $0.id == meeting.id }) {
            // Joining by hand shortly before the start also covers that occurrence.
            let upcoming = meeting.due(at: Date(), early: 30 * 60, grace: engine.config.lateJoinMinutes * 60)
            engine.config.meetings[i].lastJoined = occurrence ?? upcoming ?? meeting.lastJoined
        }
        soundCheck = (meeting.title, Date().addingTimeInterval(engine.config.soundCheckMinutes * 60))
        Task {
            defer { joining = false }
            do {
                try await open(meeting.link)
                await engine.start(title: meeting.title)
            } catch {
                soundCheck = nil
                attention("Không tự vào được \(meeting.title): \(error.localizedDescription)")
            }
        }
    }

    private func attention(_ message: String) {
        engine.problem = message
        onAttention?(message)
    }

    /// Only idle sleep can be prevented; closing the lid still puts the Mac to sleep.
    private func keepAwake(_ needed: Bool) {
        if needed, stayAwake == nil {
            stayAwake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiatedAllowingIdleSystemSleep], reason: "Sắp đến giờ họp")
        } else if !needed, let activity = stayAwake {
            ProcessInfo.processInfo.endActivity(activity)
            stayAwake = nil
        }
    }

    /// Zoom joins faster from the browser than from a direct link, so go that way first. The browser may stop to ask for
    /// a click that nobody is there to give, so open Zoom directly if it does not come forward in time.
    private static func openInZoom(_ link: ZoomLink, _ config: Config) async throws {
        guard config.openInBrowser, let web = link.webURL else { return try await openDirectly(link.url) }
        let isZoom = { (app: NSRunningApplication?) in app?.bundleIdentifier == "us.zoom.xos" }
        let wasRunning = NSWorkspace.shared.runningApplications.contains(where: isZoom)
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: "us.zoom.xos") != nil else { throw AppError("Máy chưa cài ứng dụng Zoom.") }
        guard NSWorkspace.shared.open(web) else { return try await openDirectly(link.url) }
        for _ in 0..<max(1, Int(config.browserWaitSeconds * 2)) {
            try await Task.sleep(nanoseconds: 500_000_000)
            if isZoom(NSWorkspace.shared.frontmostApplication) { return }
            if !wasRunning, NSWorkspace.shared.runningApplications.contains(where: isZoom) { return }
        }
        try await openDirectly(link.url)
    }

    private static func openDirectly(_ url: URL) async throws {
        guard let zoom = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "us.zoom.xos") else {
            throw AppError("Máy chưa cài ứng dụng Zoom.")
        }
        let options = NSWorkspace.OpenConfiguration()
        _ = try await NSWorkspace.shared.open([url], withApplicationAt: zoom, configuration: options)
    }
}
