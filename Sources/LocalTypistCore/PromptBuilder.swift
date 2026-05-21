import Foundation

public struct PromptBuilder: Sendable {
    private let redactor = SensitiveTextRedactor()

    public init() {}

    public func candidateGenerationPrompt(for envelope: CompletionContextEnvelope) -> String {
        let before = sanitizedClipped(envelope.snapshot.beforeCursor, maxCharacters: 3_000)
        let after = sanitizedClipped(envelope.snapshot.afterCursor, maxCharacters: 900)
        let instructions = redactor
            .redacted(envelope.customInstructions)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let wordLabel = envelope.maxLength.rawValue == 1 ? "word" : "words"

        if envelope.mode == .inline,
           envelope.contextSections.isEmpty,
           instructions.isEmpty {
            return "\(before)[CURSOR]\(after)"
        }

        var sections: [String] = [
            """
            Predict what the user would naturally type immediately after <CURSOR>.
            Return exactly 3 different continuations separated by " || ".
            Each continuation must be at most \(envelope.maxLength.rawValue) \(wordLabel).
            If the last word before <CURSOR> is unfinished, start with the suffix that completes it, then continue with likely next words when useful.
            Prefer concrete nouns/actions from reply/thread/window context over generic filler.
            Do not repeat text that is already before or after <CURSOR>.
            Do not answer, explain, greet, apologize, or add labels/quotes/markdown.
            If there is no useful continuation, return an empty line.
            """,
            "Current app:\n\(envelope.snapshot.appName)"
        ]

        if !instructions.isEmpty {
            sections.append("Writing preferences:\n\(instructions)")
        }

        for section in envelope.orderedContextSections {
            let text = sanitizedClipped(section.text, maxCharacters: maxCharacters(for: section.kind))
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sections.append("\(section.title):\n\(text)")
            }
        }

        if !after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append("Draft text after cursor already present. Do not repeat it:\n\(after)")
        }

        sections.append("Draft with cursor:\n\(before)<CURSOR>\(after)")
        sections.append("Completions:")
        return sections.joined(separator: "\n\n")
    }

    public func candidateGenerationPrompt(for request: CompletionRequest) -> String {
        candidateGenerationPrompt(for: CompletionContextEnvelope(request: request))
    }

    public func prompt(for request: CompletionRequest) -> String {
        let before = sanitizedClipped(request.snapshot.beforeCursor, maxCharacters: 3_000)
        let after = sanitizedClipped(request.snapshot.afterCursor, maxCharacters: 900)
        let instructions = redactor
            .redacted(request.customInstructions)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let wordLabel = request.maxLength.rawValue == 1 ? "word" : "words"

        var sections: [String] = [
            """
            Complete this text with the next \(request.maxLength.rawValue) \(wordLabel) only.
            If the last word is unfinished, finish that word first.
            Continue the draft at the cursor; do not answer the draft, comment on it, or rewrite earlier text.
            Use context only to infer what the user is likely to type next.
            Do not copy any existing line from the draft or context.
            Return only the text to insert at the cursor. Do not use lists, numbering, quotes, HTML, XML, markdown, labels, or explanations.
            """,
            "Current app:\n\(request.snapshot.appName)"
        ]

        if !instructions.isEmpty {
            sections.append("Writing preferences:\n\(instructions)")
        }

        let contextSections = request.contextSections.isEmpty
            ? legacyContextSections(for: request)
            : request.contextSections.sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        for section in contextSections {
            let text = sanitizedClipped(section.text, maxCharacters: maxCharacters(for: section.kind))
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sections.append("\(section.title):\n\(text)")
            }
        }

        if !after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append("Draft text after cursor already present. Do not repeat it:\n\(after)")
        }

        sections.append("Draft text before cursor:\n\(before)")
        return sections.joined(separator: "\n\n")
    }

    private func legacyContextSections(for request: CompletionRequest) -> [CompletionContextSection] {
        var sections: [CompletionContextSection] = []
        if let clipboardText = request.clipboardText {
            sections.append(.init(kind: .clipboard, title: "Clipboard context", text: clipboardText, priority: 50))
        }
        if let windowText = request.windowText {
            sections.append(.init(kind: .appWindow, title: "Relevant app/window context", text: windowText, priority: 60))
        }
        if let screenText = request.screenText {
            sections.append(.init(kind: .screen, title: "Secondary visible screen text", text: screenText, priority: 20))
        }
        if let personalizationText = request.personalizationText {
            sections.append(.init(kind: .writingExamples, title: "Recent writing examples", text: personalizationText, priority: 10))
        }
        return sections.sorted { $0.priority > $1.priority }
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

    private func sanitizedClipped(_ text: String, maxCharacters: Int) -> String {
        clipped(redactor.redacted(text), maxCharacters: maxCharacters)
    }
}
