import Foundation

public enum MeetingExport: String, CaseIterable {
    case notes = "Ghi chú"
    case transcript = "Bản ghi lời nói"
    case summary = "Tóm tắt"
    case combined = "Gộp các phần đã có"

    private var filename: String {
        switch self {
        case .notes: "notes.md"
        case .transcript: "transcript.md"
        case .summary: "summary.md"
        case .combined: "meeting.md"
        }
    }

    public func suggestedName(in folder: URL) -> String {
        folder.lastPathComponent + " - " + filename
    }

    public func content(in folder: URL) throws -> String {
        var sections = [String]()
        for kind in Self.allCases where kind != .combined && (self == .combined || self == kind) {
            let file = folder.appendingPathComponent(kind.filename)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if kind == .transcript && trimmed.hasPrefix("# Bản ghi ") && !trimmed.contains("\n") { continue }
            if self != .combined { return text }
            sections.append("## \(kind.rawValue)\n\n\(trimmed)")
        }
        guard !sections.isEmpty else { throw AppError("Buổi họp này chưa có nội dung đã chọn để xuất.") }
        return "# \(folder.lastPathComponent)\n\n" + sections.joined(separator: "\n\n") + "\n"
    }

    public static func save(_ text: String, to destination: URL, source: URL) throws {
        let target = destination.resolvingSymlinksInPath().standardizedFileURL
        let folder = source.resolvingSymlinksInPath().standardizedFileURL
        if target.deletingLastPathComponent().path.caseInsensitiveCompare(folder.path) == .orderedSame,
           ["notes.md", "transcript.md", "summary.md", "calls.md", "alerts.md"].contains(target.lastPathComponent.lowercased()) {
            throw AppError("Hãy chọn tên khác để giữ nguyên tệp gốc.")
        }
        try text.write(to: destination, atomically: true, encoding: .utf8)
    }
}
