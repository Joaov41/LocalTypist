import CoreGraphics
import Foundation
import LocalTypistCore
import Testing

@Test
func stripsLabelsAndLimitsWords() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "Completion: is a concise continuation with extras",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.fullInsertText == "is a concise continuation")
    #expect(candidate?.nextWordInsertText == "is ")
}

@Test
func stripsContinuationLabelsAndPromptEchoLines() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "Text before cursor:\nContinuation: happy to help with this.",
        beforeCursor: "I am",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "happy to help with")
    #expect(candidate?.fullInsertText == " happy to help with")
}

@Test
func rejectsAssistantStyleResponses() {
    let processor = CompletionPostProcessor()

    #expect(processor.candidate(
        from: "As an AI, I cannot continue this.",
        maxLength: .medium,
        includeTrailingSpace: true
    ) == nil)
}

@Test
func rejectsEngineSelfDescriptionResponses() {
    let processor = CompletionPostProcessor()

    #expect(processor.candidate(
        from: "You are a text completion engine.",
        maxLength: .medium,
        includeTrailingSpace: true
    ) == nil)

    #expect(processor.candidate(
        from: "You are an inline text completion engine.",
        maxLength: .medium,
        includeTrailingSpace: true
    ) == nil)
}

@Test
func stripsRepeatedPromptEchoFromCompletion() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "Thank you for your help today",
        beforeCursor: "Thank you for",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "your help today")
    #expect(candidate?.fullInsertText == " your help today")
    #expect(candidate?.nextWordInsertText == " your ")
}

@Test
func stripsCompletionOverlapWithTextAfterCursor() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "the invoice when ready",
        beforeCursor: "Please send me",
        afterCursor: " when ready",
        maxLength: .medium,
        includeTrailingSpace: false
    )

    #expect(candidate?.displayText == "the invoice")
    #expect(candidate?.fullInsertText == " the invoice")
    #expect(candidate?.nextWordInsertText == " the")
}

@Test
func rejectsCompletionThatOnlyDuplicatesTextAfterCursor() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "when ready",
        beforeCursor: "Please send me",
        afterCursor: " when ready",
        maxLength: .medium,
        includeTrailingSpace: false
    )

    #expect(candidate == nil)
}

@Test
func stripsModelMarkupArtifacts() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "<b>1</b> for your letter.",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.fullInsertText == "for your letter.")
    #expect(candidate?.nextWordInsertText == "for ")
}

@Test
func insertsSeparatorWhenCompletionFollowsAWord() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "I am happy to help.",
        beforeCursor: "Thank you for the email",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "I am happy to")
    #expect(candidate?.fullInsertText == " I am happy to")
    #expect(candidate?.nextWordInsertText == " I ")
}

@Test
func completesCurrentPartialWordFromFullWord() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "awful",
        beforeCursor: "This is awf",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "ul")
    #expect(candidate?.fullInsertText == "ul")
    #expect(candidate?.nextWordInsertText == "ul ")
}

@Test
func completesCurrentPartialWordWhenModelEchoesContext() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "This is awful",
        beforeCursor: "This is awf",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "ul")
    #expect(candidate?.fullInsertText == "ul")
    #expect(candidate?.nextWordInsertText == "ul ")
}

@Test
func completesCurrentPartialWordAndKeepsFollowingWords() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "suggestions are ready",
        beforeCursor: "The sug",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "gestions are ready")
    #expect(candidate?.fullInsertText == "gestions are ready")
    #expect(candidate?.nextWordInsertText == "gestions ")
}

@Test
func doesNotExtendCompleteWordBeforeExistingWhitespaceText() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "removed",
        beforeCursor: "should i remove",
        afterCursor: " the context from the",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate == nil)
}

@Test
func doesNotInsertSeparatorBeforePunctuation() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: ", and I will follow up.",
        beforeCursor: "Thanks",
        maxLength: .medium,
        includeTrailingSpace: false
    )

    #expect(candidate?.fullInsertText == ", and I will")
    #expect(candidate?.nextWordInsertText == ",")
}

@Test
func usesFirstNonEmptyModelLine() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "\n\nCompletion: happy to help with this.",
        beforeCursor: "I am",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "happy to help with")
    #expect(candidate?.fullInsertText == " happy to help with")
}

@Test
func skipsEmptyCompletionLabelLine() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "\nCompletion:\nhappy to help with this.",
        beforeCursor: "I am",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "happy to help with")
    #expect(candidate?.fullInsertText == " happy to help with")
}

@Test
func rejectsPromptEchoCursorLabels() {
    let processor = CompletionPostProcessor()

    #expect(processor.candidate(
        from: "Draft with cursor:",
        beforeCursor: "This app is",
        maxLength: .medium,
        includeTrailingSpace: true
    ) == nil)
    #expect(processor.candidate(
        from: "Ask for follow-up changes<CURSOR>",
        beforeCursor: "This app is",
        maxLength: .medium,
        includeTrailingSpace: true
    ) == nil)
    #expect(processor.candidate(
        from: "Completions:",
        beforeCursor: "This app is",
        maxLength: .medium,
        includeTrailingSpace: true
    ) == nil)
}

