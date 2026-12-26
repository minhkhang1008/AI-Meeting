import AppKit
import ApplicationServices

/// Sends a private message in the Zoom meeting chat by operating Zoom's own window, because Zoom has no API for this.
/// It types nothing until Zoom shows the chosen person as the recipient, and checks again just before sending,
/// so a surprise in Zoom's layout means no message rather than a message to everyone.
@MainActor
public enum ZoomChat {
    public static var isAllowed: Bool { AXIsProcessTrusted() }

    public static func askForPermission() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    public static func send(_ message: String, to person: String) async throws {
        let person = person.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !person.isEmpty else { throw AppError("Chưa chọn người nhận.") }
        guard isAllowed else {
            throw AppError("AI Meeting chưa có quyền Trợ năng (Cài đặt hệ thống > Quyền riêng tư & Bảo mật > Trợ năng).")
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "us.zoom.xos").first else { throw AppError("Zoom chưa mở.") }
        let zoom = AXUIElementCreateApplication(app.processIdentifier)
        do { try await send(message, to: person, zoom: zoom, app: app) } catch {
            saveLayout(of: zoom)
            throw error
        }
    }

    private static func send(_ message: String, to person: String, zoom: AXUIElement, app: NSRunningApplication) async throws {
        zoom.set("AXManualAccessibility", true as CFBoolean) // Makes embedded web views list their controls.
        // Keystrokes only reach the front window.
        app.activate()
        try await pause(0.4)
        if composer(in: zoom) == nil {
            key(4, [.maskCommand, .maskShift]) // Cmd+Shift+H shows the chat panel.
            _ = try await wait(3) { composer(in: zoom) }
        }
        guard let box = composer(in: zoom) else { throw AppError("Không tìm thấy khung chat của Zoom.") }
        guard (box.input.text(kAXValueAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppError("Khung chat Zoom đang có tin viết dở.")
        }

        if !names(box.recipient, person) {
            box.recipient.press()
            // Participants appear in a list or menu. Two people with one name cannot be told apart, so stop there.
            let found: [AXUIElement]? = try await wait(3) {
                let options = choices(named: person, in: zoom, except: box.recipient)
                return options.isEmpty ? nil : options
            }
            guard let found else { key(53); throw AppError("Không thấy “\(person)” trong danh sách người nhận của Zoom.") }
            guard found.count == 1 else { key(53); throw AppError("Có \(found.count) người tên “\(person)” trong Zoom.") }
            found[0].press()
            try await pause(0.5)
        }
        guard let ready = try await wait(2, { composer(in: zoom).flatMap { names($0.recipient, person) ? $0 : nil } }) else {
            throw AppError("Zoom chưa chuyển người nhận sang “\(person)”.")
        }

        ready.input.set(kAXFocusedAttribute, true as CFBoolean)
        ready.input.set(kAXValueAttribute, message as CFString)
        try await pause(0.3)
        if ready.input.text(kAXValueAttribute)?.contains(message) != true { type(message); try await pause(0.4) }
        guard let last = composer(in: zoom), names(last.recipient, person), last.input.text(kAXValueAttribute)?.contains(message) == true,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
            throw AppError("Không chắc tin nhắn sẽ tới đúng người nên đã dừng, chưa gửi. Nội dung có thể còn trong khung chat.")
        }
        key(36) // Return
        let sent: Bool? = try await wait(3) { composer(in: zoom)?.input.text(kAXValueAttribute)?.contains(message) == true ? nil : true }
        if sent == nil { throw AppError("Đã nhập tin nhưng Zoom chưa gửi.") }
    }

    // MARK: Finding things in Zoom's window

    /// The message box and the control right above it that says who gets the message.
    private static func composer(in zoom: AXUIElement) -> (input: AXUIElement, recipient: AXUIElement)? {
        for window in zoom.children(kAXWindowsAttribute) {
            let all = window.descendants()
            for input in all where [kAXTextAreaRole, kAXTextFieldRole].contains(input.role) {
                guard let area = input.frame else { continue }
                let near = all.filter { item in
                    guard [kAXPopUpButtonRole, kAXMenuButtonRole, kAXButtonRole].contains(item.role), let f = item.frame else { return false }
                    return f.midY < area.midY && area.minY - f.maxY < 70 && f.midX > area.minX - 60 && f.midX < area.maxX + 60 && !item.label.isEmpty
                }
                // Zoom calls the group "Everyone"; after a choice the control carries the person's name.
                let marked = near.filter { item in
                    let label = plain(item.label)
                    return ["everyone", "mọi người", "tất cả", "send to", "gửi đến", "gửi tới", "recipient", "người nhận", "direct message"].contains(where: label.contains)
                }
                let popups = near.filter { $0.role != kAXButtonRole }
                if let recipient = marked.first ?? (popups.count == 1 ? popups[0] : nil) { return (input, recipient) }
            }
        }
        return nil
    }

