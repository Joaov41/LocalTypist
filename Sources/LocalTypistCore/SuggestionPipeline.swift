import Foundation

public struct CompletionContextEnvelope: Equatable, Sendable {
    public var snapshot: TextSnapshot
    public var contextSections: [CompletionContextSection]
    public var customInstructions: String
    public var maxLength: CompletionLength
    public var mode: CompletionMode

    public init(
        snapshot: TextSnapshot,
        contextSections: [CompletionContextSection],
        customInstructions: String,
        maxLength: CompletionLength,
        mode: CompletionMode
    ) {
        self.snapshot = snapshot
        self.contextSections = contextSections
        self.customInstructions = customInstructions
        self.maxLength = maxLength
        self.mode = mode
    }

    public init(request: CompletionRequest) {
        self.init(
            snapshot: request.snapshot,
            contextSections: request.contextSections.isEmpty
                ? Self.legacyContextSections(for: request)
                : request.contextSections,
            customInstructions: request.customInstructions,
            maxLength: request.maxLength,
            mode: request.mode
        )
    }

    public var orderedContextSections: [CompletionContextSection] {
        contextSections.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private static func legacyContextSections(for request: CompletionRequest) -> [CompletionContextSection] {
        var sections: [CompletionContextSection] = []
        if let windowText = request.windowText {
            sections.append(.init(kind: .appWindow, title: "Relevant app/window context", text: windowText, priority: 60))
        }
        if let clipboardText = request.clipboardText {
            sections.append(.init(kind: .clipboard, title: "Clipboard context", text: clipboardText, priority: 50))
        }
        if let screenText = request.screenText {
            sections.append(.init(kind: .screen, title: "Secondary visible screen text", text: screenText, priority: 20))
        }
        if let personalizationText = request.personalizationText {
            sections.append(.init(kind: .writingExamples, title: "Recent writing examples", text: personalizationText, priority: 10))
        }
        return sections
    }
}

public struct GeneratedCompletionOption: Equatable, Sendable {
    public var index: Int
    public var rawText: String

    public init(index: Int, rawText: String) {
        self.index = index
        self.rawText = rawText
    }

    public static func parse(from rawText: String) -> [GeneratedCompletionOption] {
        let normalized = rawText.replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let optionText: [String]
        if let separatedLine = lines.first(where: { $0.contains("||") }) {
            optionText = separatedLine.components(separatedBy: "||")
        } else if lines.count > 1 {
            optionText = lines
        } else {
            return []
        }

        return optionText
            .map { cleanOptionText($0) }
            .filter { !$0.isEmpty }
            .prefix(3)
            .enumerated()
            .map { GeneratedCompletionOption(index: $0.offset, rawText: $0.element) }
    }

    private static func cleanOptionText(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^\s*(?:[-*]|\d+[.)])\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct RankedCompletionCandidate: Equatable, Sendable {
    public var option: GeneratedCompletionOption
    public var candidate: CompletionCandidate
    public var score: Int
    public var reasons: [String]

    public init(
        option: GeneratedCompletionOption,
        candidate: CompletionCandidate,
        score: Int,
        reasons: [String]
    ) {
        self.option = option
        self.candidate = candidate
        self.score = score
        self.reasons = reasons
    }
}

public struct RejectedCompletionOption: Equatable, Sendable {
    public var option: GeneratedCompletionOption
    public var reason: String

    public init(option: GeneratedCompletionOption, reason: String) {
        self.option = option
        self.reason = reason
    }
}

public struct SuggestionRankingResult: Equatable, Sendable {
    public var ranked: [RankedCompletionCandidate]
    public var rejected: [RejectedCompletionOption]

    public init(ranked: [RankedCompletionCandidate], rejected: [RejectedCompletionOption]) {
        self.ranked = ranked
        self.rejected = rejected
    }

    public var best: RankedCompletionCandidate? {
        ranked.first
    }
}

public struct SuggestionRanker: Sendable {
    private let typoHeuristic = TypoHeuristic()

    public init() {}

