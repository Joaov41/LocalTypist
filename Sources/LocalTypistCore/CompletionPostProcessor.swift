import Foundation

public struct CompletionPostProcessor: Sendable {
    public init() {}

    public func candidate(
        from rawText: String,
        beforeCursor: String = "",
        afterCursor: String = "",
        maxLength: CompletionLength,
        includeTrailingSpace: Bool
    ) -> CompletionCandidate? {
        let normalized = normalize(rawText)
        let prefixStripped = stripRepeatedPrefix(normalized, beforeCursor: beforeCursor)
        let adjusted = adjustForCurrentWord(prefixStripped, beforeCursor: beforeCursor, afterCursor: afterCursor)
        let completionText = stripAfterCursorOverlap(adjusted.text, afterCursor: afterCursor)
        guard !completionText.isEmpty else { return nil }

        let limited = limit(completionText, to: maxLength.rawValue)
        guard !limited.isEmpty else { return nil }
        guard isUsefulCompletion(limited) else { return nil }

        let next = nextWord(from: limited, includeTrailingSpace: includeTrailingSpace)
        guard !next.isEmpty else { return nil }
        let prefix = adjusted.isCurrentWordContinuation ? "" : insertionPrefix(beforeCursor: beforeCursor, completion: limited)

        return CompletionCandidate(
            displayText: limited,
            fullInsertText: prefix + limited,
            nextWordInsertText: prefix + next
        )
    }

    public func normalize(_ text: String) -> String {
        let lines = text
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        for line in lines {
            let value = cleanedLine(line)
            if !value.isEmpty {
                return value
            }
        }

        return ""
    }

