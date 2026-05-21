import Foundation

public struct TypoHeuristic: Sendable {
    public init() {}

    public func shouldSuppressCompletion(beforeCursor: String) -> Bool {
        guard let current = currentWord(in: beforeCursor)?.text else { return false }
        guard current.count >= 4 else { return false }

        let repeated = current.unicodeScalars.windows(ofCount: 3).contains { window in
            Set(window).count == 1
        }

        let hasTooManyConsonants = current
            .lowercased()
            .unicodeScalars
            .filter { CharacterSet.letters.contains($0) }
            .split(whereSeparator: { "aeiouáéíóúàèìòùâêîôûãõäëïöü".unicodeScalars.contains($0) })
            .contains { $0.count >= 5 }

        return repeated || hasTooManyConsonants
    }

    public func currentWord(in text: String) -> CursorWord? {
        let separators = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        guard let last = text.unicodeScalars.last, !separators.contains(last) else {
            return nil
        }

        var start = text.endIndex
        while start > text.startIndex {
            let previous = text.index(before: start)
            if text[previous].unicodeScalars.contains(where: { separators.contains($0) }) {
                break
            }
            start = previous
        }

        let prefix = String(text[..<start])
        let word = String(text[start...])
        guard !word.isEmpty else { return nil }
        return CursorWord(
            text: word,
            prefixBeforeWord: prefix,
            utf16Start: prefix.utf16.count,
            utf16Length: word.utf16.count
        )
    }
}

public struct CursorWord: Equatable, Sendable {
    public var text: String
    public var prefixBeforeWord: String
    public var utf16Start: Int
    public var utf16Length: Int

    public init(text: String, prefixBeforeWord: String, utf16Start: Int, utf16Length: Int) {
        self.text = text
        self.prefixBeforeWord = prefixBeforeWord
        self.utf16Start = utf16Start
        self.utf16Length = utf16Length
    }
}

private extension Sequence {
    func windows(ofCount count: Int) -> [[Element]] {
        var result: [[Element]] = []
        var window: [Element] = []
        for element in self {
            window.append(element)
            if window.count == count {
                result.append(window)
                window.removeFirst()
            }
        }
        return result
    }
}