    public func rank(
        _ options: [(GeneratedCompletionOption, CompletionCandidate)],
        envelope: CompletionContextEnvelope
    ) -> SuggestionRankingResult {
        var ranked: [RankedCompletionCandidate] = []
        var rejected: [RejectedCompletionOption] = []

        for (option, candidate) in options {
            switch score(option: option, candidate: candidate, envelope: envelope) {
            case .accepted(let value):
                if value.score >= minimumScore(for: envelope, candidate: value.candidate) {
                    ranked.append(value)
                } else {
                    rejected.append(RejectedCompletionOption(option: option, reason: "below quality threshold"))
                }
            case .rejected(let reason):
                rejected.append(RejectedCompletionOption(option: option, reason: reason))
            }
        }

        ranked.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.option.index < rhs.option.index
        }
        return SuggestionRankingResult(ranked: ranked, rejected: rejected)
    }

    private func minimumScore(for envelope: CompletionContextEnvelope, candidate: CompletionCandidate) -> Int {
        if envelope.mode == .forced {
            return 12
        }
        let wordCount = candidate.displayText.split(whereSeparator: \.isWhitespace).count
        if envelope.maxLength != .short,
           wordCount <= 1,
           !completesCurrentPartialWord(candidate: candidate, beforeCursor: envelope.snapshot.beforeCursor) {
            return 18
        }
        return 14
    }

    private func score(
        option: GeneratedCompletionOption,
        candidate: CompletionCandidate,
        envelope: CompletionContextEnvelope
    ) -> ScoreDecision {
        let display = candidate.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !display.isEmpty else { return .rejected("empty candidate") }
        guard !isLowInformation(display, maxLength: envelope.maxLength) else {
            return .rejected("low-information candidate")
        }
        guard !containsBadMixedAlphaNumericToken(display) else {
            return .rejected("mixed letters and digits")
        }
        guard !startsWithBadContinuation(display) else {
            return .rejected("bad continuation start")
        }
        guard hasUsefulWordShape(display, envelope: envelope) else {
            return .rejected("bad word shape")
        }
        guard !candidate.fullInsertText.isEmpty, !candidate.nextWordInsertText.isEmpty else {
            return .rejected("not insertable")
        }
        guard !looksLikePromptEcho(option.rawText) && !looksLikePromptEcho(display) else {
            return .rejected("prompt echo")
        }
        guard !looksLikeUnexpectedQuotedText(display, beforeCursor: envelope.snapshot.beforeCursor) else {
            return .rejected("unexpected quoted text")
        }
        guard !looksLikeUIStateNoise(rawText: option.rawText, display: display) else {
            return .rejected("ui-state noise")
        }
        guard !hasLeadingLabel(option.rawText) else {
            return .rejected("labeled option")
        }
        guard !duplicatesAfterCursor(display, afterCursor: envelope.snapshot.afterCursor) else {
            return .rejected("duplicates after-cursor text")
        }
        guard !duplicatesExistingLine(display, envelope: envelope) else {
            return .rejected("duplicates existing draft/context line")
        }
        var score = 10
        var reasons: [String] = ["insertable"]

        let completesPartial = completesCurrentPartialWord(candidate: candidate, beforeCursor: envelope.snapshot.beforeCursor)
        if completesPartial {
            score += 30
            reasons.append("completes current word")
        }

        let tailFit = tailFitScore(display, beforeCursor: envelope.snapshot.beforeCursor)
        if tailFit > 0 {
            score += tailFit
            reasons.append("fits typing tail:\(tailFit)")
        }

        let contextMatches = contextMatchCount(display, sections: envelope.orderedContextSections)
        if contextMatches > 0 {
            score += min(45, contextMatches * 9)
            reasons.append("matches context terms:\(contextMatches)")
        }

        if candidate.fullInsertText.first?.isWhitespace == true,
           envelope.snapshot.beforeCursor.last?.isWhitespace == true {
            score -= 8
            reasons.append("extra whitespace risk")
        }

        if envelope.mode == .forced {
            score += 3
            reasons.append("forced")
        }

        let wordCount = display.split(whereSeparator: \.isWhitespace).count
        if wordCount <= envelope.maxLength.rawValue {
            score += 4
            reasons.append("length fit")
        }

        if envelope.mode == .inline,
           contextMatches == 0,
           tailFit == 0,
           !completesPartial,
           isVagueShortSuggestion(display) {
            return .rejected("vague short suggestion")
        }

        return .accepted(
            RankedCompletionCandidate(
                option: option,
                candidate: candidate,
                score: score,
                reasons: reasons
            )
        )
    }

