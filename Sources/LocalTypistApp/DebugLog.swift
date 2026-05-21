import Foundation

enum DebugLog {
    private static let queue = DispatchQueue(label: "LocalTypist.DebugLog")

    static var fileURL: URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("LocalTypist", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        return baseURL.appendingPathComponent("debug.log")
    }

    static func append(_ message: String) {
        let line = "\(Self.timestamp()) \(message)\n"
        queue.async {
            let url = Self.fileURL
            guard let data = line.data(using: .utf8) else { return }

            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                _ = try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}
