import Testing
@testable import LocalTypistApp

@Test
func doesNotSuggestMidWordSpellFixes() {
    let provider = SpellCorrectionProvider()

    #expect(provider.candidate(beforeCursor: "Actyally") == nil)
    #expect(provider.candidate(beforeCursor: "teh") == nil)
}

@Test
func suggestsFixForCompletedWord() {
    let provider = SpellCorrectionProvider()
    let candidate = provider.candidate(beforeCursor: "teh ")

    #expect(candidate?.kind == .spellingFix)
    #expect(candidate?.displayText == "the")
    #expect(candidate?.fullInsertText == "the ")
}

@Test
func suggestsFixForCurrentMisspelledWord() {
    let provider = SpellCorrectionProvider()
    let candidate = provider.currentWordCandidate(beforeCursor: "teh")

    #expect(candidate?.kind == .spellingFix)
    #expect(candidate?.displayText == "the")
    #expect(candidate?.fullInsertText == "the")
}
