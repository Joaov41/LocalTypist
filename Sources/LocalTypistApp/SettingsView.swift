import AppKit
import LocalTypistCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var controller: CompletionController

    @State private var selection: SettingsSection = .setup

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.icon)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .navigationTitle("LocalTypist")
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch selection {
                    case .setup:
                        SetupPane()
                    case .general:
                        GeneralPane()
                    case .model:
                        ModelPane()
                    case .completion:
                        CompletionPane()
                    case .emoji:
                        EmojiPane()
                    case .personalization:
                        PersonalizationPane()
                    case .context:
                        ContextPane()
                    case .apps:
                        AppRulesPane()
                    case .statistics:
                        StatisticsPane()
                    case .about:
                        AboutPane()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            .navigationTitle(selection.title)
        }
    }
}

private enum SettingsSection: String, CaseIterable, Identifiable {
    case setup
    case general
    case model
    case completion
    case emoji
    case personalization
    case context
    case apps
    case statistics
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .setup: "Setup"
        case .general: "General"
        case .model: "Model"
        case .completion: "Completion"
        case .emoji: "Emoji"
        case .personalization: "Personalization"
        case .context: "Context"
        case .apps: "App Settings"
        case .statistics: "Statistics"
        case .about: "About"
        }
    }

    var icon: String {
        switch self {
        case .setup: "checkmark.seal"
        case .general: "gearshape"
        case .model: "cpu"
        case .completion: "text.cursor"
        case .emoji: "face.smiling"
        case .personalization: "wand.and.stars"
        case .context: "doc.on.clipboard"
        case .apps: "slider.horizontal.3"
        case .statistics: "chart.bar"
        case .about: "info.circle"
        }
    }
}

private struct SetupPane: View {
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var controller: CompletionController
    @State private var refreshID = UUID()

    var body: some View {
        SettingsCard {
            Text("Setup Status")
                .font(.headline)

            ForEach(SetupDiagnostics.checks(preferences: preferences, controller: controller)) { check in
                SetupCheckRow(check: check) {
                    performAction(for: check.id)
                }
                if check.id != "backend" {
                    Divider()
                }
            }
        }
        .id(refreshID)

        SettingsCard {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Completion Engine")
                        .font(.headline)
                    Text(engineStatus)
                        .foregroundStyle(.secondary)
                    Text(controller.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(controller.lastGenerationDiagnostic)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Button(controller.directModelLoaded ? "Unload Model" : "Load Model") {
                    controller.directModelLoaded ? controller.unloadDirectModel() : controller.loadDirectModel()
                }
            }
        }
    }

    private func performAction(for id: String) {
        switch id {
        case "accessibility":
            controller.requestAccessibilityPermission()
        case "inputMonitoring":
            _ = SetupDiagnostics.requestInputMonitoringAccess()
            SetupDiagnostics.openInputMonitoringSettings()
        case "screen":
            _ = SetupDiagnostics.requestScreenCaptureAccess()
        case "model":
            if FileManager.default.fileExists(atPath: preferences.modelPath) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: preferences.modelPath)])
            } else {
                chooseModel()
            }
        case "runtime":
            NSWorkspace.shared.open(URL(fileURLWithPath: "/opt/homebrew/opt", isDirectory: true))
        case "backend":
            controller.directModelLoaded ? controller.unloadDirectModel() : controller.loadDirectModel()
        default:
            break
        }
        refreshID = UUID()
    }

    private func chooseModel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url {
            preferences.modelPath = url.path
        }
    }

    private var engineStatus: String {
        controller.directModelLoaded ? "The GGUF model is loaded in process." : "The GGUF model will load in process on the first completion."
    }
}

private struct SetupCheckRow: View {
    var check: SetupCheck
    var action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: iconName)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(color)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 4) {
                Text(check.title)
                Text(check.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            Button(buttonTitle) {
                action()
            }
            .disabled(check.state == .ready && check.id != "model" && check.id != "backend")
        }
    }

    private var iconName: String {
        switch check.state {
        case .ready: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .blocked: "xmark.circle.fill"
        }
    }

    private var color: Color {
        switch check.state {
        case .ready: .green
        case .warning: .orange
        case .blocked: .red
        }
    }

    private var buttonTitle: String {
        switch check.id {
        case "accessibility": check.state == .ready ? "Granted" : "Grant"
        case "inputMonitoring": check.state == .ready ? "Granted" : "Open Settings"
        case "screen": check.state == .ready ? "Granted" : "Grant"
        case "model": check.state == .ready ? "Reveal" : "Choose in Model"
        case "runtime": check.state == .ready ? "Ready" : "Reveal Homebrew"
        case "backend": check.state == .ready ? "Ready" : "Start"
        default: check.state.title
        }
    }
}

