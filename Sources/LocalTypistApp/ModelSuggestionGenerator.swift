import Foundation
import LocalTypistCore

struct ModelSuggestionGenerationResult {
    var promptLength: Int
    var rawText: String
    var rawOptionCount: Int
    var processableOptionCount: Int
    var rejectedReasons: [String]
    var rankedCandidate: RankedCompletionCandidate?
}

@MainActor
struct ModelSuggestionGenerator {
    private let promptBuilder = PromptBuilder()
    private let postProcessor = CompletionPostProcessor()
    private let candidateRepairer = CompletionCandidateRepairer()
    private let ranker = SuggestionRanker()
    private let contextualProvider = ContextualSuggestionProvider()

    func generate(
        envelope: CompletionContextEnvelope,
        includeTrailingSpace: Bool,
        callModel: (String, Int) async throws -> String
    ) async throws -> ModelSuggestionGenerationResult {
        if envelope.mode == .inline {
            return try await generateInline(
                envelope: envelope,
                includeTrailingSpace: includeTrailingSpace,
                callModel: callModel
            )
        }

        let request = completionRequest(from: envelope)
        var rejectedReasons: [String] = []

        if let local = contextualProvider.candidate(for: request, includeTrailingSpace: includeTrailingSpace) {
            let option = GeneratedCompletionOption(index: -1, rawText: local.displayText)
            let ranking = ranker.rank([(option, local)], envelope: envelope)

            if let best = acceptableBest(from: ranking, envelope: envelope) {
                return ModelSuggestionGenerationResult(
                    promptLength: 0,
                    rawText: "local contextual suggestion: \(local.displayText)",
                    rawOptionCount: 1,
                    processableOptionCount: 1,
                    rejectedReasons: [],
                    rankedCandidate: best
                )
            }

            rejectedReasons.append(contentsOf: ranking.rejected.map { "\($0.option.index):\($0.reason)" })
            if let weakLocal = ranking.best {
                rejectedReasons.append("\(weakLocal.option.index):local-below-confidence-threshold score=\(weakLocal.score)")
            }
        }

        let prompt = promptBuilder.candidateGenerationPrompt(for: envelope)
        let maxTokens = max(24, envelope.maxLength.rawValue * 9)
        let raw = try await callModel(prompt, maxTokens)
        let options = GeneratedCompletionOption.parse(from: raw)
        let effectiveOptions = options.isEmpty
            ? [GeneratedCompletionOption(index: 0, rawText: raw)]
            : options
        var processable: [(GeneratedCompletionOption, CompletionCandidate)] = []

        for option in effectiveOptions {
            guard let rawCandidate = postProcessor.candidate(
                from: option.rawText,
                beforeCursor: envelope.snapshot.beforeCursor,
                afterCursor: envelope.snapshot.afterCursor,
                maxLength: envelope.maxLength,
                includeTrailingSpace: includeTrailingSpace
            ) else {
                rejectedReasons.append("\(option.index):postprocess")
                continue
            }

            guard let repaired = candidateRepairer.repaired(
                rawCandidate,
                beforeCursor: envelope.snapshot.beforeCursor,
                includeTrailingSpace: includeTrailingSpace
            ) else {
                rejectedReasons.append("\(option.index):repair")
                continue
            }

            processable.append((option, repaired))
        }

        let ranking = ranker.rank(processable, envelope: envelope)
        rejectedReasons.append(contentsOf: ranking.rejected.map { "\($0.option.index):\($0.reason)" })
        let best = acceptableBest(from: ranking, envelope: envelope)
        if let rejected = ranking.best, best == nil {
            rejectedReasons.append("\(rejected.option.index):below-confidence-threshold score=\(rejected.score)")
        }

        return ModelSuggestionGenerationResult(
            promptLength: prompt.count,
            rawText: raw,
            rawOptionCount: effectiveOptions.count,
            processableOptionCount: processable.count,
            rejectedReasons: rejectedReasons,
            rankedCandidate: best
        )
    }

