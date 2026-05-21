import Foundation

public enum ModelRuntimeBackend: String, Codable, Sendable {
    case direct
    case server
}

public enum ModelRuntimeConfigError: LocalizedError, Equatable {
    case unreadableModel(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableModel(let path):
            "Configured GGUF model is not readable: \(path)"
        }
    }
}

public struct ModelRuntimeConfig: Equatable, Sendable {
    public var backend: ModelRuntimeBackend
    public var modelPath: String
    public var canonicalModelPath: String
    public var serverPort: Int
    public var directContextSize: Int
    public var directGPULayers: Int
    public var directThreads: Int

    public init(
        backend: ModelRuntimeBackend,
        modelPath: String,
        serverPort: Int,
        directContextSize: Int,
        directGPULayers: Int,
        directThreads: Int,
        fileManager: FileManager = .default
    ) throws {
        let canonical = Self.canonicalizedPath(modelPath)
        guard fileManager.isReadableFile(atPath: canonical) else {
            throw ModelRuntimeConfigError.unreadableModel(canonical)
        }

        self.backend = backend
        self.modelPath = modelPath
        self.canonicalModelPath = canonical
        self.serverPort = serverPort
        self.directContextSize = directContextSize
        self.directGPULayers = directGPULayers
        self.directThreads = directThreads
    }

    public func allowsManagedServerGeneration(
        runningModelPath: String?,
        runningPort: Int?
    ) -> Bool {
        guard backend == .server,
              let runningModelPath,
              let runningPort else {
            return false
        }

        return Self.canonicalizedPath(runningModelPath) == canonicalModelPath
            && runningPort == serverPort
    }

    public static func canonicalizedPath(_ path: String) -> String {
        let expanded = NSString(string: path).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }
}
