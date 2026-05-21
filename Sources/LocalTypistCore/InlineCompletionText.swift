import Foundation

public enum InlineCompletionText {
    public static func cursorPrompt(prefix: String, suffix: String) -> String {
        "\(prefix)[CURSOR]\(suffix)"
    }

    public static func normalize(_ rawText: String) -> String {
        var text = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        text = stripCodeFence(from: text)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        text = stripSurroundingQuotes(from: text)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return text
    }

    public static func nextWordInsertText(from completion: String, includeTrailingSpace: Bool) -> String {
        guard !completion.isEmpty else { return "" }

        var index = completion.startIndex
        while index < completion.endIndex, completion[index].isWhitespace {
            index = completion.index(after: index)
        }

        guard index < completion.endIndex else { return completion }

        var end = index
        while end < completion.endIndex, !completion[end].isWhitespace {
            end = completion.index(after: end)
        }

        if includeTrailingSpace {
            while end < completion.endIndex, completion[end].isWhitespace {
                end = completion.index(after: end)
            }
            var insertText = String(completion[..<end])
            if !insertText.lastIsWhitespace {
                insertText.append(" ")
            }
            return insertText
        }

        return String(completion[..<end])
    }

    public static func insertText(_ completion: String, after prefix: String) -> String {
        guard needsLeadingSpace(completion: completion, prefix: prefix) else {
            return completion
        }
        return " " + completion
    }

    public static func needsLeadingSpace(completion: String, prefix: String) -> Bool {
        guard let first = completion.first,
              let last = prefix.last else {
            return false
        }
        return (first.isLetter || first.isNumber) && (last.isLetter || last.isNumber)
    }

    public static func isUsableCompletion(_ completion: String, prefix: String, suffix: String) -> Bool {
        let trimmed = completion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !trimmed.contains("[CURSOR]"),
              !trimmed.contains("<CURSOR>") else {
            return false
        }

        let lowercased = trimmed.lowercased()
        guard !lowercased.hasPrefix("text:"),
              !lowercased.hasPrefix("completion:") else {
            return false
        }

        let currentLine = prefix
            .components(separatedBy: .newlines)
            .last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let prefixTrimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffixTrimmed = suffix.trimmingCharacters(in: .whitespacesAndNewlines)

        if !currentLine.isEmpty,
           trimmed.localizedCaseInsensitiveCompare(currentLine) == .orderedSame {
            return false
        }
        if !prefixTrimmed.isEmpty,
           trimmed.localizedCaseInsensitiveCompare(prefixTrimmed) == .orderedSame {
            return false
        }
        if !suffixTrimmed.isEmpty,
           trimmed.localizedCaseInsensitiveCompare(suffixTrimmed) == .orderedSame {
            return false
        }

        return true
    }

    private static func stripCodeFence(from text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        guard let first = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              first.hasPrefix("```") else {
            return text
        }

        var body = Array(lines.dropFirst())
        if let last = body.last?.trimmingCharacters(in: .whitespacesAndNewlines),
           last.hasPrefix("```") {
            body.removeLast()
        }
        return body.joined(separator: "\n")
    }

    private static func stripSurroundingQuotes(from text: String) -> String {
        guard text.count >= 2,
              let first = text.first,
              let last = text.last else {
            return text
        }

        let pairs: [(Character, Character)] = [
            ("\"", "\""),
            ("'", "'"),
            ("`", "`")
        ]

        guard pairs.contains(where: { $0 == (first, last) }) else {
            return text
        }

        return String(text.dropFirst().dropLast())
    }
}

private extension String {
    var lastIsWhitespace: Bool {
        last?.isWhitespace == true
    }
}
