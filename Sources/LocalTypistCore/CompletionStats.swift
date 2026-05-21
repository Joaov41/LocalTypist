import Foundation

public struct CompletionStats: Codable, Equatable, Sendable {
    public var firstUsedAt: Date?
    public var lastUsedAt: Date?
    public var perDay: [String: CompletionDayStats]

    public init(firstUsedAt: Date? = nil, lastUsedAt: Date? = nil, perDay: [String: CompletionDayStats] = [:]) {
        self.firstUsedAt = firstUsedAt
        self.lastUsedAt = lastUsedAt
        self.perDay = perDay
    }

    public var totals: CompletionDayStats {
        perDay.values.reduce(into: CompletionDayStats()) { partial, next in
            partial.generatedCount += next.generatedCount
            partial.acceptedNextWordCount += next.acceptedNextWordCount
            partial.acceptedFullCount += next.acceptedFullCount
            partial.acceptedCharacterCount += next.acceptedCharacterCount
            partial.acceptedWordCount += next.acceptedWordCount
            partial.generationLatencySampleCount += next.generationLatencySampleCount
            partial.generationLatencyTotalMilliseconds += next.generationLatencyTotalMilliseconds
        }
    }
}

public struct CompletionDayStats: Codable, Equatable, Sendable {
    public var generatedCount: Int
    public var acceptedNextWordCount: Int
    public var acceptedFullCount: Int
    public var acceptedCharacterCount: Int
    public var acceptedWordCount: Int
    public var generationLatencySampleCount: Int
    public var generationLatencyTotalMilliseconds: Double

    public init(
        generatedCount: Int = 0,
        acceptedNextWordCount: Int = 0,
        acceptedFullCount: Int = 0,
        acceptedCharacterCount: Int = 0,
        acceptedWordCount: Int = 0,
        generationLatencySampleCount: Int = 0,
        generationLatencyTotalMilliseconds: Double = 0
    ) {
        self.generatedCount = generatedCount
        self.acceptedNextWordCount = acceptedNextWordCount
        self.acceptedFullCount = acceptedFullCount
        self.acceptedCharacterCount = acceptedCharacterCount
        self.acceptedWordCount = acceptedWordCount
        self.generationLatencySampleCount = generationLatencySampleCount
        self.generationLatencyTotalMilliseconds = generationLatencyTotalMilliseconds
    }

    public var averageGenerationLatencyMilliseconds: Double? {
        guard generationLatencySampleCount > 0 else { return nil }
        return generationLatencyTotalMilliseconds / Double(generationLatencySampleCount)
    }

    private enum CodingKeys: String, CodingKey {
        case generatedCount
        case acceptedNextWordCount
        case acceptedFullCount
        case acceptedCharacterCount
        case acceptedWordCount
        case generationLatencySampleCount
        case generationLatencyTotalMilliseconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        generatedCount = try container.decodeIfPresent(Int.self, forKey: .generatedCount) ?? 0
        acceptedNextWordCount = try container.decodeIfPresent(Int.self, forKey: .acceptedNextWordCount) ?? 0
        acceptedFullCount = try container.decodeIfPresent(Int.self, forKey: .acceptedFullCount) ?? 0
        acceptedCharacterCount = try container.decodeIfPresent(Int.self, forKey: .acceptedCharacterCount) ?? 0
        acceptedWordCount = try container.decodeIfPresent(Int.self, forKey: .acceptedWordCount) ?? 0
        generationLatencySampleCount = try container.decodeIfPresent(Int.self, forKey: .generationLatencySampleCount) ?? 0
        generationLatencyTotalMilliseconds = try container.decodeIfPresent(Double.self, forKey: .generationLatencyTotalMilliseconds) ?? 0
    }
}

public struct CompletionStatsRecorder: Sendable {
    private let calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    public func recordGenerated(in stats: inout CompletionStats, latencyMilliseconds: Double? = nil, at date: Date = Date()) {
        ensureDates(in: &stats, at: date)
        let dayKey = key(for: date)
        stats.perDay[dayKey]!.generatedCount += 1
        if let latencyMilliseconds {
            stats.perDay[dayKey]!.generationLatencySampleCount += 1
            stats.perDay[dayKey]!.generationLatencyTotalMilliseconds += max(0, latencyMilliseconds)
        }
    }

    public func recordAccepted(_ text: String, kind: CompletionAcceptanceKind, in stats: inout CompletionStats, at date: Date = Date()) {
        ensureDates(in: &stats, at: date)
        let dayKey = key(for: date)
        switch kind {
        case .nextWord:
            stats.perDay[dayKey]!.acceptedNextWordCount += 1
        case .full:
            stats.perDay[dayKey]!.acceptedFullCount += 1
        }
        stats.perDay[dayKey]!.acceptedCharacterCount += text.count
        stats.perDay[dayKey]!.acceptedWordCount += text.split(whereSeparator: \.isWhitespace).count
    }

    private func ensureDates(in stats: inout CompletionStats, at date: Date) {
        if stats.firstUsedAt == nil {
            stats.firstUsedAt = date
        }
        stats.lastUsedAt = date
        if stats.perDay[key(for: date)] == nil {
            stats.perDay[key(for: date)] = CompletionDayStats()
        }
    }

    private func key(for date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }
}

public enum CompletionAcceptanceKind: Sendable {
    case nextWord
    case full
}