    private func cleanedLine(_ line: String) -> String {
        let hadMarkup = line.range(of: #"<[^>]+>"#, options: .regularExpression) != nil
        var value = line
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.range(of: #"<\s*cursor\s*>|\[\s*cursor\s*\]"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return ""
        }
        value = value
            .replacingOccurrences(of: #"^```(?:\w+)?\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*```$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if value.hasPrefix("\""), value.hasSuffix("\""), value.count > 1 {
            value.removeFirst()
            value.removeLast()
        }

        if isPromptEchoLine(value) {
            return ""
        }

        let prefixes = [
            "Completion:",
            "completion:",
            "Completions:",
            "completions:",
            "Continuation:",
            "continuation:",
            "Suggestion:",
            "suggestion:",
            "Output:",
            "output:",
            "Answer:",
            "answer:",
            "Next words:",
            "next words:",
            "Next word:",
            "next word:"
        ]
        for prefix in prefixes where value.hasPrefix(prefix) {
            value.removeFirst(prefix.count)
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if value == "<<<" || value == ">>>" || isPromptEchoLine(value) {
            return ""
        }
        if value.range(of: #"^\[[^\]]+\]\s+"#, options: .regularExpression) != nil {
            return ""
        }

        value = value
            .replacingOccurrences(of: "<start_of_turn>", with: "")
            .replacingOccurrences(of: "<end_of_turn>", with: "")
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: #"&#x27;"#, with: "'", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if value.hasPrefix("\""), value.hasSuffix("\""), value.count > 1 {
            value.removeFirst()
            value.removeLast()
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        value = value
            .replacingOccurrences(of: #"^\s*(?:[-*]|\d+[.)])\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?:\s*\.\s*){4,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if isPromptEchoLine(value) {
            return ""
        }

        if value.range(of: #"^\[[^\]]+\]\s+"#, options: .regularExpression) != nil {
            return ""
        }

        if hadMarkup {
            value = value
                .replacingOccurrences(of: #"^\d+\s+(?=\S)"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return value
    }

    private func isPromptEchoLine(_ value: String) -> Bool {
        let lower = value.lowercased()
        let labels = [
            "you are localtypist",
            "rules:",
            "current app:",
            "writing preferences:",
            "relevant clipboard context:",
            "relevant visible screen text:",
            "recent writing examples:",
            "text after cursor",
            "text before cursor",
            "return plain text only",
            "predict the next",
            "draft with cursor",
            "draft without cursor",
            "prompt:",
            "completions:",
            "you are a text completion engine",
            "you are an inline text completion engine",
            "return only the text to insert",
            "output only the text that should be inserted at",
            "do not repeat existing text before or after",
            "if there is no useful continuation",
            "model",
            "user"
        ]
        return labels.contains { lower.hasPrefix($0) }
    }

    public func limit(_ text: String, to maxWords: Int) -> String {
        guard maxWords > 0 else { return "" }

        var result: [Substring] = []
        for part in text.split(separator: " ", omittingEmptySubsequences: true) {
            result.append(part)
            if result.count >= maxWords { break }
        }
        return result.joined(separator: " ")
    }

    public func nextWord(from text: String, includeTrailingSpace: Bool) -> String {
        guard let first = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).first else {
            return ""
        }

        var value = String(first)
        if includeTrailingSpace, !value.hasSuffix(" ") {
            value.append(" ")
        }
        return value
    }

    public func stripRepeatedPrefix(_ text: String, beforeCursor: String) -> String {
        guard !text.isEmpty, !beforeCursor.isEmpty else { return text }

        let generatedWords = text.split(separator: " ", omittingEmptySubsequences: true)
        let beforeWords = beforeCursor
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", omittingEmptySubsequences: true)
        guard !generatedWords.isEmpty, !beforeWords.isEmpty else { return text }

        let maxOverlap = min(8, generatedWords.count, beforeWords.count)
        guard maxOverlap > 0 else { return text }

        for count in stride(from: maxOverlap, through: 1, by: -1) {
            let beforeTail = beforeWords.suffix(count).map(normalizedWord)
            let generatedHead = generatedWords.prefix(count).map(normalizedWord)
            if beforeTail == generatedHead {
                return generatedWords.dropFirst(count).joined(separator: " ")
            }
        }

        return text
    }

    public func stripAfterCursorOverlap(_ text: String, afterCursor: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let after = afterCursor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !after.isEmpty else { return trimmed }

        let generatedWords = trimmed.split(separator: " ", omittingEmptySubsequences: true)
        let afterWords = after.split(separator: " ", omittingEmptySubsequences: true)
        guard !generatedWords.isEmpty, !afterWords.isEmpty else { return trimmed }

        let maxOverlap = min(8, generatedWords.count, afterWords.count)
        for count in stride(from: maxOverlap, through: 1, by: -1) {
            let generatedTail = generatedWords.suffix(count).map(normalizedWord)
            let afterHead = afterWords.prefix(count).map(normalizedWord)
            if generatedTail == afterHead {
                return generatedWords.dropLast(count).joined(separator: " ")
            }
        }

        return trimmed
    }

    private func adjustForCurrentWord(
        _ text: String,
        beforeCursor: String,
        afterCursor: String
    ) -> (text: String, isCurrentWordContinuation: Bool) {
        guard let currentWord = TypoHeuristic().currentWord(in: beforeCursor),
              currentWord.text.count >= 2 else {
            return (text, false)
        }

        let textAfterContextEcho = stripEchoedContextBeforeCurrentWord(text, currentWord: currentWord)
        let trimmed = textAfterContextEcho.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", false) }

        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let firstWord = parts.first else { return (trimmed, false) }

        let partial = currentWord.text
        guard firstWord.count > partial.count,
              firstWord.lowercased().hasPrefix(partial.lowercased()) else {
            return (trimmed, false)
        }

        if afterCursor.first?.isWhitespace == true {
            return ("", false)
        }

        let suffixStart = firstWord.index(firstWord.startIndex, offsetBy: partial.count)
        let suffix = String(firstWord[suffixStart...])
        let rest = parts.count > 1 ? " " + String(parts[1]) : ""
        return ((suffix + rest).trimmingCharacters(in: .whitespacesAndNewlines), true)
    }

    private func stripEchoedContextBeforeCurrentWord(_ text: String, currentWord: CursorWord) -> String {
        let generatedWords = text.split(separator: " ", omittingEmptySubsequences: true)
        let beforeContextWords = currentWord.prefixBeforeWord
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", omittingEmptySubsequences: true)
        guard generatedWords.count >= 2, !beforeContextWords.isEmpty else { return text }

        let maxOverlap = min(8, generatedWords.count - 1, beforeContextWords.count)
        guard maxOverlap > 0 else { return text }

        for count in stride(from: maxOverlap, through: 1, by: -1) {
            let beforeTail = beforeContextWords.suffix(count).map(normalizedWord)
            let generatedHead = generatedWords.prefix(count).map(normalizedWord)
            if beforeTail == generatedHead {
                return generatedWords.dropFirst(count).joined(separator: " ")
            }
        }

        return text
    }

    private func normalizedWord(_ word: Substring) -> String {
        word
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
            .lowercased()
    }

    private func insertionPrefix(beforeCursor: String, completion: String) -> String {
        guard let previous = beforeCursor.last,
              let first = completion.first,
              previous.isLetter || previous.isNumber,
              first.isLetter || first.isNumber else {
            return ""
        }
        return " "
    }

    private func isUsefulCompletion(_ text: String) -> Bool {
        let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return false }

        let lower = stripped.lowercased()
        let blockedPrefixes = [
            "as an ai",
            "i cannot",
            "i can't",
            "sure,",
            "here is",
            "here's",
            "the completion",
            "the continuation",
            "completion:",
            "continuation:",
            "answer:",
            "text before cursor",
            "text after cursor",
            "you are a text completion engine",
            "you are an inline text completion engine",
            "output only the text that should be inserted"
        ]
        guard !blockedPrefixes.contains(where: { lower.hasPrefix($0) }) else {
            return false
        }

        let content = stripped.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
        guard content.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) else {
            return false
        }

        guard content.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else {
            return false
        }

        guard !containsBadMixedAlphaNumericToken(content) else {
            return false
        }

        return true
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
}
