import Foundation
import LocalTypistCore

enum LlamaError: LocalizedError {
    case serverUnavailable
    case invalidResponse
    case missingBinary(String)
    case missingModel(String)
    case modelLoadFailed(String)
    case generationFailed(String)
    case serverModelMismatch(expectedPath: String, runningPath: String?, expectedPort: Int, runningPort: Int?)

    var errorDescription: String? {
        switch self {
        case .serverUnavailable: "The local llama-server is not responding."
        case .invalidResponse: "The llama-server returned an unsupported response."
        case .missingBinary(let path): "No llama-server binary was found at \(path)."
        case .missingModel(let path): "No GGUF model was found at \(path)."
        case .modelLoadFailed(let message): "Model load failed: \(message)"
        case .generationFailed(let message): "Generation failed: \(message)"
        case .serverModelMismatch(let expectedPath, let runningPath, let expectedPort, let runningPort):
            "The managed llama-server is not running the configured model. Expected \(expectedPath) on port \(expectedPort), running \(runningPath ?? "unknown") on port \(runningPort.map(String.init) ?? "unknown")."
        }
    }
}

@MainActor
final class LlamaServerManager: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var lastLogPath: String?
    @Published private(set) var runningModelPath: String?
    @Published private(set) var runningPort: Int?

    private var process: Process?

    func start(binaryPath: String, modelPath: String, port: Int) throws {
        guard FileManager.default.isExecutableFile(atPath: binaryPath) else {
            throw LlamaError.missingBinary(binaryPath)
        }
        let canonicalModelPath = ModelRuntimeConfig.canonicalizedPath(modelPath)
        guard FileManager.default.isReadableFile(atPath: canonicalModelPath) else {
            throw LlamaError.missingModel(modelPath)
        }
        guard process?.isRunning != true else { return }

        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("LocalTypist-llama-server.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let logHandle = try FileHandle(forWritingTo: logURL)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = [
            "-m", canonicalModelPath,
            "--host", "127.0.0.1",
            "--port", "\(port)",
            "-c", "4096",
            "--n-gpu-layers", "99"
        ]
        process.standardOutput = logHandle
        process.standardError = logHandle
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                self?.isRunning = false
                self?.runningModelPath = nil
                self?.runningPort = nil
            }
        }

        try process.run()
        self.process = process
        lastLogPath = logURL.path
        runningModelPath = canonicalModelPath
        runningPort = port
        isRunning = true
    }

    func stop() {
        process?.terminate()
        process = nil
        runningModelPath = nil
        runningPort = nil
        isRunning = false
    }
}

struct LlamaServerClient {
    var port: Int

    func complete(prompt: String, maxTokens: Int) async throws -> String {
        let url = URL(string: "http://127.0.0.1:\(port)/completion")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "prompt": prompt,
            "n_predict": maxTokens,
            "temperature": Double(AutocompleteSampling.temperature),
            "top_k": Int(AutocompleteSampling.topK),
            "top_p": Double(AutocompleteSampling.topP),
            "stop": ["<eos>", "<end_of_turn>"]
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw LlamaError.serverUnavailable
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let content = json?["content"] as? String {
            return content
        }
        if let text = json?["text"] as? String {
            return text
        }
        if let choices = json?["choices"] as? [[String: Any]],
           let text = choices.first?["text"] as? String {
            return text
        }
        throw LlamaError.invalidResponse
    }
}
