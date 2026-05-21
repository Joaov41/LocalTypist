import CLlamaBridge
import Foundation
import LocalTypistCore

final class DirectLlamaEngine: @unchecked Sendable {
    private var handle: OpaquePointer?
    private var loadedModelPath: String?
    private var loadedContextSize: Int = 0
    private var loadedGPULayers: Int = 0
    private var loadedThreads: Int = 0
    private let queue = DispatchQueue(label: "LocalTypist.DirectLlamaEngine")

    deinit {
        if let handle {
            ltp_llama_destroy(handle)
        }
    }

    var isLoaded: Bool {
        queue.sync {
            handle != nil
        }
    }

    func unload() {
        queue.sync {
            unloadLoadedModel()
        }
    }

    func unloadAsync() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.unloadLoadedModel()
                continuation.resume()
            }
        }
    }

    private func loadIfNeeded(modelPath: String, contextSize: Int, gpuLayers: Int, threads: Int) throws {
        if handle != nil,
           loadedModelPath == modelPath,
           loadedContextSize == contextSize,
           loadedGPULayers == gpuLayers,
           loadedThreads == threads {
            return
        }

        unloadLoadedModel()

        var errorPointer: UnsafeMutablePointer<CChar>?
        let newHandle = modelPath.withCString { modelCString in
            let config = LTP_LlamaConfig(
                model_path: modelCString,
                context_size: Int32(contextSize),
                batch_size: 1024,
                gpu_layers: Int32(gpuLayers),
                threads: Int32(threads)
            )
            return ltp_llama_create(config, &errorPointer)
        }

        if let errorPointer {
            defer { ltp_llama_free_string(errorPointer) }
            throw LlamaError.modelLoadFailed(String(cString: errorPointer))
        }

        guard let newHandle else {
            throw LlamaError.modelLoadFailed("Unknown llama.cpp error.")
        }

        handle = newHandle
        loadedModelPath = modelPath
        loadedContextSize = contextSize
        loadedGPULayers = gpuLayers
        loadedThreads = threads
    }

    private func unloadLoadedModel() {
        if let handle {
            ltp_llama_destroy(handle)
        }
        handle = nil
        loadedModelPath = nil
        loadedContextSize = 0
        loadedGPULayers = 0
        loadedThreads = 0
    }

    func load(modelPath: String, contextSize: Int, gpuLayers: Int, threads: Int) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    try self.loadIfNeeded(
                        modelPath: modelPath,
                        contextSize: contextSize,
                        gpuLayers: gpuLayers,
                        threads: threads
                    )
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func complete(
        prefix: String,
        suffix: String,
        modelPath: String,
        contextSize: Int,
        gpuLayers: Int,
        threads: Int,
        maxTokens: Int
    ) async throws -> String {
        try await complete(
            prompt: InlineCompletionText.cursorPrompt(prefix: prefix, suffix: suffix),
            modelPath: modelPath,
            contextSize: contextSize,
            gpuLayers: gpuLayers,
            threads: threads,
            maxTokens: maxTokens
        )
    }

    func complete(
        prompt: String,
        modelPath: String,
        contextSize: Int,
        gpuLayers: Int,
        threads: Int,
        maxTokens: Int
    ) async throws -> String {
        let cancellation = LlamaCancellationToken()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    do {
                        if cancellation.isCancelled {
                            throw CancellationError()
                        }

                        try self.loadIfNeeded(
                            modelPath: modelPath,
                            contextSize: contextSize,
                            gpuLayers: gpuLayers,
                            threads: threads
                        )

                        if cancellation.isCancelled {
                            throw CancellationError()
                        }

                        guard let handle = self.handle else {
                            throw LlamaError.modelLoadFailed("Model handle is unavailable.")
                        }

                        var errorPointer: UnsafeMutablePointer<CChar>?
                        let cancellationContext = Unmanaged.passUnretained(cancellation).toOpaque()
                        let outputPointer: UnsafeMutablePointer<CChar>? = {
                            if Self.usesInlineCursorPrompt(prompt) {
                                return Self.inlineUserPrompt(from: prompt, maxTokens: maxTokens).withCString { promptCString in
                                    ltp_llama_generate(
                                        handle,
                                        promptCString,
                                        Int32(maxTokens),
                                        AutocompleteSampling.temperature,
                                        AutocompleteSampling.topK,
                                        AutocompleteSampling.topP,
                                        directLlamaCancellationCallback,
                                        cancellationContext,
                                        &errorPointer
                                    )
                                }
                            }

                            let formattedPrompt = Self.formattedPrompt(prompt, for: modelPath)
                            return formattedPrompt.withCString { promptCString in
                                ltp_llama_generate(
                                    handle,
                                    promptCString,
                                    Int32(maxTokens),
                                    AutocompleteSampling.temperature,
                                    AutocompleteSampling.topK,
                                    AutocompleteSampling.topP,
                                    directLlamaCancellationCallback,
                                    cancellationContext,
                                    &errorPointer
                                )
                            }
                        }()

                        if let errorPointer {
                            defer { ltp_llama_free_string(errorPointer) }
                            let message = String(cString: errorPointer)
                            if cancellation.isCancelled || message == "Generation cancelled." {
                                throw CancellationError()
                            }
                            throw LlamaError.generationFailed(message)
                        }

                        guard let outputPointer else {
                            throw LlamaError.generationFailed("Unknown llama.cpp error.")
                        }

                        defer { ltp_llama_free_string(outputPointer) }
                        let rawText = String(cString: outputPointer)
                        let response = Self.usesInlineCursorPrompt(prompt)
                            ? Self.cleanedInlineOutput(rawText, prompt: prompt)
                            : rawText
                        continuation.resume(returning: response)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }
}