@Test
func stripsModelListAndPlaceholderArtifacts() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "1. ........................ I am happy to help.",
        maxLength: .medium,
        includeTrailingSpace: true
    )

    #expect(candidate?.fullInsertText == "I am happy to")
    #expect(candidate?.nextWordInsertText == "I ")
}

@Test
func rejectsEchoedTypingHistoryLine() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "- [TextEdit] This is so awful",
        beforeCursor: "This app is",
        maxLength: .long,
        includeTrailingSpace: true
    )

    #expect(candidate == nil)
}

@Test
func rejectsPunctuationOnlyCompletions() {
    let processor = CompletionPostProcessor()

    #expect(processor.candidate(from: ".", maxLength: .medium, includeTrailingSpace: true) == nil)
    #expect(processor.candidate(from: "...", maxLength: .medium, includeTrailingSpace: true) == nil)
    #expect(processor.candidate(from: "!", maxLength: .medium, includeTrailingSpace: true) == nil)
    #expect(processor.candidate(from: "4", maxLength: .medium, includeTrailingSpace: true) == nil)
}

@Test
func rejectsLowercaseAlphaNumericGarbage() {
    let processor = CompletionPostProcessor()

    #expect(processor.candidate(
        from: "it make4",
        beforeCursor: "This app is so awful",
        maxLength: .medium,
        includeTrailingSpace: true
    ) == nil)
}

@Test
func allowsAcronymLikeAlphaNumericTokens() {
    let processor = CompletionPostProcessor()

    #expect(processor.candidate(
        from: "Q4 update",
        beforeCursor: "Please send the",
        maxLength: .medium,
        includeTrailingSpace: true
    )?.displayText == "Q4 update")
    #expect(processor.candidate(
        from: "GPT5 summary",
        beforeCursor: "Please send the",
        maxLength: .medium,
        includeTrailingSpace: true
    )?.displayText == "GPT5 summary")
    #expect(processor.candidate(
        from: "B2B invoice",
        beforeCursor: "Please send the",
        maxLength: .medium,
        includeTrailingSpace: true
    )?.displayText == "B2B invoice")
}

@Test
func decodesBasicEntitiesFromModelOutput() {
    let processor = CompletionPostProcessor()
    let candidate = processor.candidate(
        from: "&quot;your help &amp; time&quot;",
        maxLength: .medium,
        includeTrailingSpace: false
    )

    #expect(candidate?.fullInsertText == "your help & time")
    #expect(candidate?.nextWordInsertText == "your")
}

@Test
func buildsPromptWithCursorContext() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Test",
        appName: "Test",
        beforeCursor: "Please send me",
        afterCursor: " when ready",
        selectedRange: .init(location: 14, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let request = CompletionRequest(
        snapshot: snapshot,
        clipboardText: "invoice context",
        windowText: "window context",
        screenText: "visible screen context",
        personalizationText: "recent writing style",
        customInstructions: "Use concise language.",
        maxLength: .short,
        mode: .inline
    )

    let prompt = PromptBuilder().prompt(for: request)
    #expect(prompt.contains("Please send me"))
    #expect(prompt.contains("when ready"))
    #expect(prompt.contains("invoice context"))
    #expect(prompt.contains("window context"))
    #expect(prompt.contains("visible screen context"))
    #expect(prompt.contains("recent writing style"))
    #expect(prompt.contains("Complete this text with the next 1 word only."))
    #expect(prompt.contains("Current app:\nTest"))
    #expect(prompt.contains("Draft text after cursor already present. Do not repeat it:"))
    #expect(prompt.hasSuffix("Draft text before cursor:\nPlease send me"))
}

@Test
func contextBuilderPromotesQuotedReplyContextAfterCursor() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Thanks, I can send",
        afterCursor: """

        On May 20, Maria wrote:
        > Can you send the updated invoice and packing list?
        > We need it before noon.
        """,
        selectedRange: .init(location: 18, length: 0),
        caretFrame: nil,
        isSecureField: false
    )

    let sections = ContextSectionBuilder().sections(
        snapshot: snapshot,
        clipboardText: nil,
        windowText: nil,
        screenText: nil,
        personalizationText: nil
    )

    #expect(sections.first?.kind == .repliedMessage)
    #expect(sections.first?.title == "Message being replied to")
    #expect(sections.first?.text.contains("updated invoice and packing list") == true)
}

@Test
func contextBuilderKeepsEmailBodyWithThreadHeaders() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Sure, I will",
        afterCursor: "",
        selectedRange: .init(location: 12, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let windowText = """
    Inbox
    Reply
    Compose
    To: john@example.com
    From: Maria <maria@example.com>
    Subject: Updated invoice
    Can you send the updated invoice and packing list?
    We need it before noon.
    """

    let sections = ContextSectionBuilder().sections(
        snapshot: snapshot,
        clipboardText: nil,
        windowText: windowText,
        screenText: nil,
        personalizationText: nil
    )

    let replySection = sections.first { $0.kind == .repliedMessage }
    #expect(replySection?.text.contains("From: Maria") == true)
    #expect(replySection?.text.contains("Can you send the updated invoice") == true)
    #expect(replySection?.text.contains("We need it before noon.") == true)
    #expect(replySection?.text.contains("Inbox") == false)
}

