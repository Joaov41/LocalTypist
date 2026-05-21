import AppKit
import Foundation
import NaturalLanguage

public struct WordCompletionProvider: Sendable {
    private let typoHeuristic = TypoHeuristic()
    private static let spellCheckerLock = NSLock()

    public init() {}

    func acceptsCompletedWord(_ word: String, prefixBeforeWord: String) -> Bool {
        let expectation = expectation(prefixBeforeWord: prefixBeforeWord)
        guard expectation != .general else { return true }

        let lowerWord = word.lowercased()
        let lexicalClass = lexicalClass(
            forCandidate: word,
            prefixBeforeWord: prefixBeforeWord
        )
        return expectationScore(
            word: lowerWord,
            lexicalClass: lexicalClass,
            expectation: expectation
        ) >= 0
    }

    public func candidate(beforeCursor: String, includeTrailingSpace: Bool) -> CompletionCandidate? {
        guard let cursorWord = typoHeuristic.currentWord(in: beforeCursor),
              cursorWord.text.count >= 2,
              cursorWord.text.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }) else {
            return nil
        }

        let partial = cursorWord.text
        let range = NSRange(location: cursorWord.utf16Start, length: cursorWord.utf16Length)
        let completions = Self.spellCheckerLock.withLock {
            NSSpellChecker.shared.completions(
                forPartialWordRange: range,
                in: beforeCursor,
                language: nil,
                inSpellDocumentWithTag: 0
            ) ?? []
        }
        let cleanedCompletions = completions
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if isAlreadyCompleteWord(partial, completions: cleanedCompletions) {
            return nil
        }

        let expectation = expectation(prefixBeforeWord: cursorWord.prefixBeforeWord)
        let scored = cleanedCompletions
            .enumerated()
            .map { index, word in
                (
                    index: index,
                    word: word
                )
            }
            .filter { entry in
                entry.word.count > partial.count &&
                entry.word.unicodeScalars.allSatisfy { CharacterSet.letters.contains($0) } &&
                entry.word.lowercased().hasPrefix(partial.lowercased())
            }
            .map { entry in
                (
                    word: entry.word,
                    score: score(
                        word: entry.word,
                        partial: partial,
                        prefixBeforeWord: cursorWord.prefixBeforeWord,
                        expectation: expectation,
                        systemRank: entry.index
                    )
                )
            }
            .filter { partial.count >= 3 || $0.score >= 4 }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                if lhs.word.count != rhs.word.count { return lhs.word.count < rhs.word.count }
                return lhs.word.localizedCaseInsensitiveCompare(rhs.word) == .orderedAscending
            }
        guard let word = scored.first?.word else {
            return nil
        }

        let suffixStart = word.index(word.startIndex, offsetBy: partial.count)
        var suffix = String(word[suffixStart...])
        guard !suffix.isEmpty else { return nil }
        suffix = matchCapitalization(of: partial, suffix: suffix)

        let nextWord = includeTrailingSpace ? suffix + " " : suffix
        return CompletionCandidate(
            displayText: suffix,
            fullInsertText: suffix,
            nextWordInsertText: nextWord
        )
    }

    private func isAlreadyCompleteWord(_ partial: String, completions: [String]) -> Bool {
        guard partial.count >= 3,
              let first = completions.first else {
            return false
        }
        return first.localizedCaseInsensitiveCompare(partial) == .orderedSame
    }

    private func matchCapitalization(of partial: String, suffix: String) -> String {
        if partial == partial.uppercased() {
            return suffix.uppercased()
        }
        return suffix
    }

    private func score(
        word: String,
        partial: String,
        prefixBeforeWord: String,
        expectation: CompletionExpectation,
        systemRank: Int
    ) -> Int {
        var score = 0
        let lowerWord = word.lowercased()
        let lowerPartial = partial.lowercased()
        let lexicalClass = lexicalClass(
            forCandidate: word,
            prefixBeforeWord: prefixBeforeWord
        )

        if word.count == partial.count + 1 { score += 1 }
        if lowerPartial.count >= 3 {
            score += max(0, 6 - min(systemRank, 6))
        } else if expectation != .general {
            score += max(0, 3 - min(systemRank, 3))
        }

        score += expectationScore(
            word: lowerWord,
            lexicalClass: lexicalClass,
            expectation: expectation
        )

        if lowerWord.hasSuffix("ing"),
           lowerPartial.count <= 2,
           expectation != .gerund,
           expectation != .progressiveVerb {
            score -= 5
        }
        return score
    }

    private func expectationScore(
        word: String,
        lexicalClass: NLTag?,
        expectation: CompletionExpectation
    ) -> Int {
        switch expectation {
        case .predicateDescription:
            if preferredPredicateAdjectives.contains(word) { return 22 }
            if lexicalClass == .adjective { return 18 }
            if lexicalClass == .adverb { return 10 }
            if lexicalClass == .verb { return word.hasSuffix("ing") ? -6 : -3 }
            if lexicalClass == .noun { return -4 }
            return 2
        case .progressiveVerb:
            if lexicalClass == .verb, word.hasSuffix("ing") { return 18 }
            if lexicalClass == .verb { return 8 }
            if lexicalClass == .adjective { return 4 }
            return 0
        case .gerund:
            if word.hasSuffix("ing") { return 18 }
            if lexicalClass == .verb { return 8 }
            return 0
        case .nounPhrase:
            if lexicalClass == .noun { return 14 }
            if lexicalClass == .adjective { return 10 }
            if lexicalClass == .verb, word.hasSuffix("ing") { return 2 }
            return 0
        case .general:
            return 0
        }
    }

    private let preferredPredicateAdjectives: Set<String> = [
        "awesome", "amazing", "excellent", "great", "good", "nice",
        "mad", "angry", "crazy", "sad", "happy", "sick", "tired"
    ]

    private func expectation(prefixBeforeWord: String) -> CompletionExpectation {
        let words = prefixBeforeWord
            .lowercased()
            .split { !$0.isLetter }
        guard let previous = words.last else { return .general }
        let subject = words.dropLast().last
        let tokenBeforeSubject = words.dropLast(2).last

        let determiners: Set<Substring> = [
            "a", "an", "the", "this", "that", "these", "those",
            "my", "your", "his", "her", "our", "their", "its"
        ]
        if determiners.contains(previous) {
            return .nounPhrase
        }

        let progressiveAuxiliaries: Set<Substring> = ["am"]
        if progressiveAuxiliaries.contains(previous) {
            return .progressiveVerb
        }

        let intensifiers: Set<Substring> = [
            "so", "very", "really", "pretty", "quite", "too",
            "extremely", "incredibly", "absolutely", "completely",
            "totally", "rather", "fairly", "especially", "super"
        ]
        if intensifiers.contains(previous) {
            return .predicateDescription
        }

        let beVerbs: Set<Substring> = ["is", "are", "was", "were", "be", "been", "being"]
        if beVerbs.contains(previous) {
            let personalSubjects: Set<Substring> = ["i", "you", "we", "they", "he", "she"]
            if let subject, personalSubjects.contains(subject) {
                return .progressiveVerb
            }
            return .predicateDescription
        }

        let predicateVerbs: Set<Substring> = [
            "seems", "seem", "looks", "look", "feels", "feel", "sounds", "sound",
            "became", "becomes", "remain", "remains"
        ]
        if predicateVerbs.contains(previous) {
            return .predicateDescription
        }

        let gerundTriggers: Set<Substring> = [
            "me", "you", "him", "her", "them", "us",
            "myself", "yourself", "himself", "herself", "ourselves", "themselves"
        ]
        if gerundTriggers.contains(previous) {
            let causativeVerbs: Set<Substring> = [
                "make", "makes", "made", "making",
                "drive", "drives", "drove", "driving",
                "leave", "leaves", "left", "leaving"
            ]
            if let subject, causativeVerbs.contains(subject) {
                return .predicateDescription
            }
            if let tokenBeforeSubject, causativeVerbs.contains(tokenBeforeSubject) {
                return .predicateDescription
            }
            return .gerund
        }

        return .general
    }

    private func lexicalClass(forCandidate candidate: String, prefixBeforeWord: String) -> NLTag? {
        let context = recentWords(from: prefixBeforeWord, maxCount: 5)
        let text = context.isEmpty ? candidate : "\(context) \(candidate)"
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text

        var lastTag: NLTag?
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex,
            unit: .word,
            scheme: .lexicalClass,
            options: [.omitWhitespace, .omitPunctuation]
        ) { tag, range in
            _ = range
            lastTag = tag
            return true
        }
        return lastTag
    }

    private func recentWords(from text: String, maxCount: Int) -> String {
        text.split { !$0.isLetter }
            .suffix(maxCount)
            .joined(separator: " ")
    }
}

private enum CompletionExpectation: Equatable, Sendable {
    case general
    case predicateDescription
    case progressiveVerb
    case gerund
    case nounPhrase
}