private struct GeneralPane: View {
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var controller: CompletionController
    @StateObject private var loginItems = LoginItemManager()

    var body: some View {
        SettingsCard {
            Toggle("Enable completions by default", isOn: Binding(
                get: { preferences.completionsEnabled },
                set: { controller.setGlobalCompletionsEnabled($0) }
            ))
            Divider()
            Toggle("Load direct model automatically", isOn: $preferences.autoLoadDirectModel)
            Text("When direct mode is selected, LocalTypist loads Gemma in the background after launch.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            Toggle("Auto-start model server", isOn: $preferences.autoStartServer)
                .disabled(true)
            Text("Legacy setting. Inline completions always use the direct GGUF backend.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            Toggle("Show floating accessory button", isOn: $preferences.showAccessoryButton)
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Launch automatically at login")
                    Text(loginItems.statusDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Launch automatically at login", isOn: Binding(
                    get: { loginItems.isEnabled },
                    set: { loginItems.setEnabled($0) }
                ))
                .labelsHidden()
            }
            Divider()
            HStack {
                Text("Current app")
                Spacer()
                Text(controller.currentAppName)
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Text("Status")
                Spacer()
                Text(controller.statusMessage)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ModelPane: View {
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var controller: CompletionController

    var body: some View {
        SettingsCard {
            LabeledContent("Backend") {
                Text("Direct GGUF")
                    .foregroundStyle(.secondary)
            }
            Text("Server backend preferences are preserved for compatibility but are inactive for inline completions.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Backend self-test")
                    Text(controller.modelSelfTestMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                if controller.isModelSelfTestRunning {
                    ProgressView()
                        .controlSize(.small)
                }
                Button("Run Test") {
                    controller.runModelSelfTest()
                }
                .disabled(controller.isModelSelfTestRunning)
            }

            Divider()

            LabeledContent("GGUF Model") {
                HStack {
                    TextField("Model path", text: $preferences.modelPath)
                        .textFieldStyle(.roundedBorder)
                    Button("Choose") { chooseModel() }
                }
            }

            Divider()

            Stepper(value: $preferences.directContextSize, in: 1024...32768, step: 512) {
                Text("Context size: \(preferences.directContextSize)")
            }
            Stepper(value: $preferences.directGPULayers, in: 0...999) {
                Text("GPU layers: \(preferences.directGPULayers)")
            }
            Stepper(value: $preferences.directThreads, in: 1...ProcessInfo.processInfo.processorCount) {
                Text("Threads: \(preferences.directThreads)")
            }
            Divider()
            HStack {
                Text(controller.directModelLoaded ? "Direct model loaded" : "Direct model not loaded")
                    .foregroundStyle(.secondary)
                Spacer()
                Button(controller.directModelLoaded ? "Unload Direct Model" : "Load Direct Model") {
                    controller.directModelLoaded ? controller.unloadDirectModel() : controller.loadDirectModel()
                }
            }

            DisclosureGroup("Legacy server settings") {
                LabeledContent("llama-server") {
                    HStack {
                        TextField("Binary path", text: $preferences.llamaServerPath)
                            .textFieldStyle(.roundedBorder)
                        Button("Choose") { chooseServer() }
                    }
                }

                Divider()

                Stepper(value: $preferences.serverPort, in: 1024...65535) {
                    Text("Server port: \(preferences.serverPort)")
                }

                Divider()

                Text("These values remain stored for upgrade compatibility and are not used by the inline completion loop.")
                    .foregroundStyle(.secondary)
            }
            .disabled(true)
        }
    }

    private func chooseModel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url {
            preferences.modelPath = url.path
        }
    }

    private func chooseServer() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url {
            preferences.llamaServerPath = url.path
        }
    }
}

private struct CompletionPane: View {
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        SettingsCard {
            Picker("Maximum completion length", selection: $preferences.maxLength) {
                ForEach(CompletionLength.allCases, id: \.self) { length in
                    Text(length.title).tag(length)
                }
            }
            Divider()
            Toggle("Enable mid-line completions", isOn: $preferences.midLineCompletionsEnabled)
                .disabled(true)
            Text("Legacy setting. The current loop always sends prefix and suffix context directly to the GGUF model.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            Toggle("Include trailing space for next-word acceptance", isOn: $preferences.includeTrailingSpace)
            Divider()
            Toggle("Enable spelling suggestions", isOn: $preferences.suppressTypos)
            Divider()
            Toggle("Show suggested fixes", isOn: $preferences.showSuggestedFixes)
                .disabled(!preferences.suppressTypos)
                .padding(.leading, 18)
            Divider()
            Text("Shortcuts")
                .font(.headline)
            ShortcutRow(
                title: "Complete only the next word",
                detail: "Accepts the first word from the visible suggestion.",
                shortcut: Binding(
                    get: { preferences.shortcutSet.acceptNextWord },
                    set: { preferences.shortcutSet.acceptNextWord = $0 }
                )
            )
            ShortcutRow(
                title: "Accept full suggestion",
                detail: "Accepts the entire visible suggestion.",
                shortcut: Binding(
                    get: { preferences.shortcutSet.acceptFullCompletion },
                    set: { preferences.shortcutSet.acceptFullCompletion = $0 }
                )
            )
            ShortcutRow(
                title: "Dismiss suggestion",
                detail: "Hides the current suggestion.",
                shortcut: Binding(
                    get: { preferences.shortcutSet.dismissSuggestion },
                    set: { preferences.shortcutSet.dismissSuggestion = $0 }
                )
            )
            ShortcutRow(
                title: "Force-activate completions",
                detail: "Requests a suggestion in the current text field.",
                shortcut: Binding(
                    get: { preferences.shortcutSet.forceCompletion },
                    set: { preferences.shortcutSet.forceCompletion = $0 }
                )
            )
            ShortcutRow(
                title: "Temporarily pause current app",
                detail: "Pauses suggestions in the frontmost app for five minutes.",
                shortcut: Binding(
                    get: { preferences.shortcutSet.pauseCurrentApp },
                    set: { preferences.shortcutSet.pauseCurrentApp = $0 }
                )
            )
            ShortcutRow(
                title: "Toggle completions globally",
                detail: "Starts or stops LocalTypist's text-field monitor.",
                shortcut: Binding(
                    get: { preferences.shortcutSet.toggleCompletions },
                    set: { preferences.shortcutSet.toggleCompletions = $0 }
                )
            )
        }
    }
}

private struct ShortcutRow: View {
    var title: String
    var detail: String
    @Binding var shortcut: KeyShortcut

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            ShortcutRecorderButton(shortcut: $shortcut)
                .frame(minWidth: 132, alignment: .trailing)
        }
    }
}

