import AppKit
import CoreGraphics
import Foundation

enum SetupCheckState {
    case ready
    case warning
    case blocked

    var title: String {
        switch self {
        case .ready: "Ready"
        case .warning: "Review"
        case .blocked: "Blocked"
        }
    }
}

struct SetupCheck: Identifiable {
    var id: String
    var title: String
    var detail: String
    var state: SetupCheckState
}

@MainActor
enum SetupDiagnostics {
    static let llamaRuntimePaths = [
        "/opt/homebrew/opt/llama.cpp/lib/libllama.0.dylib",
        "/opt/homebrew/opt/ggml/lib/libggml.0.dylib",
        "/opt/homebrew/opt/ggml/lib/libggml-base.0.dylib"
    ]

    static func screenCaptureAllowed() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func inputMonitoringAllowed() -> Bool {
        CGPreflightListenEventAccess()
    }

    @discardableResult
    static func requestInputMonitoringAccess() -> Bool {
        let granted = CGRequestListenEventAccess()
        if !granted {
            openInputMonitoringSettings()
        }
        return granted
    }

    @discardableResult
    static func requestScreenCaptureAccess() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    static func openInputMonitoringSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    static func checks(preferences: Preferences, controller: CompletionController) -> [SetupCheck] {
        let accessibilityReady = AccessibilityMonitor.hasPermission(prompt: false)
        let inputMonitoringReady = controller.inputMonitoringVerified
        let inputMonitoringAvailable = controller.inputMonitoringTapStarted
        let modelReady = FileManager.default.isReadableFile(atPath: preferences.modelPath)
        let runtimeReady = directRuntimeAvailableInBundle() || llamaRuntimePaths.allSatisfy {
            FileManager.default.isReadableFile(atPath: $0)
        }
        let backendReady = controller.directModelLoaded || (modelReady && runtimeReady)

        return [
            SetupCheck(
                id: "accessibility",
                title: "Accessibility Permission",
                detail: accessibilityReady
                    ? "LocalTypist can read focused text fields and insert completions."
                    : "Required before any autocomplete can run.",
                state: accessibilityReady ? .ready : .blocked
            ),
            SetupCheck(
                id: "inputMonitoring",
                title: "Input Monitoring Permission",
                detail: inputMonitoringReady
                    ? "LocalTypist has observed keyboard events in this session."
                    : inputMonitoringAvailable
                        ? "Keyboard monitoring is not verified yet. Use Grant to reopen the system pane if the app is not listed."
                        : "Required for Tab, Esc, force-complete, pause, and toggle shortcuts.",
                state: inputMonitoringReady ? .ready : (inputMonitoringAvailable ? .warning : .blocked)
            ),
            SetupCheck(
                id: "screen",
                title: "Screen Context",
                detail: "Legacy setting. Inline completions no longer use screen OCR context.",
                state: .ready
            ),
            SetupCheck(
                id: "model",
                title: "Gemma GGUF Model",
                detail: modelReady
                    ? preferences.modelPath
                    : "No readable model file found at the configured path.",
                state: modelReady ? .ready : .blocked
            ),
            SetupCheck(
                id: "runtime",
                title: "llama.cpp Runtime",
                detail: runtimeReady
                    ? "Direct runtime libraries are available."
                    : "Install Homebrew llama.cpp/ggml or rebuild the staged app bundle.",
                state: runtimeReady ? .ready : .blocked
            ),
            SetupCheck(
                id: "backend",
                title: "Completion Engine",
                detail: backendReady
                    ? "The direct GGUF backend is ready for completions."
                    : "Load the direct GGUF model.",
                state: backendReady ? .ready : .warning
            )
        ]
    }

    private static func directRuntimeAvailableInBundle() -> Bool {
        guard let frameworksURL = Bundle.main.privateFrameworksURL else { return false }
        return [
            "libllama.0.dylib",
            "libggml.0.dylib",
            "libggml-base.0.dylib"
        ].allSatisfy { FileManager.default.isReadableFile(atPath: frameworksURL.appendingPathComponent($0).path) }
    }
}