    private static func choices(named person: String, in zoom: AXUIElement, except recipient: AXUIElement) -> [AXUIElement] {
        let wanted = plain(person)
        let roots = zoom.children(kAXWindowsAttribute) + zoom.children(kAXChildrenAttribute)
        var found: [AXUIElement] = [], places: [CGRect] = []
        for item in roots.flatMap({ $0.descendants() }) {
            guard [kAXMenuItemRole, kAXRowRole, kAXCellRole, kAXButtonRole, kAXStaticTextRole].contains(item.role), !CFEqual(item, recipient),
                  item.labels.contains(where: { plain($0) == wanted }), let frame = item.frame, frame.height > 0 else { continue }
            // A row, its cell and its text are the same person.
            if places.contains(where: { abs($0.midY - frame.midY) < 6 }) { continue }
            found.append(item)
            places.append(frame)
        }
        return found
    }

    /// The control must carry exactly this name, allowing for words such as "To:" and "(Direct Message)" around it.
    private static func names(_ recipient: AXUIElement, _ person: String) -> Bool {
        recipient.labels.contains { isRecipient($0, person) }
    }

    nonisolated public static func isRecipient(_ label: String, _ person: String) -> Bool {
        var text = plain(label)
        for extra in ["(direct message)", "direct message", "(tin nhắn trực tiếp)", "tin nhắn trực tiếp", "send to", "gửi đến", "gửi tới", "to:", "đến:", "tới:", ":", ","] {
            text = text.replacingOccurrences(of: extra, with: " ")
        }
        return text.split(separator: " ").joined(separator: " ") == plain(person)
    }

    nonisolated private static func plain(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Input

    private static func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func type(_ text: String) {
        for character in text {
            let units = Array(String(character).utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    private static func pause(_ seconds: Double) async throws { try await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    private static func wait<T>(_ seconds: Double, _ check: () -> T?) async throws -> T? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let value = check() { return value }
            try await pause(0.25)
        }
        return check()
    }

    /// Control types and labels of Zoom's windows, to repair this code when Zoom changes. Stays on this Mac.
    private static func saveLayout(of zoom: AXUIElement) {
        let text = zoom.children(kAXWindowsAttribute).map { window in
            "== window\n" + window.descendants().map { "\($0.role) \($0.frame.map { "\($0)" } ?? "") \($0.labels.map { String($0.prefix(60)) })" }.joined(separator: "\n")
        }.joined(separator: "\n")
        try? text.write(to: Config.supportURL.appendingPathComponent("zoom-chat-layout.txt"), atomically: true, encoding: .utf8)
    }
}

private extension AXUIElement {
    func value(_ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &result) == .success ? result : nil
    }
    func text(_ name: String) -> String? { value(name) as? String }
    func set(_ name: String, _ new: CFTypeRef) { AXUIElementSetAttributeValue(self, name as CFString, new) }
    func children(_ name: String) -> [AXUIElement] { value(name) as? [AXUIElement] ?? [] }
    var role: String { text(kAXRoleAttribute) ?? "" }
    var labels: [String] {
        [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { text($0) }.filter { !$0.isEmpty }
    }
    var label: String { labels.joined(separator: " ") }

    var frame: CGRect? {
        guard let p = value(kAXPositionAttribute), let s = value(kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &origin)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    func descendants(limit: Int = 3000) -> [AXUIElement] {
        var all = [self], i = 0
        while i < all.count, all.count < limit { all += all[i].children(kAXChildrenAttribute); i += 1 }
        return all
    }

    func press() {
        if AXUIElementPerformAction(self, kAXPressAction as CFString) == .success { return }
        guard let frame else { return }
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: frame.midX, y: frame.midY), mouseButton: .left)?.post(tap: .cghidEventTap)
        }
    }
}
