import Foundation

public struct ContextSectionBuilder: Sendable {
    public init() {}

    public func sections(
        snapshot: TextSnapshot,
        clipboardText: String?,
        windowText: String?,
        screenText: String?,
        personalizationText: String?
    ) -> [CompletionContextSection] {
        var sections: [CompletionContextSection] = []

        let quotedAfterCursor = replyContext(from: snapshot.afterCursor)
        if !quotedAfterCursor.isEmpty {
            sections.append(
                CompletionContextSection(
                    kind: .repliedMessage,
                    title: "Message being replied to",
                    text: quotedAfterCursor,
                    priority: 95
                )
            )
        }

        if let windowText {
            let classified = classifyWindowText(windowText, snapshot: snapshot)
            sections.append(contentsOf: classified)
        }

        if let clipboardText, !clipboardText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append(
                CompletionContextSection(
                    kind: .clipboard,
                    title: "Clipboard context",
                    text: clipboardText,
                    priority: 50
                )
            )
        }

        if let screenText, !screenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append(
                CompletionContextSection(
                    kind: .screen,
                    title: "Secondary visible screen text",
                    text: screenText,
                    priority: 20
                )
            )
        }

        if let personalizationText, !personalizationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append(
                CompletionContextSection(
                    kind: .writingExamples,
                    title: "Recent writing examples",
                    text: personalizationText,
                    priority: 10
                )
            )
        }

        return mergeAndSort(sections)
    }

    public func classifyWindowText(_ text: String, snapshot: TextSnapshot) -> [CompletionContextSection] {
        let lines = normalizedLines(text)
            .filter { !isSameAsFocusedDraft($0, snapshot: snapshot) }
        guard !lines.isEmpty else { return [] }

        let threadStart = lines.firstIndex(where: isReplyOrThreadLine)
        let threadLines: [String]
        let windowLines: [String]
        if let threadStart {
            threadLines = Array(lines[threadStart...])
            windowLines = Array(lines[..<threadStart])
        } else {
            threadLines = []
            windowLines = lines
        }
        var sections: [CompletionContextSection] = []

        if !threadLines.isEmpty {
            sections.append(
                CompletionContextSection(
                    kind: .repliedMessage,
                    title: "Message or thread being replied to",
                    text: threadLines.joined(separator: "\n"),
                    priority: 90
                )
            )
        }

        if !windowLines.isEmpty {
            sections.append(
                CompletionContextSection(
                    kind: .appWindow,
                    title: "Relevant app/window context",
                    text: windowLines.joined(separator: "\n"),
                    priority: 60
                )
            )
        }

        return sections
    }

    private func replyContext(from text: String) -> String {
        let lines = normalizedLines(text)
        guard !lines.isEmpty else { return "" }

        if let quoteStart = lines.firstIndex(where: isReplyOrThreadLine) {
            return lines[quoteStart...].joined(separator: "\n")
        }

        return ""
    }

    private func normalizedLines(_ text: String) -> [String] {
        var seen: Set<String> = []
        return text
            .components(separatedBy: .newlines)
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            }
            .filter { !$0.isEmpty && !isLikelyChromeNoise($0) }
            .filter { line in
                let key = line.lowercased()
                guard !seen.contains(key) else { return false }
                seen.insert(key)
                return true
            }
    }

    private func isSameAsFocusedDraft(_ line: String, snapshot: TextSnapshot) -> Bool {
        let focused = (snapshot.beforeCursor + snapshot.afterCursor)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !focused.isEmpty else { return false }
        return line == focused || focused.contains(line) && line.count > 24
    }

    private func isReplyOrThreadLine(_ line: String) -> Bool {
        let lower = line.lowercased()
        if lower.hasPrefix(">") { return true }
        if lower.hasPrefix("from:") || lower.hasPrefix("to:") || lower.hasPrefix("cc:") || lower.hasPrefix("subject:") || lower.hasPrefix("sent:") {
            return true
        }
        if lower.hasPrefix("de:") || lower.hasPrefix("para:") || lower.hasPrefix("assunto:") || lower.hasPrefix("enviado:") {
            return true
        }
        if lower.contains(" wrote:") || lower.contains(" escreveu:") {
            return true
        }
        if lower.range(of: #"^on .+ wrote:$"#, options: .regularExpression) != nil {
            return true
        }
        if lower.range(of: #"^em .+ escreveu:$"#, options: .regularExpression) != nil {
            return true
        }
        return false
    }

    private func isLikelyChromeNoise(_ line: String) -> Bool {
        let lower = line.lowercased()
        let blockedExact: Set<String> = [
            "b", "i", "u", "s",
            "bold", "italic", "underline",
            "regular", "helvetica", "untitled", "edited",
            "word", "full", "send", "archive", "reply", "forward",
            "inbox", "starred", "snoozed", "drafts", "compose",
            "trash", "delete", "more", "new message"
        ]
        if blockedExact.contains(lower) { return true }
        if line.range(of: #"^[\d\s.,:;|/\\\-–—_]+$"#, options: .regularExpression) != nil {
            return true
        }
        if line.count <= 2 && line.unicodeScalars.allSatisfy({ !CharacterSet.letters.contains($0) }) {
            return true
        }
        return false
    }

    private func mergeAndSort(_ sections: [CompletionContextSection]) -> [CompletionContextSection] {
        sections
            .map { section in
                CompletionContextSection(
                    kind: section.kind,
                    title: section.title,
                    text: clipped(section.text, maxCharacters: maxCharacters(for: section.kind)),
                    priority: section.priority
                )
            }
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    private func maxCharacters(for kind: CompletionContextKind) -> Int {
        switch kind {
        case .repliedMessage: 1_600
        case .conversationThread: 1_600
        case .appWindow: 1_200
        case .clipboard: 900
        case .screen: 900
        case .writingExamples: 1_000
        }
    }

    private func clipped(_ text: String, maxCharacters: Int) -> String {
        guard text.count > maxCharacters else { return text }
        return String(text.suffix(maxCharacters))
    }
}