@Test
func contextualSuggestionUsesReplyRequestAction() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Sure, I will",
        afterCursor: "",
        selectedRange: .init(location: 12, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let request = CompletionRequest(
        snapshot: snapshot,
        clipboardText: nil,
        contextSections: [
            CompletionContextSection(
                kind: .repliedMessage,
                title: "Message being replied to",
                text: "Can you send the updated invoice and packing list? We need it before noon.",
                priority: 95
            )
        ],
        customInstructions: "",
        maxLength: .long,
        mode: .inline
    )

    let candidate = ContextualSuggestionProvider().candidate(for: request, includeTrailingSpace: true)

    #expect(candidate?.displayText == "send the updated invoice and packing list")
    #expect(candidate?.fullInsertText == " send the updated invoice and packing list")
    #expect(candidate?.nextWordInsertText == " send ")
}

@Test
func contextualSuggestionUsesReplyRequestObjectAfterVerb() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Sure, I will send",
        afterCursor: "",
        selectedRange: .init(location: 17, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let request = CompletionRequest(
        snapshot: snapshot,
        clipboardText: nil,
        contextSections: [
            CompletionContextSection(
                kind: .repliedMessage,
                title: "Message being replied to",
                text: "Could you send the updated invoice and packing list?",
                priority: 95
            )
        ],
        customInstructions: "",
        maxLength: .long,
        mode: .inline
    )

    let candidate = ContextualSuggestionProvider().candidate(for: request, includeTrailingSpace: true)

    #expect(candidate?.displayText == "the updated invoice and packing list")
    #expect(candidate?.fullInsertText == " the updated invoice and packing list")
    #expect(candidate?.nextWordInsertText == " the ")
}

@Test
func contextualSuggestionCompletesPartialObjectAndKeepsFollowingWords() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Sure, I will send the invo",
        afterCursor: "",
        selectedRange: .init(location: 26, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let request = CompletionRequest(
        snapshot: snapshot,
        clipboardText: nil,
        contextSections: [
            CompletionContextSection(
                kind: .repliedMessage,
                title: "Message being replied to",
                text: "Could you send the updated invoice and packing list?",
                priority: 95
            )
        ],
        customInstructions: "",
        maxLength: .medium,
        mode: .inline
    )

    let candidate = ContextualSuggestionProvider().candidate(for: request, includeTrailingSpace: true)

    #expect(candidate?.displayText == "ice and packing list")
    #expect(candidate?.fullInsertText == "ice and packing list")
    #expect(candidate?.nextWordInsertText == "ice ")
}

@Test
func contextualSuggestionLimitsToConfiguredLengthAndTrimsDanglingConnector() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Sure, I will send",
        afterCursor: "",
        selectedRange: .init(location: 17, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let request = CompletionRequest(
        snapshot: snapshot,
        clipboardText: nil,
        contextSections: [
            CompletionContextSection(
                kind: .repliedMessage,
                title: "Message being replied to",
                text: "Could you send the updated invoice and packing list?",
                priority: 95
            )
        ],
        customInstructions: "",
        maxLength: .medium,
        mode: .inline
    )

    let candidate = ContextualSuggestionProvider().candidate(for: request, includeTrailingSpace: true)

    #expect(candidate?.displayText == "the updated invoice")
    #expect(candidate?.fullInsertText == " the updated invoice")
    #expect(candidate?.nextWordInsertText == " the ")
}

@Test
func localWordCompletionUsesContextForGerundSuffix() {
    let candidate = WordCompletionProvider().candidate(
        beforeCursor: "This is just me sa",
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "ying")
    #expect(candidate?.fullInsertText == "ying")
    #expect(candidate?.nextWordInsertText == "ying ")
}

@Test
func localWordCompletionUsesPredicateAfterCausativeVerb() {
    let candidate = WordCompletionProvider().candidate(
        beforeCursor: "This app is so awful it makes me ma",
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "d")
    #expect(candidate?.fullInsertText == "d")
    #expect(candidate?.nextWordInsertText == "d ")
}

@Test
func localWordCompletionDoesNotPreferAwningAfterIs() {
    let candidate = WordCompletionProvider().candidate(
        beforeCursor: "This is aw",
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "esome")
    #expect(candidate?.fullInsertText == "esome")
    #expect(candidate?.nextWordInsertText == "esome ")
}

@Test
func localWordCompletionUsesIntensifierContextEvenWithEarlierTypo() {
    let candidate = WordCompletionProvider().candidate(
        beforeCursor: "This os so aw",
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "esome")
    #expect(candidate?.fullInsertText == "esome")
}

@Test
func localWordCompletionUsesPredicateContext() {
    let candidate = WordCompletionProvider().candidate(
        beforeCursor: "This is wr",
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "ong")
    #expect(candidate?.fullInsertText == "ong")
}

@Test
func localWordCompletionUsesProgressiveVerbContext() {
    let candidate = WordCompletionProvider().candidate(
        beforeCursor: "I am wr",
        includeTrailingSpace: true
    )

    #expect(candidate?.displayText == "iting")
    #expect(candidate?.fullInsertText == "iting")
}

