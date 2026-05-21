import Foundation
import NaturalLanguage

public struct ContextualSuggestionProvider: Sendable {
    private let maxObjectWords = 8
    private let typoHeuristic = TypoHeuristic()

    public init() {}

    public func candidate(
        for request: CompletionRequest,
        includeTrailingSpace: Bool
    ) -> CompletionCandidate? {
        let before = request.snapshot.beforeCursor
        let context = prioritizedContext(from: request.contextSections)
        guard !context.isEmpty else { return nil }

        if let requestIntent = requestIntent(from: context),
           let suggestion = suggestion(for: before, intent: requestIntent) {
            return completionCandidate(
                suggestion,
                beforeCursor: before,
                maxWords: request.maxLength.rawValue,
                includeTrailingSpace: includeTrailingSpace
            )
        }

        if let requestIntent = requestIntent(from: context),
           let partialSuggestion = partialSuggestion(for: before, intent: requestIntent) {
            return completionCandidate(
                partialSuggestion.text,
                beforeCursor: before,
                maxWords: request.maxLength.rawValue,
                continuesCurrentWord: partialSuggestion.continuesCurrentWord,
                includeTrailingSpace: includeTrailingSpace
            )
        }

        guard let salientPhrase = salientPhrases(from: context).first else { return nil }
        guard let suggestion = phraseSuggestion(for: before, phrase: salientPhrase) else { return nil }
        return completionCandidate(
            suggestion,
            beforeCursor: before,
            maxWords: request.maxLength.rawValue,
            includeTrailingSpace: includeTrailingSpace
        )
    }

    private func prioritizedContext(from sections: [CompletionContextSection]) -> String {
        sections
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            .filter { section in
                switch section.kind {
                case .repliedMessage, .conversationThread, .appWindow, .clipboard:
                    return true
                case .screen, .writingExamples:
                    return section.priority >= 50
                }
            }
            .map(\.text)
            .joined(separator: "\n")
    }

    private func suggestion(for beforeCursor: String, intent: RequestIntent) -> String? {
        let lower = normalizedTail(beforeCursor)
        let object = intent.object.trimmingCharacters(in: .whitespacesAndNewlines)

        if endsWithAny(lower, [
            "i will", "i'll", "i can", "i'll go ahead and", "i will go ahead and",
            "sure i will", "sure i'll", "yes i will", "yes i'll", "ok i will", "okay i will"
        ]) {
            return object.isEmpty ? intent.verb : "\(intent.verb) \(object)"
        }

        if endsWithAny(lower, [
            "i will \(intent.verb)",
            "i'll \(intent.verb)",
            "i can \(intent.verb)",
            "will \(intent.verb)",
            "can \(intent.verb)"
        ]) {
            return object.isEmpty ? nil : object
        }

        if endsWithAny(lower, ["about", "regarding", "for", "on", "re"]) {
            return object.isEmpty ? nil : object
        }

        return nil
    }

    private func partialSuggestion(for beforeCursor: String, intent: RequestIntent) -> PartialSuggestion? {
        guard let currentWord = typoHeuristic.currentWord(in: beforeCursor),
              currentWord.text.count >= 2 else {
            return nil
        }

        let partial = normalizedToken(currentWord.text)
        guard partial.count >= 2 else { return nil }

        let prefixTail = normalizedTail(currentWord.prefixBeforeWord)
        let objectWords = cleanSuggestion(intent.object)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)

        if normalizedToken(intent.verb).hasPrefix(partial),
           normalizedToken(intent.verb).count > partial.count,
           endsWithAny(prefixTail, [
            "i will", "i'll", "i can", "please", "sure i will", "sure i'll",
            "yes i will", "yes i'll", "ok i will", "okay i will"
           ]) {
            let suffix = String(intent.verb.dropFirst(partial.count))
            let text = ([suffix] + objectWords).joined(separator: " ")
            return PartialSuggestion(text: text, continuesCurrentWord: true)
        }

