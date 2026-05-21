import LocalTypistCore
import Testing
@testable import LocalTypistApp

@MainActor
@Test
func inlineGeneratorUsesModelForInlinePath() async throws {
    let snapshot = TextSnapshot(
        bundleID: "com.apple.TextEdit",
        appName: "TextEdit",
        beforeCursor: "Thank you for",
        afterCursor: "",
        selectedRange: .init(location: 12, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [],
        customInstructions: "",
        maxLength: .long,
        mode: .inline
    )

    var modelWasCalled = false
    let result = try await ModelSuggestionGenerator().generate(
        envelope: envelope,
        includeTrailingSpace: true
    ) { _, _ in
        modelWasCalled = true
        return "your help today"
    }

    #expect(modelWasCalled == true)
    #expect(result.promptLength > 0)
    #expect(result.rankedCandidate?.candidate.displayText == "your help today")
}

@MainActor
@Test
func inlineGeneratorRejectsUIStateNoiseFromModel() async throws {
    let snapshot = TextSnapshot(
        bundleID: "com.apple.TextEdit",
        appName: "TextEdit",
        beforeCursor: "I am a xqz",
        afterCursor: "",
        selectedRange: .init(location: 10, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [],
        customInstructions: "",
        maxLength: .long,
        mode: .inline
    )

    let result = try await ModelSuggestionGenerator().generate(
        envelope: envelope,
        includeTrailingSpace: true
    ) { _, _ in
        "<code><input></code> is focused.\n\n"
    }

    #expect(result.rankedCandidate == nil)
    #expect(result.rejectedReasons.contains("0:repair") || result.rejectedReasons.contains("0:ui-state noise"))
}

@MainActor
@Test
func inlineGeneratorUsesModelForPartialWordContinuation() async throws {
    let snapshot = TextSnapshot(
        bundleID: "com.apple.TextEdit",
        appName: "TextEdit",
        beforeCursor: "This is awf",
        afterCursor: "",
        selectedRange: .init(location: 10, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [],
        customInstructions: "",
        maxLength: .long,
        mode: .inline
    )

    var modelWasCalled = false
    let result = try await ModelSuggestionGenerator().generate(
        envelope: envelope,
        includeTrailingSpace: true
    ) { _, _ in
        modelWasCalled = true
        return "ul"
    }

    #expect(modelWasCalled == true)
    #expect(result.rankedCandidate?.candidate.fullInsertText == "ul")
}

@MainActor
@Test
func inlineGeneratorKeepsReplyContextButDropsClipboardNoise() async throws {
    let snapshot = TextSnapshot(
        bundleID: "com.apple.mail",
        appName: "Mail",
        beforeCursor: "Sure, I will",
        afterCursor: "",
        selectedRange: .init(location: 12, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [
            CompletionContextSection(
                kind: .repliedMessage,
                title: "Message being replied to",
                text: "Can you send the updated invoice and packing list before noon?",
                priority: 95
            ),
            CompletionContextSection(
                kind: .clipboard,
                title: "Clipboard context",
                text: "Unrelated pasted note",
                priority: 50
            )
        ],
        customInstructions: "",
        maxLength: .long,
        mode: .inline
    )

    var capturedPrompt = ""
    let result = try await ModelSuggestionGenerator().generate(
        envelope: envelope,
        includeTrailingSpace: true
    ) { prompt, _ in
        capturedPrompt = prompt
        return "send the updated invoice"
    }

    #expect(capturedPrompt.contains("Message being replied to"))
    #expect(capturedPrompt.contains("updated invoice and packing list"))
    #expect(capturedPrompt.contains("Unrelated pasted note") == false)
    #expect(result.rankedCandidate?.candidate.displayText == "send the updated invoice")
}