@Test
func localWordCompletionDoesNotExtendCompleteWord() {
    let candidate = WordCompletionProvider().candidate(
        beforeCursor: "should i remove",
        includeTrailingSpace: true
    )

    #expect(candidate == nil)
}

@Test
func localWordCompletionAvoidsWeakTwoLetterSuggestionsWithoutContext() {
    let candidate = WordCompletionProvider().candidate(
        beforeCursor: "Please sa",
        includeTrailingSpace: true
    )

    #expect(candidate == nil)
}

@Test
func candidateRepairerRejectsInvalidCurrentWordSuffix() {
    let raw = CompletionCandidate(
        displayText: "ing",
        fullInsertText: "ing",
        nextWordInsertText: "ing "
    )

    let repaired = CompletionCandidateRepairer().repaired(
        raw,
        beforeCursor: "This is just me sa",
        includeTrailingSpace: true
    )

    #expect(repaired == nil)
}

@Test
func candidateRepairerKeepsValidCurrentWordSuffix() {
    let raw = CompletionCandidate(
        displayText: "ying",
        fullInsertText: "ying",
        nextWordInsertText: "ying "
    )

    let repaired = CompletionCandidateRepairer().repaired(
        raw,
        beforeCursor: "This is just me sa",
        includeTrailingSpace: true
    )

    #expect(repaired?.fullInsertText == "ying")
    #expect(repaired?.nextWordInsertText == "ying ")
}

@Test
func candidateRepairerPreservesFollowingWordsAfterCompletingPartial() {
    let raw = CompletionCandidate(
        displayText: "ice and packing list",
        fullInsertText: "ice and packing list",
        nextWordInsertText: "ice "
    )

    let repaired = CompletionCandidateRepairer().repaired(
        raw,
        beforeCursor: "Sure, I will send the invo",
        includeTrailingSpace: true
    )

    #expect(repaired?.displayText == "ice and packing list")
    #expect(repaired?.fullInsertText == "ice and packing list")
    #expect(repaired?.nextWordInsertText == "ice ")
}

@Test
func candidateRepairerRejectsPredicateContextGerundSuffix() {
    let raw = CompletionCandidate(
        displayText: "king",
        fullInsertText: "king",
        nextWordInsertText: "king "
    )

    let repaired = CompletionCandidateRepairer().repaired(
        raw,
        beforeCursor: "This app is so awful it makes me ma",
        includeTrailingSpace: true
    )

    #expect(repaired == nil)
}

@Test
func candidateRepairerAllowsPredicateAdjectiveSuffix() {
    let raw = CompletionCandidate(
        displayText: "d",
        fullInsertText: "d",
        nextWordInsertText: "d "
    )

    let repaired = CompletionCandidateRepairer().repaired(
        raw,
        beforeCursor: "This app is so awful it makes me ma",
        includeTrailingSpace: true
    )

    #expect(repaired?.fullInsertText == "d")
    #expect(repaired?.nextWordInsertText == "d ")
}

@Test
func candidateRepairerRejectsNewWordAfterShortPartial() {
    let raw = CompletionCandidate(
        displayText: "some",
        fullInsertText: " some",
        nextWordInsertText: " some "
    )

    let repaired = CompletionCandidateRepairer().repaired(
        raw,
        beforeCursor: "This os so aw",
        includeTrailingSpace: true
    )

    #expect(repaired == nil)
}

@Test
func candidateRepairerAllowsNewWordAfterCompleteShortWord() {
    let raw = CompletionCandidate(
        displayText: "going",
        fullInsertText: " going",
        nextWordInsertText: " going "
    )

    let repaired = CompletionCandidateRepairer().repaired(
        raw,
        beforeCursor: "I am",
        includeTrailingSpace: true
    )

    #expect(repaired?.fullInsertText == " going")
}

@Test
func redactsSensitiveTextConservatively() {
    let input = """
    Please send the invoice.
    password = supersecret
    token: abcdefghijk123
    sk-abcdefghijklmnopqrstuvwxyz123456
    Authorization: Bearer abcdefghijk123
    github_pat_abcdefghijklmnopqrstuvwxyz123456
    ghp_abcdefghijklmnopqrstuvwxyz123456
    xoxb-1234567890-abcdef
    AKIA1234567890ABCDEF
    eyJabcdefghijklmnopqrstuvwxyz.eyJabcdefghijklmnopqrstuvwxyz.abcdefghi1234567890
    -----BEGIN PRIVATE KEY-----
    abcdefghijklmnop
    -----END PRIVATE KEY-----
    """

    let output = SensitiveTextRedactor().redacted(input)

    #expect(output.contains("Please send the invoice."))
    #expect(output.contains("password: [REDACTED]"))
    #expect(output.contains("token: [REDACTED]"))
    #expect(output.contains("sk-[REDACTED]"))
    #expect(output.contains("authorization: [REDACTED]") || output.contains("Authorization: [REDACTED]"))
    #expect(output.contains("github_pat_[REDACTED]"))
    #expect(output.contains("ghp_[REDACTED]"))
    #expect(output.contains("xox-[REDACTED]"))
    #expect(output.contains("AWS_KEY_[REDACTED]"))
    #expect(output.contains("[REDACTED JWT]"))
    #expect(output.contains("[REDACTED PRIVATE KEY]"))
    #expect(!output.contains("supersecret"))
    #expect(!output.contains("abcdefghijklmnopqrstuvwxyz123456"))
    #expect(!output.contains("AKIA1234567890ABCDEF"))
}