    private func completesCurrentPartialWord(candidate: CompletionCandidate, beforeCursor: String) -> Bool {
        guard let currentWord = typoHeuristic.currentWord(in: beforeCursor),
              currentWord.text.count >= 2,
              let first = candidate.fullInsertText.first,
              !first.isWhitespace,
              first.isLetter || first.isNumber else {
            return false
        }
        let firstToken = candidate.fullInsertText
            .split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            .first
            .map(String.init) ?? candidate.fullInsertText
        return (currentWord.text + firstToken).count > currentWord.text.count
    }

    private func contextMatchCount(_ candidate: String, sections: [CompletionContextSection]) -> Int {
        let contextTerms = significantTerms(
            in: sections
                .filter { section in
                    switch section.kind {
                    case .repliedMessage, .conversationThread, .appWindow:
                        return true
                    case .clipboard, .screen, .writingExamples:
                        return false
                    }
                }
                .map(\.text)
                .joined(separator: "\n")
        )
        guard !contextTerms.isEmpty else { return 0 }

        let candidateTerms = Set(significantTerms(in: candidate))
        return contextTerms.reduce(0) { count, term in
            candidateTerms.contains(term) ? count + 1 : count
        }
    }

    private func significantTerms(in text: String) -> [String] {
        let stopwords: Set<String> = [
            "about", "after", "again", "also", "before", "being", "could", "from",
            "have", "into", "just", "know", "like", "more", "need", "please",
            "send", "sent", "that", "than", "their", "them", "then", "there",
            "they", "this", "with", "would", "your"
        ]
        var seen: Set<String> = []
        return text
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { token in
                guard token.count >= 4, !stopwords.contains(token), !seen.contains(token) else {
                    return false
                }
                seen.insert(token)
                return true
            }
    }

    private func duplicatesAfterCursor(_ text: String, afterCursor: String) -> Bool {
        let candidate = normalizedWords(text)
        let after = normalizedWords(afterCursor)
        guard !candidate.isEmpty, !after.isEmpty else { return false }
        return after.starts(with: candidate) || candidate.starts(with: after)
    }

    private func duplicatesExistingLine(_ text: String, envelope: CompletionContextEnvelope) -> Bool {
        let candidate = normalizedLine(text)
        guard candidate.count >= 8 else { return false }

        let draftLines = (envelope.snapshot.beforeCursor + "\n" + envelope.snapshot.afterCursor)
            .components(separatedBy: .newlines)
        if draftLines.contains(where: { normalizedLine($0) == candidate }) {
            return true
        }

        let contextLines = envelope.orderedContextSections
            .flatMap { $0.text.components(separatedBy: .newlines) }
        return contextLines.contains(where: { normalizedLine($0) == candidate })
    }

