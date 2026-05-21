import Testing
@testable import LocalTypistCore

@Test
func normalizesExampleStyleModelOutput() {
    #expect(InlineCompletionText.normalize("  hello there  ") == "hello there")
    #expect(InlineCompletionText.normalize("\"hello there\"") == "hello there")
    #expect(InlineCompletionText.normalize("```text\nhello there\n```") == "hello there")
}

@Test
func buildsCursorPromptWithPrefixAndSuffix() {
    #expect(
        InlineCompletionText.cursorPrompt(prefix: "Hello ", suffix: " friend")
        == "Hello [CURSOR] friend"
    )
}

@Test
func derivesNextWordFromSinglePendingCompletion() {
    #expect(
        InlineCompletionText.nextWordInsertText(from: " world peace", includeTrailingSpace: true)
        == " world "
    )
    #expect(
        InlineCompletionText.nextWordInsertText(from: "world peace", includeTrailingSpace: false)
        == "world"
    )
}

@Test
func addsLeadingSpaceWhenAcceptingAfterWord() {
    #expect(
        InlineCompletionText.insertText("discuss the next steps", after: "Tomorrow we will")
        == " discuss the next steps"
    )
    #expect(
        InlineCompletionText.insertText("discuss", after: "Tomorrow we will ")
        == "discuss"
    )
    #expect(
        InlineCompletionText.insertText(".", after: "Done")
        == "."
    )
}

@Test
func addsLeadingSpaceWhenAcceptingNextWordAfterWord() {
    let nextWord = InlineCompletionText.nextWordInsertText(
        from: "discuss the next steps",
        includeTrailingSpace: true
    )

    #expect(
        InlineCompletionText.insertText(nextWord, after: "Tomorrow we will")
        == " discuss "
    )
}

@Test
func rejectsCursorAndPrefixEchoesAsUnusable() {
    #expect(!InlineCompletionText.isUsableCompletion(
        "Tomorrow we will [CURSOR]",
        prefix: "Tomorrow we will ",
        suffix: ""
    ))
    #expect(!InlineCompletionText.isUsableCompletion(
        "Tomorrow we will",
        prefix: "Tomorrow we will ",
        suffix: ""
    ))
    #expect(InlineCompletionText.isUsableCompletion(
        "meet at noon",
        prefix: "Tomorrow we will ",
        suffix: ""
    ))
}