@Test
func promptRedactsSensitiveContextBeforeSendingToModel() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Test",
        appName: "Test",
        beforeCursor: "Login token: abcdefghijk123 then write",
        afterCursor: " password = supersecret",
        selectedRange: .init(location: 14, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let request = CompletionRequest(
        snapshot: snapshot,
        clipboardText: "api_key = sk-abcdefghijklmnopqrstuvwxyz123456",
        screenText: "Authorization: Bearer abcdefghijk123",
        personalizationText: "I often write: secret = localvalue",
        customInstructions: "Use concise language. token: abcdefghijk123",
        maxLength: .short,
        mode: .inline
    )

    let prompt = PromptBuilder().prompt(for: request)

    #expect(prompt.contains("[REDACTED]"))
    #expect(prompt.contains("Login token: [REDACTED] then write"))
    #expect(prompt.contains("password: [REDACTED]"))
    #expect(prompt.contains("api_key: [REDACTED]"))
    #expect(prompt.contains("Authorization: [REDACTED]"))
    #expect(prompt.contains("secret: [REDACTED]"))
    #expect(!prompt.contains("supersecret"))
    #expect(!prompt.contains("sk-abcdefghijklmnopqrstuvwxyz123456"))
    #expect(!prompt.contains("abcdefghijk123"))
    #expect(!prompt.contains("localvalue"))
}

@Test
func parsesPipeSeparatedGeneratedOptions() {
    let options = GeneratedCompletionOption.parse(from: "the invoice || when ready || thanks again")

    #expect(options.map(\.rawText) == ["the invoice", "when ready", "thanks again"])
    #expect(options.map(\.index) == [0, 1, 2])
}

@Test
func parsesMultilineGeneratedOptions() {
    let options = GeneratedCompletionOption.parse(from: "1. the invoice\n2. packing list\n3. when ready")

    #expect(options.map(\.rawText) == ["the invoice", "packing list", "when ready"])
    #expect(options.map(\.index) == [0, 1, 2])
}

@Test
func generatedOptionParserDoesNotSplitPlainSingleCompletionLines() {
    let options = GeneratedCompletionOption.parse(from: "mad")

    #expect(options.isEmpty)
}

@Test
func candidateGenerationPromptOrdersPrimaryContextBeforeOptionalContext() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Sure, I will send",
        afterCursor: "",
        selectedRange: .init(location: 17, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let request = CompletionRequest(
        snapshot: snapshot,
        clipboardText: "clipboard note",
        screenText: "screen note",
        personalizationText: "recent writing",
        contextSections: [
            CompletionContextSection(kind: .clipboard, title: "Clipboard context", text: "clipboard note", priority: 50),
            CompletionContextSection(kind: .repliedMessage, title: "Message being replied to", text: "Please send the updated invoice.", priority: 95),
            CompletionContextSection(kind: .appWindow, title: "Relevant app/window context", text: "Invoice thread", priority: 60),
            CompletionContextSection(kind: .screen, title: "Secondary visible screen text", text: "screen note", priority: 20),
            CompletionContextSection(kind: .writingExamples, title: "Recent writing examples", text: "recent writing", priority: 10)
        ],
        customInstructions: "",
        maxLength: .medium,
        mode: .inline
    )

    let prompt = PromptBuilder().candidateGenerationPrompt(for: request)

    #expect(prompt.contains(#"Return exactly 3 different continuations separated by " || "."#))
    #expect(prompt.contains("Predict what the user would naturally type immediately after <CURSOR>."))
    #expect(prompt.contains("start with the suffix that completes it"))
    #expect(prompt.range(of: "Message being replied to")!.lowerBound < prompt.range(of: "Relevant app/window context")!.lowerBound)
    #expect(prompt.range(of: "Relevant app/window context")!.lowerBound < prompt.range(of: "Clipboard context")!.lowerBound)
    #expect(prompt.range(of: "Clipboard context")!.lowerBound < prompt.range(of: "Secondary visible screen text")!.lowerBound)
    #expect(prompt.contains("Draft with cursor:\nSure, I will send<CURSOR>"))
    #expect(prompt.hasSuffix("Completions:"))
}

@Test
func rankerPrefersCandidateThatMatchesThreadContext() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Sure, I will send",
        afterCursor: "",
        selectedRange: .init(location: 17, length: 0),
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
            )
        ],
        customInstructions: "",
        maxLength: .long,
        mode: .inline
    )
    let processor = CompletionPostProcessor()
    let generic = processor.candidate(
        from: "it when ready",
        beforeCursor: snapshot.beforeCursor,
        maxLength: .long,
        includeTrailingSpace: true
    )!
    let contextual = processor.candidate(
        from: "the updated invoice and packing list",
        beforeCursor: snapshot.beforeCursor,
        maxLength: .long,
        includeTrailingSpace: true
    )!

    let result = SuggestionRanker().rank([
        (GeneratedCompletionOption(index: 0, rawText: "it when ready"), generic),
        (GeneratedCompletionOption(index: 1, rawText: "the updated invoice and packing list"), contextual)
    ], envelope: envelope)

    #expect(result.best?.option.index == 1)
    #expect(result.best?.candidate.displayText == "the updated invoice and packing list")
}