private struct EmojiPane: View {
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        SettingsCard {
            Toggle("Suggest emoji shortcodes", isOn: $preferences.emojiSuggestionsEnabled)
                .disabled(true)
            Text("Legacy setting. Emoji suggestions are no longer part of automatic inline completions.")
                .foregroundStyle(.secondary)
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                GridRow {
                    Text(":smile").font(.system(.body, design: .monospaced))
                    Text("😊")
                }
                GridRow {
                    Text(":rocket").font(.system(.body, design: .monospaced))
                    Text("🚀")
                }
                GridRow {
                    Text(":check").font(.system(.body, design: .monospaced))
                    Text("✅")
                }
            }
            .foregroundStyle(.secondary)
        }
    }
}

private struct ContextPane: View {
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        SettingsCard {
            Toggle("Use clipboard for context", isOn: $preferences.clipboardContextEnabled)
                .disabled(true)
            Text("Legacy setting. Clipboard text is not used by inline completions.")
                .foregroundStyle(.secondary)
        }

        SettingsCard {
            Toggle("Use screen text for context", isOn: $preferences.screenContextEnabled)
                .disabled(true)
            Text("Legacy setting. Screen OCR context is not used by inline completions.")
                .foregroundStyle(.secondary)
            Stepper(value: $preferences.screenContextMaxCharacters, in: 300...3_000, step: 100) {
                Text("Maximum screen context: \(preferences.screenContextMaxCharacters) characters")
            }
            .disabled(true)
            Text("The stored value is kept for compatibility.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct PersonalizationPane: View {
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var typingHistoryStore: TypingHistoryStore

    var body: some View {
        SettingsCard {
            Toggle("Collect inputs for personalization", isOn: $preferences.collectInputsForPersonalization)
                .disabled(true)
            Text("Legacy setting. Inline completions no longer collect or use personalization snippets.")
                .foregroundStyle(.secondary)
            Divider()
            Toggle("Store inputs without accepted completions", isOn: $preferences.storeInputsWithoutAcceptedCompletions)
                .disabled(true)
                .padding(.leading, 18)
            Text("When disabled, only text around accepted completions is stored.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 18)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Personalize word choice")
                    Spacer()
                    Text("\(Int(preferences.personalizationStrength * 100))%")
                        .foregroundStyle(.secondary)
                }
                Slider(value: $preferences.personalizationStrength, in: 0...1)
                    .disabled(true)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Existing data")
                    Text("\(typingHistoryStore.recordCount) local writing records")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Delete All", role: .destructive) {
                    typingHistoryStore.deleteAll()
                }
                .disabled(typingHistoryStore.recordCount == 0)
            }
        }

