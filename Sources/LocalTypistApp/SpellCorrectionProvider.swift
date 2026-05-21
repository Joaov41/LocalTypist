import AppKit
import Foundation
import LocalTypistCore

struct SpellCorrectionProvider {
    func candidate(beforeCursor: String) -> CompletionCandidate? {
        guard let target = spellingTarget(in: beforeCursor),
              let replacement = replacement(for: target.word) else {
            return nil
        }

        let casedReplacement = matchCapitalization(of: target.word, replacement: replacement)
        let fullReplacement = casedReplacement + target.trailingText

        return CompletionCandidate(
            displayText: casedReplacement,
            fullInsertText: fullReplacement,
            nextWordInsertText: fullReplacement,
            kind: .spellingFix,
            sourceText: target.sourceText
        )
    }

    func currentWordCandidate(beforeCursor: String) -> CompletionCandidate? {
        guard let cursorWord = TypoHeuristic().currentWord(in: beforeCursor),
              cursorWord.text.count >= 3,
              cursorWord.text.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }),
              let replacement = replacement(for: cursorWord.text) else {
            return nil
        }

        let casedReplacement = matchCapitalization(of: cursorWord.text, replacement: replacement)
        return CompletionCandidate(
            displayText: casedReplacement,
            fullInsertText: casedReplacement,
            nextWordInsertText: casedReplacement,
            kind: .spellingFix,
            sourceText: cursorWord.text
        )
    }

    private func spellingTarget(in beforeCursor: String) -> SpellingTarget? {
        guard let completed = trailingCompletedWord(in: beforeCursor),
              completed.word.count >= 3,
              completed.word.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }) else {
            return nil
        }

        return completed
    }

    private func trailingCompletedWord(in text: String) -> SpellingTarget? {
        guard let last = text.unicodeScalars.last,
              CharacterSet.whitespacesAndNewlines.contains(last) else {
            return nil
        }

        let trailingScalars = text.unicodeScalars.reversed().prefix {
            CharacterSet.whitespacesAndNewlines.contains($0)
        }
        let trailingText = String(String.UnicodeScalarView(trailingScalars.reversed()))
        let withoutTrailing = String(text.dropLast(trailingText.count))

        var start = withoutTrailing.endIndex
        while start > withoutTrailing.startIndex {
            let previous = withoutTrailing.index(before: start)
            if withoutTrailing[previous].unicodeScalars.contains(where: {
                CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).contains($0)
            }) {
                break
            }
            start = previous
        }

        let word = String(withoutTrailing[start...])
        guard !word.isEmpty else { return nil }
        return SpellingTarget(word: word, sourceText: word + trailingText, trailingText: trailingText)
    }

    private func replacement(for word: String) -> String? {
        if let common = commonTypoCorrections[word.lowercased()] {
            return common
        }

        guard word.count >= 4 else { return nil }

        let wordRange = NSRange(location: 0, length: word.utf16.count)
        let distanceLimit = editDistanceLimit(for: word)
        let misspelledRange = NSSpellChecker.shared.checkSpelling(
            of: word,
            startingAt: 0,
            language: nil,
            wrap: false,
            inSpellDocumentWithTag: 0,
            wordCount: nil
        )

        guard misspelledRange.location == 0, misspelledRange.length == wordRange.length else {
            return nil
        }

        return NSSpellChecker.shared
            .guesses(forWordRange: wordRange, in: word, language: nil, inSpellDocumentWithTag: 0)?
            .lazy
            .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: {
                !$0.isEmpty &&
                $0.count >= 2 &&
                $0.unicodeScalars.allSatisfy { CharacterSet.letters.contains($0) } &&
                $0.localizedCaseInsensitiveCompare(word) != .orderedSame &&
                editDistance(word.lowercased(), $0.lowercased(), limit: distanceLimit) <= distanceLimit
            })
    }

    private let commonTypoCorrections: [String: String] = [
        "jist": "just",
        "workd": "word",
        "sugestion": "suggestion",
        "sugget": "suggest",
        "suggets": "suggests",
        "suggeting": "suggesting",
        "suggetsing": "suggesting",
        "whic": "which",
        "becasue": "because",
        "teh": "the",
        "recieve": "receive",
        "wierd": "weird",
        "aur": "auto"
    ]

    private func editDistanceLimit(for word: String) -> Int {
        word.count >= 8 ? 3 : 2
    }

    private func matchCapitalization(of original: String, replacement: String) -> String {
        guard let first = original.first else { return replacement }

        if original == original.uppercased() {
            return replacement.uppercased()
        }

        if String(first) == String(first).uppercased() {
            return replacement.prefix(1).uppercased() + String(replacement.dropFirst())
        }

        return replacement
    }

    private func editDistance(_ lhs: String, _ rhs: String, limit: Int) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if abs(a.count - b.count) > limit { return limit + 1 }

        var previous = Array(0...b.count)
        for (i, left) in a.enumerated() {
            var current = [i + 1]
            var rowMinimum = current[0]
            for (j, right) in b.enumerated() {
                let cost = left == right ? 0 : 1
                let value = min(previous[j + 1] + 1, current[j] + 1, previous[j] + cost)
                current.append(value)
                rowMinimum = min(rowMinimum, value)
            }
            if rowMinimum > limit { return limit + 1 }
            previous = current
        }
        return previous[b.count]
    }
}

private struct SpellingTarget {
    var word: String
    var sourceText: String
    var trailingText: String
}
