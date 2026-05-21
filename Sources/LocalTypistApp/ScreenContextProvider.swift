import AppKit
import Foundation
@preconcurrency import ScreenCaptureKit
@preconcurrency import Vision

@MainActor
final class ScreenContextProvider {
    private var cached: CachedScreenContext?
    private let cacheLifetime: TimeInterval = 4

    func visibleText(for bundleID: String, maxCharacters: Int) async -> String? {
        if let cached,
           cached.bundleID == bundleID,
           Date().timeIntervalSince(cached.createdAt) < cacheLifetime {
            return String(cached.text.prefix(maxCharacters))
        }

        do {
            let image = try await captureFrontmostAppImage(bundleID: bundleID)
            let text = sanitizeScreenText(try recognizeText(in: image))
            let clipped = String(text.prefix(maxCharacters))
            cached = CachedScreenContext(bundleID: bundleID, text: clipped, createdAt: Date())
            return clipped.isEmpty ? nil : clipped
        } catch {
            return nil
        }
    }

    private func captureFrontmostAppImage(bundleID: String) async throws -> CGImage {
        let content = try await shareableContent()
        let windows = content.windows.filter { window in
            window.isOnScreen &&
            window.windowLayer == 0 &&
            window.owningApplication?.bundleIdentifier == bundleID
        }

        guard let window = windows.sorted(by: { lhs, rhs in
            lhs.isActive && !rhs.isActive
        }).first else {
            throw ScreenContextError.noWindow
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        let width = max(320, Int(window.frame.width * 2))
        let height = max(200, Int(window.frame.height * 2))
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.scalesToFit = true
        configuration.queueDepth = 1

        return try await captureImage(filter: filter, configuration: configuration)
    }

    private func shareableContent() async throws -> SCShareableContent {
        try await withCheckedThrowingContinuation { continuation in
            SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let content {
                    continuation.resume(returning: content)
                } else {
                    continuation.resume(throwing: ScreenContextError.noContent)
                }
            }
        }
    }

    private func captureImage(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws -> CGImage {
        try await withCheckedThrowingContinuation { continuation in
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { image, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: ScreenContextError.noImage)
                }
            }
        }
    }

    private func recognizeText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.recognitionLanguages = ["en-US", "pt-PT", "pt-BR"]
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        return observations
            .compactMap { $0.topCandidates(1).first?.string }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
    }

    private func sanitizeScreenText(_ text: String) -> String {
        let blockedExact: Set<String> = [
            "b", "i", "u", "s",
            "bold", "italic", "underline",
            "helvetica", "regular", "untitled", "edited",
            "word", "full"
        ]

        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                guard line.count >= 2 else { return false }
                let lower = line.lowercased()
                if blockedExact.contains(lower) { return false }
                if line.range(of: #"^[\d\s.,:;|/\\\-–—_]+$"#, options: .regularExpression) != nil {
                    return false
                }
                if line.range(of: #"^[^\p{L}]{1,12}$"#, options: .regularExpression) != nil {
                    return false
                }
                return true
            }

        return lines.joined(separator: "\n")
    }
}

private struct CachedScreenContext {
    var bundleID: String
    var text: String
    var createdAt: Date
}

private enum ScreenContextError: Error {
    case noContent
    case noWindow
    case noImage
}
