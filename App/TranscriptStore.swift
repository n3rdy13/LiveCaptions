import Foundation

/// Saves each captioning session as a plain text file in the app's Documents folder
/// (visible in the Files app under On My iPhone > Live Captions).
final class TranscriptStore: ObservableObject {
    static let shared = TranscriptStore()

    @Published private(set) var files: [URL] = []

    private let folder: URL
    private var currentURL: URL?
    private var lineCount = 0

    private let nameFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f
    }()

    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        folder = documents.appendingPathComponent("Transcripts", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        refresh()
    }

    func beginSession() {
        let now = Date()
        let url = folder.appendingPathComponent("Captions \(nameFormatter.string(from: now)).txt")
        let header = "Live Captions transcript, \(DateFormatter.localizedString(from: now, dateStyle: .medium, timeStyle: .short))\n\n"
        try? Data(header.utf8).write(to: url)
        currentURL = url
        lineCount = 0
        refresh()
    }

    func append(_ text: String) {
        guard let url = currentURL else { return }
        let line = "[\(timeFormatter.string(from: Date()))] \(text)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        }
        lineCount += 1
    }

    func endSession() {
        if let url = currentURL, lineCount == 0 {
            try? FileManager.default.removeItem(at: url)
        }
        currentURL = nil
        refresh()
    }

    func delete(_ url: URL) {
        guard url != currentURL else { return }
        try? FileManager.default.removeItem(at: url)
        refresh()
    }

    func refresh() {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        files = items.filter { $0.pathExtension == "txt" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
