import Foundation

/// Settings shared by the app and the broadcast extension.
enum SharedConfig {
    /// One of the App Group IDs in the signing profile. Don't invent a new one:
    /// it only works if the profile used in ESign includes it.
    static let appGroup = "group.065171d5292164e3.3"

    /// Audio is passed to the app as 16 kHz mono, which is what speech recognition wants.
    static let sampleRate: Double = 16_000

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    static var ringURL: URL? {
        containerURL?.appendingPathComponent("LiveCaptions-audio.ring")
    }

    static var logURL: URL {
        if let container = containerURL {
            return container.appendingPathComponent("LiveCaptions-log.txt")
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("LiveCaptions-log.txt")
    }
}

/// A small log file both processes write to, since there's no debugger on a sideloaded build.
enum SharedLog {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()

    static func write(_ source: String, _ message: String) {
        let line = "\(formatter.string(from: Date())) [\(source)] \(message)\n"
        let url = SharedConfig.logURL
        let data = Data(line.utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            let size = handle.offsetInFile
            try? handle.close()
            if size > 300_000, let all = try? Data(contentsOf: url) {
                try? all.suffix(150_000).write(to: url)
            }
        } else {
            try? data.write(to: url)
        }
    }

    static func read() -> String {
        (try? String(contentsOf: SharedConfig.logURL, encoding: .utf8)) ?? ""
    }

    static func clear() {
        try? Data().write(to: SharedConfig.logURL)
    }
}