@Test
func rankerRejectsDuplicateEchoLabelAndLowInformationOptions() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Mail",
        appName: "Mail",
        beforeCursor: "Please send",
        afterCursor: " the invoice",
        selectedRange: .init(location: 11, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [],
        customInstructions: "",
        maxLength: .medium,
        mode: .inline
    )

    let options: [(GeneratedCompletionOption, CompletionCandidate)] = [
        (
            GeneratedCompletionOption(index: 0, rawText: "the invoice"),
            CompletionCandidate(displayText: "the invoice", fullInsertText: " the invoice", nextWordInsertText: " the ")
        ),
        (
            GeneratedCompletionOption(index: 1, rawText: "Draft text before cursor: Please send"),
            CompletionCandidate(displayText: "Draft text before cursor", fullInsertText: " Draft text before cursor", nextWordInsertText: " Draft ")
        ),
        (
            GeneratedCompletionOption(index: 2, rawText: "Suggestion: a concise update"),
            CompletionCandidate(displayText: "a concise update", fullInsertText: " a concise update", nextWordInsertText: " a ")
        ),
        (
            GeneratedCompletionOption(index: 3, rawText: "..."),
            CompletionCandidate(displayText: "...", fullInsertText: "...", nextWordInsertText: "...")
        )
    ]

    let result = SuggestionRanker().rank(options, envelope: envelope)

    #expect(result.best == nil)
    #expect(result.rejected.map(\.reason).contains("duplicates after-cursor text"))
    #expect(result.rejected.map(\.reason).contains("prompt echo"))
    #expect(result.rejected.map(\.reason).contains("labeled option"))
    #expect(result.rejected.map(\.reason).contains("low-information candidate"))
}

@Test
func rankerRejectsBadContinuationStartsAndVagueShortSuggestions() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.TextEdit",
        appName: "TextEdit",
        beforeCursor: "This app is",
        afterCursor: "",
        selectedRange: .init(location: 11, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [],
        customInstructions: "",
        maxLength: .medium,
        mode: .inline
    )

    let result = SuggestionRanker().rank([
        (
            GeneratedCompletionOption(index: 0, rawText: "and then"),
            CompletionCandidate(displayText: "and then", fullInsertText: " and then", nextWordInsertText: " and ")
        ),
        (
            GeneratedCompletionOption(index: 1, rawText: "the update"),
            CompletionCandidate(displayText: "the update", fullInsertText: " the update", nextWordInsertText: " the ")
        )
    ], envelope: envelope)

    #expect(result.best == nil)
    #expect(result.rejected.map(\.reason).contains("bad continuation start"))
    #expect(result.rejected.map(\.reason).contains("vague short suggestion"))
}

@Test
func rankerRejectsLowercaseAlphaNumericGarbage() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.TextEdit",
        appName: "TextEdit",
        beforeCursor: "This app is so awful",
        afterCursor: "",
        selectedRange: .init(location: 21, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [],
        customInstructions: "",
        maxLength: .medium,
        mode: .inline
    )

    let result = SuggestionRanker().rank([
        (
            GeneratedCompletionOption(index: 0, rawText: "it make4"),
            CompletionCandidate(displayText: "it make4", fullInsertText: " it make4", nextWordInsertText: " it ")
        )
    ], envelope: envelope)

    #expect(result.best == nil)
    #expect(result.rejected.map(\.reason).contains("mixed letters and digits"))
}

@Test
func rankerRejectsUIStateNoiseAndUnexpectedQuotedText() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.TextEdit",
        appName: "TextEdit",
        beforeCursor: "I am a bel",
        afterCursor: "",
        selectedRange: .init(location: 10, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [],
        customInstructions: "",
        maxLength: .medium,
        mode: .inline
    )

    let result = SuggestionRanker().rank([
        (
            GeneratedCompletionOption(index: 0, rawText: "<code><input></code> is focused."),
            CompletionCandidate(displayText: "is focused.", fullInsertText: " is focused.", nextWordInsertText: " is ")
        ),
        (
            GeneratedCompletionOption(index: 1, rawText: "\"I'm a cat\"."),
            CompletionCandidate(displayText: "\"I'm a cat\".", fullInsertText: " \"I'm a cat\".", nextWordInsertText: " \"I'm ")
        )
    ], envelope: envelope)

    #expect(result.best == nil)
    #expect(result.rejected.map(\.reason).contains("ui-state noise"))
    #expect(result.rejected.map(\.reason).contains("unexpected quoted text"))
}

