import MeetingCore
import SwiftUI
import UniformTypeIdentifiers

struct ExportMenu: View {
    @ObservedObject var engine: MeetingEngine

    var body: some View {
        Menu {
            if let folder = engine.folder {
                ForEach(MeetingExport.allCases, id: \.self) { kind in
                    Button(kind.rawValue) { export(kind, folder: folder) }
                }
                Divider()
            }
            Menu("Buổi họp khác") {
                ForEach(MeetingExport.allCases, id: \.self) { kind in
                    Button(kind.rawValue) {
                        let open = NSOpenPanel()
                        open.message = "Chọn thư mục của một buổi họp"
                        open.directoryURL = engine.config.outputURL
                        open.canChooseDirectories = true
                        open.canChooseFiles = false
                        if open.runModal() == .OK, let folder = open.url { export(kind, folder: folder) }
                    }
                }
            }
        } label: {
            Label("Xuất", systemImage: "square.and.arrow.up")
        }
        .fixedSize()
    }

    private func export(_ kind: MeetingExport, folder: URL) {
        do {
            let snapshot = try kind.content(in: folder)
            let panel = NSSavePanel()
            panel.nameFieldStringValue = kind.suggestedName(in: folder)
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try MeetingExport.save(snapshot, to: url, source: folder)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