        for index in objectWords.indices {
            let word = objectWords[index]
            let normalizedWord = normalizedToken(word)
            guard normalizedWord.hasPrefix(partial),
                  normalizedWord.count > partial.count else {
                continue
            }

            let objectPrefixWords = objectWords[..<index]
                .map(normalizedToken)
                .filter { !$0.isEmpty }
            if objectPrefixWords.isEmpty {
                guard typedVerbTail(prefixTail, verb: intent.verb) else { continue }
            } else {
                guard typedObjectPrefixMatches(prefixTail, objectPrefixWords: objectPrefixWords)
                    || typedVerbTail(prefixTail, verb: intent.verb) else {
                    continue
                }
            }

            let suffix = String(word.dropFirst(currentWord.text.count))
            guard !suffix.isEmpty else { continue }
            let remaining = objectWords.dropFirst(index + 1)
            let text = ([suffix] + remaining).joined(separator: " ")
            return PartialSuggestion(text: text, continuesCurrentWord: true)
        }

        return nil
    }

    private func phraseSuggestion(for beforeCursor: String, phrase: String) -> String? {
        let lower = normalizedTail(beforeCursor)
        if endsWithAny(lower, ["about", "regarding", "for", "on", "re"]) {
            return phrase
        }

        let transitiveVerbs = [
            "send", "share", "provide", "attach", "include", "review",
            "check", "confirm", "update", "finish", "complete"
        ]
        for verb in transitiveVerbs where endsWithAny(lower, ["i will \(verb)", "i'll \(verb)", "i can \(verb)", "please \(verb)", verb]) {
            return phrase
        }

        return nil
    }

    private func completionCandidate(
        _ suggestion: String,
        beforeCursor: String,
        maxWords: Int,
        continuesCurrentWord: Bool = false,
        includeTrailingSpace: Bool
    ) -> CompletionCandidate? {
        let cleaned = trimDanglingConnector(limit(cleanSuggestion(suggestion), to: maxWords))
        guard !cleaned.isEmpty else { return nil }

        let prefix = continuesCurrentWord ? "" : insertionPrefix(beforeCursor: beforeCursor, completion: cleaned)
        let full = prefix + cleaned
        let next = prefix + nextWord(from: cleaned, includeTrailingSpace: includeTrailingSpace)
        guard !next.isEmpty else { return nil }

        return CompletionCandidate(
            displayText: cleaned,
            fullInsertText: full,
            nextWordInsertText: next
        )
    }

    private func limit(_ text: String, to maxWords: Int) -> String {
        guard maxWords > 0 else { return "" }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count > maxWords else { return text }
        return words.prefix(maxWords).joined(separator: " ")
    }

    private func trimDanglingConnector(_ text: String) -> String {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let dangling: Set<String> = ["and", "or", "of", "to", "for", "with", "about", "regarding"]

        while let last = words.last?.lowercased().trimmingCharacters(in: .punctuationCharacters),
              dangling.contains(last) {
            words.removeLast()
        }

        return words.joined(separator: " ")
    }

    private func requestIntent(from context: String) -> RequestIntent? {
        let lines = context
            .components(separatedBy: .newlines)
            .map { cleanLine($0) }
            .filter { !$0.isEmpty }

        for line in lines {
            if let intent = firstRegexIntent(
                in: line,
                pattern: #"(?i)\b(?:can|could|would)\s+you\s+(send|share|provide|attach|include|review|check|confirm|update|schedule|call|finish|complete|look into)\b\s*([^?.!]*)[?.!]?"#
            ) {
                return intent
            }
            if let intent = firstRegexIntent(
                in: line,
                pattern: #"(?i)\bplease\s+(send|share|provide|attach|include|review|check|confirm|update|schedule|call|finish|complete|look into)\b\s*([^?.!]*)[?.!]?"#
            ) {
                return intent
            }
            if let intent = firstRegexIntent(
                in: line,
                pattern: #"(?i)\b(?:we|i)\s+need\s+([^?.!]*)[?.!]?"#,
                fixedVerb: "send"
            ) {
                return intent
            }
        }

        return nil
    }

    private func firstRegexIntent(in line: String, pattern: String, fixedVerb: String? = nil) -> RequestIntent? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: nsRange) else { return nil }

        if let fixedVerb {
            let object = substring(line, match.range(at: 1))
            return RequestIntent(verb: fixedVerb, object: clippedObject(object))
        }

        let verb = substring(line, match.range(at: 1)).lowercased()
        let object = match.numberOfRanges > 2 ? substring(line, match.range(at: 2)) : ""
        return RequestIntent(verb: verb, object: clippedObject(object))
    }

    private func salientPhrases(from context: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .nameType])
        tagger.string = context

        var phrases: [String] = []
        var current: [String] = []

        func flush() {
            guard !current.isEmpty else { return }
            let phrase = cleanSuggestion(current.joined(separator: " "))
            if phrase.split(whereSeparator: \.isWhitespace).count <= maxObjectWords,
               phrase.count >= 4,
               !isLowValuePhrase(phrase) {
                phrases.append(phrase)
            }
            current.removeAll()
        }

        tagger.enumerateTags(
            in: context.startIndex..<context.endIndex,
            unit: .word,
            scheme: .lexicalClass,
            options: [.omitWhitespace, .omitPunctuation]
        ) { tag, range in
            let token = String(context[range])
            if tag == .noun || tag == .adjective || tag == .personalName || tag == .placeName || tag == .organizationName {
                current.append(token)
            } else {
                flush()
            }
            return true
        }
        flush()

        var seen: Set<String> = []
        return phrases.filter { phrase in
            let key = phrase.lowercased()
            guard !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
    }

    private func clippedObject(_ object: String) -> String {
        let cleaned = cleanSuggestion(object)
        let words = cleaned.split(whereSeparator: \.isWhitespace)
        guard words.count > maxObjectWords else { return cleaned }
        return words.prefix(maxObjectWords).joined(separator: " ")
    }

    private func cleanLine(_ line: String) -> String {
        line
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^>+\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private func cleanSuggestion(_ suggestion: String) -> String {
        suggestion
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizedTail(_ text: String) -> String {
        let tail = text
            .suffix(120)
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9']+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(tail)
    }

    private func normalizedToken(_ text: String) -> String {
        text
            .lowercased()
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }

    private func typedVerbTail(_ tail: String, verb: String) -> Bool {
        endsWithAny(tail, [
            "i will \(verb)",
            "i'll \(verb)",
            "i can \(verb)",
            "will \(verb)",
            "can \(verb)",
            "please \(verb)",
            verb
        ])
    }

    private func typedObjectPrefixMatches(_ tail: String, objectPrefixWords: [String]) -> Bool {
        guard !objectPrefixWords.isEmpty else { return false }

        for count in stride(from: objectPrefixWords.count, through: 1, by: -1) {
            let suffix = objectPrefixWords.suffix(count).joined(separator: " ")
            if tail.hasSuffix(suffix) {
                return true
            }
        }

        return objectPrefixWords.contains { tail.hasSuffix($0) }
    }

    private func endsWithAny(_ text: String, _ suffixes: [String]) -> Bool {
        suffixes.contains { suffix in
            text == suffix || text.hasSuffix(" \(suffix)")
        }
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

    private func nextWord(from text: String, includeTrailingSpace: Bool) -> String {
        guard let first = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).first else {
            return ""
        }
        var value = String(first)
        if includeTrailingSpace, !value.hasSuffix(" ") {
            value.append(" ")
        }
        return value
    }

    private func substring(_ string: String, _ range: NSRange) -> String {
        guard range.location != NSNotFound,
              let swiftRange = Range(range, in: string) else {
            return ""
        }
        return String(string[swiftRange])
    }

    private func isLowValuePhrase(_ phrase: String) -> Bool {
        let lower = phrase.lowercased()
        let blocked: Set<String> = [
            "from", "subject", "sent", "message", "thread",
            "thanks", "please", "hello", "hi", "regards"
        ]
        return blocked.contains(lower)
    }
}

private struct RequestIntent: Sendable {
    var verb: String
    var object: String
}

private struct PartialSuggestion: Sendable {
    var text: String
    var continuesCurrentWord: Bool
}