@Test
func rankerRejectsExactLineEchoFromDraftOrContext() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.TextEdit",
        appName: "TextEdit",
        beforeCursor: """
        This is so awful

        This app is so awful it make me mad, don’t you
        """,
        afterCursor: "",
        selectedRange: .init(location: 0, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let envelope = CompletionContextEnvelope(
        snapshot: snapshot,
        contextSections: [
            CompletionContextSection(
                kind: .appWindow,
                title: "Relevant app/window context",
                text: "This is so awful",
                priority: 60
            )
        ],
        customInstructions: "",
        maxLength: .long,
        mode: .inline
    )

    let result = SuggestionRanker().rank([
        (
            GeneratedCompletionOption(index: 0, rawText: "This is so awful"),
            CompletionCandidate(
                displayText: "This is so awful",
                fullInsertText: " This is so awful",
                nextWordInsertText: " This "
            )
        )
    ], envelope: envelope)

    #expect(result.best == nil)
    #expect(result.rejected.map(\.reason).contains("duplicates existing draft/context line"))
}

@Test
func modelRuntimeConfigRejectsInvalidPath() {
    do {
        _ = try ModelRuntimeConfig(
            backend: .direct,
            modelPath: "/definitely/missing/model.gguf",
            serverPort: 18080,
            directContextSize: 4096,
            directGPULayers: 99,
            directThreads: 4
        )
        Issue.record("Expected unreadable model path to throw")
    } catch let error as ModelRuntimeConfigError {
        #expect(error == .unreadableModel("/definitely/missing/model.gguf"))
    } catch {
        Issue.record("Unexpected error: \(error)")
    }
}

@Test
func modelRuntimeConfigRequiresManagedServerPathAndPortMatch() throws {
    let tempURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("LocalTypist-\(UUID().uuidString).gguf")
    FileManager.default.createFile(atPath: tempURL.path, contents: Data("test".utf8))
    defer { try? FileManager.default.removeItem(at: tempURL) }

    let config = try ModelRuntimeConfig(
        backend: .server,
        modelPath: tempURL.path,
        serverPort: 18080,
        directContextSize: 4096,
        directGPULayers: 99,
        directThreads: 4
    )

    #expect(config.allowsManagedServerGeneration(runningModelPath: tempURL.path, runningPort: 18080))
    #expect(!config.allowsManagedServerGeneration(runningModelPath: tempURL.path, runningPort: 18081))
    #expect(!config.allowsManagedServerGeneration(runningModelPath: "/tmp/other.gguf", runningPort: 18080))
}