    private func acceptableBest(
        from ranking: SuggestionRankingResult,
        envelope: CompletionContextEnvelope
    ) -> RankedCompletionCandidate? {
        guard let best = ranking.best else { return nil }
        let threshold = envelope.mode == .forced ? 14 : 22
        guard best.score >= threshold else { return nil }
        return best
    }

    private func completionRequest(from envelope: CompletionContextEnvelope) -> CompletionRequest {
        CompletionRequest(
            snapshot: envelope.snapshot,
            clipboardText: nil,
            contextSections: envelope.contextSections,
            customInstructions: envelope.customInstructions,
            maxLength: envelope.maxLength,
            mode: envelope.mode
        )
    }

    private func generateInline(
        envelope: CompletionContextEnvelope,
        includeTrailingSpace: Bool,
        callModel: (String, Int) async throws -> String
    ) async throws -> ModelSuggestionGenerationResult {
        let promptEnvelope = inlineModelEnvelope(from: envelope)
        let prompt = promptBuilder.candidateGenerationPrompt(for: promptEnvelope)
        let maxTokens = max(16, envelope.maxLength.rawValue * 9)
        let raw = try await callModel(prompt, maxTokens)
        let options = GeneratedCompletionOption.parse(from: raw)
        let effectiveOptions = options.isEmpty
            ? [GeneratedCompletionOption(index: 0, rawText: raw)]
            : options
        var processable: [(GeneratedCompletionOption, CompletionCandidate)] = []
        var rejectedReasons: [String] = []

        for option in effectiveOptions {
            guard let rawCandidate = postProcessor.candidate(
                from: option.rawText,
                beforeCursor: envelope.snapshot.beforeCursor,
                afterCursor: envelope.snapshot.afterCursor,
                maxLength: envelope.maxLength,
                includeTrailingSpace: includeTrailingSpace
            ) else {
                rejectedReasons.append("\(option.index):postprocess")
                continue
            }

            guard let repaired = candidateRepairer.repaired(
                rawCandidate,
                beforeCursor: envelope.snapshot.beforeCursor,
                includeTrailingSpace: includeTrailingSpace
            ) else {
                rejectedReasons.append("\(option.index):repair")
                continue
            }

            processable.append((option, repaired))
        }

        let ranking = ranker.rank(processable, envelope: promptEnvelope)
        rejectedReasons.append(contentsOf: ranking.rejected.map { "\($0.option.index):\($0.reason)" })
        let best = acceptableBest(from: ranking, envelope: promptEnvelope)
        if let rejected = ranking.best, best == nil {
            rejectedReasons.append("\(rejected.option.index):below-confidence-threshold score=\(rejected.score)")
        }

        return ModelSuggestionGenerationResult(
            promptLength: prompt.count,
            rawText: raw,
            rawOptionCount: effectiveOptions.count,
            processableOptionCount: processable.count,
            rejectedReasons: rejectedReasons,
            rankedCandidate: best
        )
    }

    private func inlineModelEnvelope(from envelope: CompletionContextEnvelope) -> CompletionContextEnvelope {
        return CompletionContextEnvelope(
            snapshot: envelope.snapshot,
            contextSections: inlineContextSections(from: envelope.contextSections),
            customInstructions: envelope.customInstructions,
            maxLength: envelope.maxLength,
            mode: envelope.mode
        )
    }

    private func inlineContextSections(from sections: [CompletionContextSection]) -> [CompletionContextSection] {
        sections
            .filter { section in
                switch section.kind {
                case .repliedMessage, .conversationThread, .appWindow:
                    return true
                case .clipboard, .screen, .writingExamples:
                    return false
                }
            }
            .map { section in
                CompletionContextSection(
                    kind: section.kind,
                    title: section.title,
                    text: String(section.text.suffix(maxCharacters(for: section.kind))),
                    priority: section.priority
                )
            }
    }

    private func maxCharacters(for kind: CompletionContextKind) -> Int {
        switch kind {
        case .repliedMessage, .conversationThread:
            return 1_200
        case .appWindow:
            return 900
        case .clipboard, .screen, .writingExamples:
            return 0
        }
    }
}
