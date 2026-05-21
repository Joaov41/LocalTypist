import AppKit
import Foundation

public struct CompletionCandidateRepairer: Sendable {
    private let typoHeuristic = TypoHeuristic()
    private let wordCompletionProvider = WordCompletionProvider()

    public init() {}

    public func repaired(
        _ candidate: CompletionCandidate,
        beforeCursor: String,
        includeTrailingSpace: Bool
    ) -> CompletionCandidate? {
        guard candidate.kind == .completion,
              let currentWord = typoHeuristic.currentWord(in: beforeCursor),
              currentWord.text.count >= 2,
              currentWord.text.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }) else {
            return candidate
        }

        let insertion = candidate.fullInsertText
        let trimmedInsertion = insertion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmedInsertion.unicodeScalars.first,
              CharacterSet.letters.contains(first),
              let firstToken = firstWord(in: trimmedInsertion) else {
            return candidate
        }

        let combined = currentWord.text + firstToken
        if isRecognizedWord(combined) {
            guard wordCompletionProvider.acceptsCompletedWord(
                combined,
                prefixBeforeWord: currentWord.prefixBeforeWord
            ) else {
                return nil
            }
            let next = includeTrailingSpace ? firstToken + " " : firstToken
            return CompletionCandidate(
                displayText: candidate.displayText,
                fullInsertText: trimmedInsertion,
                nextWordInsertText: next
            )
        }

        if insertion.first?.isWhitespace == true,
           currentWord.text.count <= 3,
           !isCompleteShortWord(currentWord.text) {
            return nil
        }

        if insertion.first?.isWhitespace == true, !isRecognizedWord(currentWord.text) {
            return nil
        }

        if insertion.first?.isWhitespace != true, !isRecognizedWord(combined) {
            return nil
        }

        return candidate
    }

    private func firstWord(in text: String) -> String? {
        text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .punctuationCharacters)
    }

    private func isRecognizedWord(_ word: String) -> Bool {
        let range = NSRange(location: 0, length: word.utf16.count)
        let misspelled = NSSpellChecker.shared.checkSpelling(
            of: word,
            startingAt: 0,
            language: "en_US",
            wrap: false,
            inSpellDocumentWithTag: 0,
            wordCount: nil
        )
        return misspelled.location == NSNotFound || misspelled.length == 0 || misspelled.location >= range.length
    }

    private func isCompleteShortWord(_ word: String) -> Bool {
        let completeWords: Set<String> = [
            "am", "is", "are", "was", "can", "may", "had", "has",
            "the", "and", "but", "not", "you", "she", "him", "her",
            "we", "it", "to", "of", "in", "on", "at", "by", "my",
            "our", "his", "so", "as", "if", "or", "no", "for",
            "all", "any", "one", "two", "who", "how", "why", "get",
            "got", "let", "put", "out", "use"
        ]
        return completeWords.contains(word.lowercased())
    }
}