@Test
func completionEligibilityHonorsMidLineSetting() {
    let snapshot = TextSnapshot(
        bundleID: "com.example.Test",
        appName: "Test",
        beforeCursor: "Please send",
        afterCursor: " this later",
        selectedRange: .init(location: 11, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let eligibility = CompletionEligibility()

    #expect(eligibility.shouldAttemptCompletion(snapshot: snapshot, allowMidLine: true))
    #expect(!eligibility.shouldAttemptCompletion(snapshot: snapshot, allowMidLine: false))
}

@Test
func completionEligibilityRequiresUsefulPrefix() {
    let eligibility = CompletionEligibility()
    let short = TextSnapshot(
        bundleID: "com.example.Test",
        appName: "Test",
        beforeCursor: "hi",
        afterCursor: "",
        selectedRange: .init(location: 2, length: 0),
        caretFrame: nil,
        isSecureField: false
    )
    let newline = TextSnapshot(
        bundleID: "com.example.Test",
        appName: "Test",
        beforeCursor: "Please send\n",
        afterCursor: "",
        selectedRange: .init(location: 12, length: 0),
        caretFrame: nil,
        isSecureField: false
    )

    #expect(!eligibility.shouldAttemptCompletion(snapshot: short, allowMidLine: true))
    #expect(!eligibility.shouldAttemptCompletion(snapshot: newline, allowMidLine: true))
}

@Test
func recordsGeneratedAndAcceptedStats() {
    var stats = CompletionStats()
    let recorder = CompletionStatsRecorder(calendar: Calendar(identifier: .gregorian))
    let date = Date(timeIntervalSince1970: 1_766_016_000)

    recorder.recordGenerated(in: &stats, at: date)
    recorder.recordGenerated(in: &stats, latencyMilliseconds: 250, at: date)
    recorder.recordAccepted("hello world", kind: .full, in: &stats, at: date)

    #expect(stats.totals.generatedCount == 2)
    #expect(stats.totals.acceptedFullCount == 1)
    #expect(stats.totals.acceptedWordCount == 2)
    #expect(stats.totals.averageGenerationLatencyMilliseconds == 250)
    #expect(stats.perDay.count == 1)
}

@Test
func completionDayStatsDecodeLegacyJsonWithoutLatency() throws {
    let data = """
    {
      "generatedCount": 3,
      "acceptedNextWordCount": 1,
      "acceptedFullCount": 1,
      "acceptedCharacterCount": 14,
      "acceptedWordCount": 3
    }
    """.data(using: .utf8)!

    let stats = try JSONDecoder().decode(CompletionDayStats.self, from: data)

    #expect(stats.generatedCount == 3)
    #expect(stats.generationLatencySampleCount == 0)
    #expect(stats.averageGenerationLatencyMilliseconds == nil)
}

@Test
func knownCompatibilityRulesIncludeTerminalDisabledByDefault() {
    let terminal = AppRuleDefaults.known.first { $0.bundleID == "com.apple.Terminal" }

    #expect(terminal?.enabled == false)
    #expect(terminal?.mirrorMode == true)
    #expect(terminal?.insertionStrategy == .pasteboard)
}

@Test
func knownCompatibilityRulesIncludeCodexPasteboardInsertion() {
    let codex = AppRuleDefaults.known.first { $0.bundleID == "com.openai.codex" }

    #expect(codex?.enabled == true)
    #expect(codex?.mirrorMode == false)
    #expect(codex?.insertionStrategy == .pasteboard)
}

@Test
func knownCompatibilityRulesIncludeTeamsPasteboardInsertion() {
    let teams = AppRuleDefaults.known.first { $0.bundleID == "com.microsoft.teams2" }

    #expect(teams?.enabled == true)
    #expect(teams?.mirrorMode == false)
    #expect(teams?.troubleshootingMode == false)
    #expect(teams?.insertionStrategy == .pasteboard)
}

@Test
func appRuleDecodesLegacyRulesWithContextAllowed() throws {
    let data = """
    {
      "bundleID": "com.example.App",
      "appName": "Example",
      "enabled": true,
      "mirrorMode": false,
      "troubleshootingMode": false,
      "insertionStrategy": "automatic"
    }
    """.data(using: .utf8)!

    let rule = try JSONDecoder().decode(AppRule.self, from: data)

    #expect(rule.allowsClipboardContext)
    #expect(rule.allowsScreenContext)
    #expect(rule.allowsPersonalization)
    #expect(rule.customInstructions.isEmpty)
}

@Test
func appRuleStoresCustomInstructions() throws {
    let rule = AppRule(
        bundleID: "com.example.Mail",
        appName: "Mail",
        customInstructions: "Keep email replies concise."
    )

    let encoded = try JSONEncoder().encode(rule)
    let decoded = try JSONDecoder().decode(AppRule.self, from: encoded)

    #expect(decoded.customInstructions == "Keep email replies concise.")
}

@Test
func shortcutMatchingRequiresKeyAndModifiers() {
    let shortcut = KeyShortcut(keyCode: 49, modifiers: 786_432)

    #expect(shortcut.matches(keyCode: 49, modifiers: 786_432))
    #expect(!shortcut.matches(keyCode: 49, modifiers: 0))
    #expect(!shortcut.matches(keyCode: 48, modifiers: 786_432))
}

@Test
func currentWordRequiresCursorInsideWord() {
    let heuristic = TypoHeuristic()

    #expect(heuristic.currentWord(in: "Please send invocie")?.text == "invocie")
    #expect(heuristic.currentWord(in: "Please send invoice ") == nil)
    #expect(heuristic.currentWord(in: "") == nil)
}

@Test
func spellingFixCandidateCarriesSourceText() {
    let candidate = CompletionCandidate(
        displayText: "invoice",
        fullInsertText: "invoice",
        nextWordInsertText: "invoice",
        kind: .spellingFix,
        sourceText: "invocie"
    )

    #expect(candidate.kind == .spellingFix)
    #expect(candidate.sourceText == "invocie")
}

@Test
func completionCandidateCarriesGenerationPrefixForAcceptance() {
    let candidate = CompletionCandidate(
        displayText: "de verdade",
        fullInsertText: "de verdade",
        nextWordInsertText: "de verdade",
        contextPrefix: "e uma treta"
    )

    #expect(candidate.kind == .completion)
    #expect(candidate.contextPrefix == "e uma treta")
}

@Test
func emojiSuggestionUsesCurrentShortcode() {
    let provider = EmojiSuggestionProvider()
    let candidate = provider.candidate(beforeCursor: "Ship it :rock")

    #expect(candidate?.kind == .emoji)
    #expect(candidate?.sourceText == ":rock")
    #expect(candidate?.fullInsertText == "🚀")
}

@Test
func suggestionLayoutCentersFallbackInsideScreen() {
    let layout = SuggestionLayout()
    let origin = layout.origin(
        anchor: nil,
        contentSize: CGSize(width: 200, height: 40),
        screenFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800),
        mode: .inline
    )

    #expect(origin == CGPoint(x: 400, y: 680))
}

@Test
func suggestionLayoutClampsInlineRightEdge() {
    let layout = SuggestionLayout()
    let origin = layout.origin(
        anchor: CGRect(x: 970, y: 500, width: 10, height: 20),
        contentSize: CGSize(width: 160, height: 34),
        screenFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800),
        mode: .inline
    )

    #expect(origin.x == 832)
    #expect(origin.y == 464)
}

@Test
func suggestionLayoutFlipsAboveWhenBelowScreen() {
    let layout = SuggestionLayout()
    let origin = layout.origin(
        anchor: CGRect(x: 100, y: 20, width: 10, height: 20),
        contentSize: CGSize(width: 160, height: 34),
        screenFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800),
        mode: .inline
    )

    #expect(origin.x == 114)
    #expect(origin.y == 44)
}

@Test
func suggestionLayoutCentersMirrorModeAroundAnchor() {
    let layout = SuggestionLayout()
    let origin = layout.origin(
        anchor: CGRect(x: 460, y: 500, width: 80, height: 20),
        contentSize: CGSize(width: 240, height: 42),
        screenFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800),
        mode: .mirror
    )

    #expect(origin.x == 380)
    #expect(origin.y == 450)
}