    private func normalizedLine(_ text: String) -> String {
        text
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .replacingOccurrences(of: #"^\[[^\]]+\]\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private func normalizedWords(_ text: String) -> [String] {
        text
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map {
                String($0).trimmingCharacters(in: .punctuationCharacters)
            }
            .filter { !$0.isEmpty }
    }

    private func looksLikePromptEcho(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let blockedPrefixes = [
            "complete this text",
            "current app:",
            "draft text before cursor",
            "draft text after cursor",
            "draft with cursor",
            "draft without cursor",
            "message being replied to",
            "relevant app/window context",
            "writing preferences:",
            "return only",
            "you are a text completion engine",
            "you are an inline text completion engine",
            "prompt:",
            "completions:"
        ]
        return lower.contains("<cursor>") || lower.contains("[cursor]") || blockedPrefixes.contains { lower.hasPrefix($0) }
    }

    private func hasLeadingLabel(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.range(of: #"^(?:completion|continuation|suggestion|option\s*\d*|answer|output)\s*:"#,
                           options: .regularExpression) != nil
    }

    private func looksLikeUnexpectedQuotedText(_ text: String, beforeCursor: String) -> Bool {
        guard let first = text.first, first == "\"" || first == "'" else { return false }
        let trimmed = beforeCursor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let previous = trimmed.last else { return true }
        return !"\"'([{:-".contains(previous)
    }

    private func looksLikeUIStateNoise(rawText: String, display: String) -> Bool {
        let lowerRaw = rawText.lowercased()
        let lowerDisplay = display.lowercased()

        if lowerRaw.contains("<input") || lowerRaw.contains("<code>") || lowerRaw.contains("input type=\"text\"") {
            return true
        }

        let blockedDisplays: Set<String> = [
            "focused.",
            "is focused.",
            "element is focused.",
            "is clicked.",
            "element is clicked."
        ]
        if blockedDisplays.contains(lowerDisplay) {
            return true
        }

        if lowerRaw.contains("element is focused") || lowerRaw.contains("is focused.") {
            return true
        }
        if lowerRaw.contains("element is clicked") || lowerRaw.contains("is clicked.") {
            return true
        }

        return false
    }

    private func isLowInformation(_ text: String, maxLength: CompletionLength) -> Bool {
        let stripped = text
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .lowercased()
        guard stripped.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else {
            return true
        }
        if maxLength != .short {
            let lowValue: Set<String> = ["ok", "okay", "yes", "no", "sure", "thanks", "thank you"]
            if lowValue.contains(stripped) {
                return true
            }
        }
        return false
    }

    private func tailFitScore(_ candidate: String, beforeCursor: String) -> Int {
        let tail = beforeCursor
            .suffix(160)
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9']+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !tail.isEmpty else { return 0 }

        let first = normalizedWords(candidate).first ?? ""
        guard !first.isEmpty else { return 0 }

        if tail.hasSuffix("thank you for") || tail.hasSuffix("thanks for") {
            return ["your", "the", "all", "help", "helping"].contains(first) ? 16 : 8
        }

        let strongPrepositions: Set<String> = ["about", "regarding", "for", "with", "on", "re"]
        if let last = tail.split(separator: " ").last,
           strongPrepositions.contains(String(last)) {
            return 10
        }

        let actionPrefixes = ["i will", "i'll", "i can", "we will", "we can", "please"]
        if actionPrefixes.contains(where: { tail == $0 || tail.hasSuffix(" \($0)") }) {
            return 8
        }

        return 0
    }

    private func startsWithBadContinuation(_ text: String) -> Bool {
        guard let first = normalizedWords(text).first else { return true }
        let blocked: Set<String> = ["and", "or", "but", "because", "however", "therefore"]
        return blocked.contains(first)
    }

    private func isVagueShortSuggestion(_ text: String) -> Bool {
        let words = normalizedWords(text)
        guard words.count <= 2, let first = words.first else { return false }

        let vague: Set<String> = ["it", "this", "that", "you", "we", "i", "they", "the", "a", "an"]
        return vague.contains(first)
    }

    private func containsBadMixedAlphaNumericToken(_ text: String) -> Bool {
        for rawToken in text.split(whereSeparator: \.isWhitespace) {
            let token = String(rawToken)
                .trimmingCharacters(in: .punctuationCharacters.union(.symbols))
            guard !token.isEmpty else { continue }

            let scalars = token.unicodeScalars
            let hasLetter = scalars.contains { CharacterSet.letters.contains($0) }
            let hasDigit = scalars.contains { CharacterSet.decimalDigits.contains($0) }
            guard hasLetter && hasDigit else { continue }

            let hasLowercaseLetter = scalars.contains { CharacterSet.lowercaseLetters.contains($0) }
            let hasUppercaseLetter = scalars.contains { CharacterSet.uppercaseLetters.contains($0) }
            if hasLowercaseLetter && !hasUppercaseLetter {
                return true
            }
        }
        return false
    }

    private func hasUsefulWordShape(_ text: String, envelope: CompletionContextEnvelope) -> Bool {
        let words = text
            .split(whereSeparator: \.isWhitespace)
            .map { String($0).trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return false }

        if words.count == 1,
           let word = words.first,
           word.count <= 2,
           !completesCurrentPartialWord(text: word, beforeCursor: envelope.snapshot.beforeCursor) {
            return false
        }

        return words.allSatisfy { word in
            word.unicodeScalars.contains { CharacterSet.letters.contains($0) }
        }
    }

    private func completesCurrentPartialWord(text: String, beforeCursor: String) -> Bool {
        guard let currentWord = typoHeuristic.currentWord(in: beforeCursor),
              currentWord.text.count >= 2,
              text.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }) else {
            return false
        }
        return (currentWord.text + text).count > currentWord.text.count
    }
}

private enum ScoreDecision {
    case accepted(RankedCompletionCandidate)
    case rejected(String)
}
