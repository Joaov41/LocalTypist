import Foundation
import LocalTypistCore

@MainActor
final class StatsStore: ObservableObject {
    @Published private(set) var stats: CompletionStats

    private let recorder = CompletionStatsRecorder()
    private let fileURL: URL

    init(fileManager: FileManager = .default) {
        let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("LocalTypist", isDirectory: true)
        try? fileManager.createDirectory(at: baseURL, withIntermediateDirectories: true)
        fileURL = baseURL.appendingPathComponent("completionStats.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder.iso8601.decode(CompletionStats.self, from: data) {
            stats = decoded
        } else {
            stats = CompletionStats()
        }
    }

    func recordGenerated(latencyMilliseconds: Double? = nil) {
        recorder.recordGenerated(in: &stats, latencyMilliseconds: latencyMilliseconds)
        save()
    }

    func recordAccepted(_ text: String, kind: CompletionAcceptanceKind) {
        recorder.recordAccepted(text, kind: kind, in: &stats)
        save()
    }

    func reset() {
        stats = CompletionStats()
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder.pretty.encode(stats) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
