import SwiftUI

struct MenuBarView: View {
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var controller: CompletionController

    var body: some View {
        VStack {
            Text("LocalTypist")
                .font(.headline)

            Text(controller.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Button(controller.isRunning ? "Stop Completions" : "Start Completions") {
                controller.setGlobalCompletionsEnabled(!controller.isRunning)
            }

            Button("Force Completion") {
                controller.forceCompletion()
            }
            .keyboardShortcut(" ", modifiers: [.control, .option])

            Divider()

            CurrentAppSection()

            Divider()

            if preferences.modelBackend == .server {
                Button(controller.serverManager.isRunning ? "Stop Model Server" : "Start Model Server") {
                    controller.serverManager.isRunning ? controller.stopServer() : controller.startServer()
                }
            } else {
                Button(controller.directModelLoaded ? "Unload Direct Model" : "Load Direct Model") {
                    if controller.directModelLoaded {
                        controller.unloadDirectModel()
                    } else {
                        controller.loadDirectModel()
                    }
                }
            }

            Toggle("Clipboard Context", isOn: $preferences.clipboardContextEnabled)
            Toggle("Screen Context", isOn: $preferences.screenContextEnabled)
            Toggle("Personalization", isOn: $preferences.collectInputsForPersonalization)

            Divider()

            Button("Settings") {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }

            Button("Quit") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(.vertical, 6)
    }
}

private struct CurrentAppSection: View {
    @EnvironmentObject private var controller: CompletionController

    var body: some View {
        if let rule = controller.currentAppRule {
            Text(rule.appName)
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Enable in Current App", isOn: Binding(
                get: { controller.currentAppRule?.enabled ?? true },
                set: { controller.setCurrentAppEnabled($0) }
            ))

            Toggle("Mirror/Pill Mode", isOn: Binding(
                get: { controller.currentAppRule?.mirrorMode ?? false },
                set: { controller.setCurrentAppMirrorMode($0) }
            ))

            Toggle("Troubleshooting Insertion", isOn: Binding(
                get: { controller.currentAppRule?.troubleshootingMode ?? false },
                set: { controller.setCurrentAppTroubleshootingMode($0) }
            ))

            Toggle("Allow Clipboard Context", isOn: Binding(
                get: { controller.currentAppRule?.allowsClipboardContext ?? true },
                set: { controller.setCurrentAppClipboardContext($0) }
            ))

            Toggle("Allow Screen Context", isOn: Binding(
                get: { controller.currentAppRule?.allowsScreenContext ?? true },
                set: { controller.setCurrentAppScreenContext($0) }
            ))

            Toggle("Allow Personalization", isOn: Binding(
                get: { controller.currentAppRule?.allowsPersonalization ?? true },
                set: { controller.setCurrentAppPersonalization($0) }
            ))

            if (rule.temporaryPauseUntil ?? .distantPast) > Date() {
                Button("Resume Current App") {
                    controller.resumeCurrentApp()
                }
            } else {
                Button("Pause Current App for 5 Minutes") {
                    controller.pauseCurrentApp()
                }
            }
        } else {
            Text("No focused text app")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Pause Current App") {
                controller.pauseCurrentApp()
            }
            .disabled(true)
        }
    }
}
