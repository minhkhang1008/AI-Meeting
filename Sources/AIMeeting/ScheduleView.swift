import MeetingCore
import SwiftUI

struct ScheduleView: View {
    @ObservedObject var engine: MeetingEngine
    let scheduler: MeetingScheduler

    @State private var editing: UUID?
    @State private var title = ""
    @State private var invitation = ""
    @State private var start = Self.nextHour()
    @State private var weekdays: Set<Int> = []

    // Monday first, in Calendar's numbering.
    private static let days = [(2, "T2"), (3, "T3"), (4, "T4"), (5, "T5"), (6, "T6"), (7, "T7"), (1, "CN")]
    private var link: ZoomLink? { ZoomLink(invitation) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(engine.config.meetings) { row($0) }
                if !engine.config.meetings.isEmpty { Divider() }
                form
                Divider()
                Text("Để vào họp không cần bấm gì, hãy bật trong cài đặt Zoom: tự nối âm thanh máy tính, tắt micrô khi vào họp và tắt video khi vào họp. Máy phải đang mở và AI Meeting phải đang chạy.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ meeting: ScheduledMeeting) -> some View {
        HStack {
            Toggle("", isOn: Binding(
                get: { meeting.enabled },
                set: { on in update(meeting.id) { $0.enabled = on } }
            )).labelsHidden().accessibilityLabel("Tự vào \(meeting.title)")
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.title).font(.headline)
                Text(when(meeting)).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Vào ngay") { scheduler.join(meeting) }.disabled(engine.phase != .idle)
            Button { load(meeting) } label: { Image(systemName: "pencil") }.help("Sửa").accessibilityLabel("Sửa")
            Button { engine.config.meetings.removeAll { $0.id == meeting.id }; if editing == meeting.id { clear() } } label: { Image(systemName: "trash") }
                .help("Xóa").accessibilityLabel("Xóa")
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editing == nil ? "Thêm cuộc họp" : "Sửa cuộc họp").font(.headline)
            TextField("Tên cuộc họp", text: $title)
            TextField("Dán link Zoom hoặc cả thư mời", text: $invitation, axis: .vertical).lineLimit(1...4)
            if !invitation.isEmpty {
                if let link {
                    Text("ID \(link.number), \(link.passcode == nil ? "không thấy mật mã" : "đã có mật mã")").font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("Không tìm thấy ID cuộc họp Zoom. Link dạng zoom.us/my/... không tự vào được, hãy dùng link có số ID.").font(.callout).foregroundStyle(.orange)
                }
            }
            DatePicker(weekdays.isEmpty ? "Bắt đầu" : "Từ ngày, lúc", selection: $start)
            HStack(spacing: 4) {
                Text("Lặp lại")
                ForEach(Self.days, id: \.0) { day, name in
                    Toggle(name, isOn: Binding(
                        get: { weekdays.contains(day) },
                        set: { if $0 { weekdays.insert(day) } else { weekdays.remove(day) } }
                    )).toggleStyle(.button)
                }
            }
            HStack {
                Button(editing == nil ? "Thêm" : "Lưu", action: save).buttonStyle(.borderedProminent)
                    .disabled(link == nil || (weekdays.isEmpty && start < Date()))
                if editing != nil { Button("Hủy", action: clear) }
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func when(_ meeting: ScheduledMeeting) -> String {
        guard meeting.enabled else { return "Đang tắt" }
        guard let next = meeting.next(after: Date()) else { return "Đã qua" }
        let date = next.formatted(.dateTime.weekday(.wide).day().month().hour().minute().locale(Locale(identifier: "vi_VN")))
        return meeting.weekdays.isEmpty ? date : "\(date), lặp hằng tuần"
    }

    private func save() {
        guard var link else { return }
        if let old = engine.config.meetings.first(where: { $0.id == editing })?.link, old.number == link.number { link.host = old.host }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        // The picker keeps hidden seconds, which would make the join late.
        let minute = Calendar.current.dateInterval(of: .minute, for: start)?.start ?? start
        var meeting = ScheduledMeeting(title: name.isEmpty ? "Họp Zoom \(link.number)" : name, link: link, start: minute, weekdays: weekdays)
        if let editing {
            meeting.id = editing
            update(editing) { $0 = meeting }
        } else {
            engine.config.meetings.append(meeting)
        }
        clear()
    }

    private func load(_ meeting: ScheduledMeeting) {
        (editing, title, start, weekdays) = (meeting.id, meeting.title, meeting.start, meeting.weekdays)
        invitation = "ID: \(meeting.link.number)" + (meeting.link.passcode.map { "\nPasscode: \($0)" } ?? "")
    }

    private func clear() { (editing, title, invitation, start, weekdays) = (nil, "", "", Self.nextHour(), []) }

    private func update(_ id: UUID, _ change: (inout ScheduledMeeting) -> Void) {
        if let i = engine.config.meetings.firstIndex(where: { $0.id == id }) { change(&engine.config.meetings[i]) }
    }

    private static func nextHour() -> Date {
        Calendar.current.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date()
    }
}
