import AppKit
import MeetingCore
import SwiftUI
import UserNotifications

@main
struct AIMeetingApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("AI Meeting", id: "main") {
            MainView(engine: delegate.engine, scheduler: delegate.scheduler)
        }
        .defaultSize(width: 940, height: 620)

        MenuBarExtra {
            MenuContent(engine: delegate.engine, scheduler: delegate.scheduler)
        } label: {
            MenuIcon(engine: delegate.engine)
        }

        Settings { SettingsView(engine: delegate.engine) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let engine: MeetingEngine
    private(set) lazy var scheduler = MeetingScheduler(engine: engine)
    private var alertPanel: AlertPanel?
    private let alarm = Alarm()

    override init() {
        do {
            engine = MeetingEngine(config: try Config.load())
        } catch {
            // Do not save over a file the user may want to repair.
            engine = MeetingEngine(config: Config(), savesConfig: false)
            engine.problem = "File cài đặt bị lỗi nên đang dùng mặc định: \(error.localizedDescription)"
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        alertPanel = AlertPanel(engine: engine)
        engine.onCalled = { [weak self] _ in
            self?.alertPanel?.show()
            if let config = self?.engine.config, config.playSound { Self.chime(config) }
        }
        engine.onNotice = { [weak self] _ in
            self?.alertPanel?.show()
            if let config = self?.engine.config, config.playNoticeSound { NSSound(named: config.noticeSound)?.play() }
        }
        engine.onAlarm = { [weak self] on in
            guard let self else { return }
            guard on else { return self.alarm.stop() }
            self.alertPanel?.show()
            do { try self.alarm.start(self.engine.config) } catch { self.engine.problem = error.localizedDescription }
        }
        engine.watchZoom()
        scheduler.onAttention = { [weak self] message in
            if let config = self?.engine.config { Self.chime(config) }
            Self.notify(message)
        }
        scheduler.start()
        if CommandLine.arguments.contains("--demo") { Task { await engine.runDemo() } }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard engine.phase == .running else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Cuộc họp vẫn đang được theo dõi"
        alert.informativeText = engine.config.aiSummary
            ? "Tóm tắt thường mất chưa đến một phút. Nếu thoát ngay, bản ghi vẫn được giữ lại nhưng không có tóm tắt."
            : "Nếu thoát ngay, bản ghi vẫn được giữ lại trong thư mục buổi họp."
        alert.addButton(withTitle: engine.config.aiSummary ? "Tóm tắt rồi thoát" : "Kết thúc rồi thoát")
        alert.addButton(withTitle: "Thoát ngay")
        alert.addButton(withTitle: "Hủy")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task {
                await engine.finish()
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        case .alertSecondButtonReturn: return .terminateNow
        default: return .terminateCancel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        alarm.stop() // Also puts the volume back.
        engine.shutDown()
    }

    private static func notify(_ message: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return } // The main window shows the same message.
            let content = UNMutableNotificationContent()
            content.title = "AI Meeting"
            content.body = message
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    private static func chime(_ config: Config) {
        for i in 0..<max(1, config.callSoundRepeats) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7 * Double(i)) {
                (NSSound(named: config.callSound)?.copy() as? NSSound)?.play()
            }
        }
    }
}

struct MenuIcon: View {
    @ObservedObject var engine: MeetingEngine
    var body: some View {
        Image(systemName: engine.call != nil || !engine.notices.isEmpty ? "bell.badge.fill" : engine.phase == .idle ? "ear" : "ear.fill")
            .accessibilityLabel("AI Meeting")
    }
}

struct MenuContent: View {
    @ObservedObject var engine: MeetingEngine
    let scheduler: MeetingScheduler
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(engine.statusText)
        if let next = scheduler.next {
            Text("Tiếp theo: \(next.meeting.title), \(next.date.formatted(date: .abbreviated, time: .shortened))")
        }
        Divider()
        MeetingButton(engine: engine)
        if engine.phase == .running {
            Button(engine.muted ? "Mở tiếng Zoom" : "Tắt tiếng Zoom") { engine.setMuted(!engine.muted) }
        }
        Menu("Tính năng AI") {
            Toggle("Trả lời khi có người gọi", isOn: $engine.config.aiCall)
            Toggle("Canh các điều cần báo", isOn: $engine.config.aiWatch)
            Toggle("Hỏi AI", isOn: $engine.config.aiChat)
            Toggle("Ghi chú trong lúc họp", isOn: $engine.config.aiNotes)
            Toggle("Tóm tắt sau buổi họp", isOn: $engine.config.aiSummary)
        }
        Divider()
        Button("Mở cửa sổ") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        SettingsLink { Text("Cài đặt...") }
        Button("Thoát AI Meeting") { NSApp.terminate(nil) }
    }
}

struct MeetingButton: View {
    @ObservedObject var engine: MeetingEngine
    var body: some View {
        if engine.phase == .running || engine.phase == .finishing {
            Button(engine.config.aiSummary ? "Kết thúc và tóm tắt" : "Kết thúc theo dõi") { Task { await engine.finish() } }.disabled(engine.phase != .running)
        } else {
            Button("Bắt đầu theo dõi") { Task { await engine.start() } }.disabled(engine.phase != .idle)
        }
    }
}

extension MeetingEngine {
    var statusText: String {
        switch phase {
        case .idle: config.autoStart ? "Đang chờ cuộc họp Zoom" : "Chưa theo dõi"
        case .starting: "Đang khởi động"
        case .running: hearsAudio ? "Đang theo dõi" : "Đang theo dõi, chưa nghe thấy tiếng"
        case .finishing: config.aiSummary ? "Đang tóm tắt" : "Đang kết thúc"
        }
    }
}