        SettingsCard {
            Text("Custom AI Instructions")
                .font(.headline)
            Text("Legacy setting. Custom instructions are not included in inline completion prompts.")
                .foregroundStyle(.secondary)
            TextEditor(text: $preferences.customInstructions)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 160)
                .disabled(true)
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(.quaternary)
                }
        }
    }
}

private struct AppRulesPane: View {
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        SettingsCard {
            if preferences.appRules.isEmpty {
                Text("App-specific rules appear here after LocalTypist sees an app or you pause one from the menu.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach($preferences.appRules) { $rule in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(rule.appName)
                                    .font(.headline)
                                Text(rule.bundleID)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("Enabled", isOn: $rule.enabled)
                                .labelsHidden()
                        }
                        Toggle("Mirror/pill mode", isOn: $rule.mirrorMode)
                        Toggle("Troubleshooting insertion mode", isOn: $rule.troubleshootingMode)
                        Toggle("Allow clipboard context", isOn: $rule.allowsClipboardContext)
                            .disabled(true)
                        Toggle("Allow screen context", isOn: $rule.allowsScreenContext)
                            .disabled(true)
                        Toggle("Allow personalization data", isOn: $rule.allowsPersonalization)
                            .disabled(true)
                        Text("Context and personalization app rules are preserved but inactive for inline completions.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("Insertion", selection: $rule.insertionStrategy) {
                            ForEach(InsertionStrategy.allCases, id: \.self) { strategy in
                                Text(strategy.title).tag(strategy)
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("App-specific instructions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextEditor(text: $rule.customInstructions)
                                .font(.system(.body, design: .monospaced))
                                .frame(minHeight: 54, maxHeight: 90)
                                .disabled(true)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(.quaternary)
                                }
                        }
                    }
                    Divider()
                }
            }
        }
    }
}

private struct StatisticsPane: View {
    @EnvironmentObject private var statsStore: StatsStore

    var body: some View {
        let totals = statsStore.stats.totals

        SettingsCard {
            Text("Local Completion Stats")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 12) {
                GridRow {
                    StatLabel("Generated")
                    Text("\(totals.generatedCount)")
                }
                GridRow {
                    StatLabel("Accepted next word")
                    Text("\(totals.acceptedNextWordCount)")
                }
                GridRow {
                    StatLabel("Accepted full")
                    Text("\(totals.acceptedFullCount)")
                }
                GridRow {
                    StatLabel("Accepted words")
                    Text("\(totals.acceptedWordCount)")
                }
                GridRow {
                    StatLabel("Accepted characters")
                    Text("\(totals.acceptedCharacterCount)")
                }
                GridRow {
                    StatLabel("Average generation")
                    Text(formatLatency(totals.averageGenerationLatencyMilliseconds))
                }
            }

            Divider()

            if statsStore.stats.perDay.isEmpty {
                Text("No completions have been accepted yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(statsStore.stats.perDay.keys.sorted().reversed(), id: \.self) { day in
                    if let dayStats = statsStore.stats.perDay[day] {
                        HStack {
                            Text(day)
                            Spacer()
                            Text("\(dayStats.generatedCount) generated")
                                .foregroundStyle(.secondary)
                            Text("\(dayStats.acceptedNextWordCount + dayStats.acceptedFullCount) accepted")
                                .foregroundStyle(.secondary)
                            Text(formatLatency(dayStats.averageGenerationLatencyMilliseconds))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Divider()

            Button("Reset Statistics", role: .destructive) {
                statsStore.reset()
            }
        }
    }

    private func formatLatency(_ milliseconds: Double?) -> String {
        guard let milliseconds else { return "No samples" }
        if milliseconds >= 1_000 {
            return String(format: "%.1f s avg", milliseconds / 1_000)
        }
        return "\(Int(milliseconds.rounded())) ms avg"
    }
}

private struct StatLabel: View {
    var text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
    }
}

private struct AboutPane: View {
    var body: some View {
        SettingsCard {
            Text("LocalTypist")
                .font(.largeTitle.bold())
            Text("Private local autocomplete for macOS, using your selected GGUF model through llama.cpp.")
                .foregroundStyle(.secondary)
            Text("This project recreates behavior from scratch and does not copy Cotypist binaries, assets, or private data.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