private extension DirectLlamaEngine {
    static let inlineSystemPrompt = """
    You are an inline text completion engine. The user will provide text with a cursor position marked as [CURSOR]. Output ONLY the text that should be inserted at the cursor position. Do not repeat the existing text. Do not add explanations, quotes, or formatting. Output the completion text only, nothing else.
    """

    static func usesInlineCursorPrompt(_ prompt: String) -> Bool {
        prompt.contains("[CURSOR]") || prompt.contains("<CURSOR>")
    }

    static func inlineUserPrompt(from prompt: String, maxTokens: Int) -> String {
        let cursorPrompt = prompt.replacingOccurrences(of: "<CURSOR>", with: "[CURSOR]")
        let wordBudget = max(1, min(10, maxTokens / 8))
        return """
        Continue the text at [CURSOR]. Return only the inserted words, up to \(wordBudget) words. Prefer a natural phrase or short clause over a single word unless one word is the likely continuation.

        Text: Thank you for [CURSOR]
        Insert: taking the time to review this

        Text: We should [CURSOR]
        Insert: follow up after the meeting

        Text: Please send [CURSOR]
        Insert: the updated draft when ready

        Text: \(cursorPrompt)
        Insert:
        """
    }

    static func inlinePromptEchoPhrases(from prompt: String) -> [String] {
        let cursorPrompt = prompt.replacingOccurrences(of: "<CURSOR>", with: "[CURSOR]")
        return [
            "Text: Thank you for [CURSOR]",
            "Insert: taking the time to review this",
            "Text: We should [CURSOR]",
            "Insert: follow up after the meeting",
            "Text: Please send [CURSOR]",
            "Insert: the updated draft when ready",
            "Text: \(cursorPrompt)",
            "Insert:"
        ]
    }

    static func cleanedInlineOutput(_ rawText: String, prompt: String) -> String {
        var text = rawText
            .components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("Continue the text at [CURSOR].") }
            .joined(separator: "\n")
        for phrase in inlinePromptEchoPhrases(from: prompt) {
            text = text.replacingOccurrences(of: phrase, with: "")
        }
        if let insertRange = text.range(of: "Insert:") {
            text = String(text[insertRange.upperBound...])
        }
        return text
    }

    static func usesGemma4BaseContinuationPrompt(modelPath: String) -> Bool {
        let lowercased = modelPath.lowercased()
        return lowercased.contains("gemma-4") && lowercased.contains("i1")
    }

    static func usesGemma4InstructionFormat(modelPath: String) -> Bool {
        modelPath.lowercased().contains("gemma-4")
    }

    static func formattedPrompt(_ prompt: String, for modelPath: String) -> String {
        if usesGemma4BaseContinuationPrompt(modelPath: modelPath) {
            return continuationPrompt(from: prompt)
        }

        guard usesGemma4InstructionFormat(modelPath: modelPath) else {
            return prompt
        }

        return """
        <bos><|turn>system
        \(inlineSystemPrompt)<turn|>
        <|turn>user
        \(prompt)<turn|>
        <|turn>model
        """
    }

    static func continuationPrompt(from prompt: String) -> String {
        if let cursorRange = prompt.range(of: "[CURSOR]") {
            return String(prompt[..<cursorRange.lowerBound])
        }

        if let cursorRange = prompt.range(of: "<CURSOR>") {
            return String(prompt[..<cursorRange.lowerBound])
        }

        return prompt
    }
}

private final class LlamaCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    func cancel() {
        lock.withLock {
            cancelled = true
        }
    }
}

private func directLlamaCancellationCallback(_ context: UnsafeMutableRawPointer?) -> CInt {
    guard let context else { return 0 }
    let token = Unmanaged<LlamaCancellationToken>.fromOpaque(context).takeUnretainedValue()
    return token.isCancelled ? 1 : 0
}

enum AutocompleteSampling {
    static let temperature: Float = 0.2
    static let topK: Int32 = 20
    static let topP: Float = 0.9
}
