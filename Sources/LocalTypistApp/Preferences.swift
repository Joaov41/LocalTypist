import CoreGraphics
import Foundation
import LocalTypistCore

enum ModelBackend: String, CaseIterable, Identifiable {
    case direct
    case server

    var id: String { rawValue }

    var title: String {
        switch self {
        case .direct: "Direct libllama"
        case .server: "llama-server"
        }
    }
}

extension ModelBackend {
    var runtimeBackend: ModelRuntimeBackend {
        switch self {
        case .direct: .direct
        case .server: .server
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    private enum Key {
        static let modelBackend = "modelBackend"
        static let modelPath = "modelPath"
        static let llamaServerPath = "llamaServerPath"
        static let serverPort = "serverPort"
        static let directContextSize = "directContextSize"
        static let directGPULayers = "directGPULayers"
        static let directThreads = "directThreads"
        static let autoLoadDirectModel = "autoLoadDirectModel"
        static let autoStartServer = "autoStartServer"
        static let completionsEnabled = "completionsEnabled"
        static let showAccessoryButton = "showAccessoryButton"
        static let clipboardContextEnabled = "clipboardContextEnabled"
        static let screenContextEnabled = "screenContextEnabled"
        static let screenContextMaxCharacters = "screenContextMaxCharacters"
        static let midLineCompletionsEnabled = "midLineCompletionsEnabled"
        static let includeTrailingSpace = "includeTrailingSpace"
        static let suppressTypos = "suppressTypos"
        static let showSuggestedFixes = "showSuggestedFixes"
        static let emojiSuggestionsEnabled = "emojiSuggestionsEnabled"
        static let collectInputsForPersonalization = "collectInputsForPersonalization"
        static let storeInputsWithoutAcceptedCompletions = "storeInputsWithoutAcceptedCompletions"
        static let personalizationStrength = "personalizationStrength"
        static let maxLength = "maxLength"
        static let customInstructions = "customInstructions"
        static let appRules = "appRules"
        static let shortcutSet = "shortcutSet"
    }

    @Published var modelBackend: ModelBackend {
        didSet { defaults.set(modelBackend.rawValue, forKey: Key.modelBackend) }
    }
    @Published var modelPath: String {
        didSet { defaults.set(modelPath, forKey: Key.modelPath) }
    }
    @Published var llamaServerPath: String {
        didSet { defaults.set(llamaServerPath, forKey: Key.llamaServerPath) }
    }
    @Published var serverPort: Int {
        didSet { defaults.set(serverPort, forKey: Key.serverPort) }
    }
    @Published var directContextSize: Int {
        didSet { defaults.set(directContextSize, forKey: Key.directContextSize) }
    }
    @Published var directGPULayers: Int {
        didSet { defaults.set(directGPULayers, forKey: Key.directGPULayers) }
    }
    @Published var directThreads: Int {
        didSet { defaults.set(directThreads, forKey: Key.directThreads) }
    }
    @Published var autoLoadDirectModel: Bool {
        didSet { defaults.set(autoLoadDirectModel, forKey: Key.autoLoadDirectModel) }
    }
    @Published var autoStartServer: Bool {
        didSet { defaults.set(autoStartServer, forKey: Key.autoStartServer) }
    }
    @Published var completionsEnabled: Bool {
        didSet { defaults.set(completionsEnabled, forKey: Key.completionsEnabled) }
    }
    @Published var showAccessoryButton: Bool {
        didSet { defaults.set(showAccessoryButton, forKey: Key.showAccessoryButton) }
    }
    @Published var clipboardContextEnabled: Bool {
        didSet { defaults.set(clipboardContextEnabled, forKey: Key.clipboardContextEnabled) }
    }
    @Published var screenContextEnabled: Bool {
        didSet { defaults.set(screenContextEnabled, forKey: Key.screenContextEnabled) }
    }
    @Published var screenContextMaxCharacters: Int {
        didSet { defaults.set(screenContextMaxCharacters, forKey: Key.screenContextMaxCharacters) }
    }
    @Published var midLineCompletionsEnabled: Bool {
        didSet { defaults.set(midLineCompletionsEnabled, forKey: Key.midLineCompletionsEnabled) }
    }
    @Published var includeTrailingSpace: Bool {
        didSet { defaults.set(includeTrailingSpace, forKey: Key.includeTrailingSpace) }
    }
    @Published var suppressTypos: Bool {
        didSet { defaults.set(suppressTypos, forKey: Key.suppressTypos) }
    }
    @Published var showSuggestedFixes: Bool {
        didSet { defaults.set(showSuggestedFixes, forKey: Key.showSuggestedFixes) }
    }
    @Published var emojiSuggestionsEnabled: Bool {
        didSet { defaults.set(emojiSuggestionsEnabled, forKey: Key.emojiSuggestionsEnabled) }
    }
    @Published var collectInputsForPersonalization: Bool {
        didSet { defaults.set(collectInputsForPersonalization, forKey: Key.collectInputsForPersonalization) }
    }
    @Published var storeInputsWithoutAcceptedCompletions: Bool {
        didSet { defaults.set(storeInputsWithoutAcceptedCompletions, forKey: Key.storeInputsWithoutAcceptedCompletions) }
    }
    @Published var personalizationStrength: Double {
        didSet { defaults.set(personalizationStrength, forKey: Key.personalizationStrength) }
    }
    @Published var maxLength: CompletionLength {
        didSet { defaults.set(maxLength.rawValue, forKey: Key.maxLength) }
    }
    @Published var customInstructions: String {
        didSet { defaults.set(customInstructions, forKey: Key.customInstructions) }
    }
    @Published var appRules: [AppRule] {
        didSet { saveRules() }
    }
    @Published var shortcutSet: ShortcutSet {
        didSet { saveShortcutSet() }
    }

    private let defaults = UserDefaults.standard

    init() {
        let modelDefault = ""
        let serverDefault = "/opt/homebrew/bin/llama-server"

        modelBackend = ModelBackend(rawValue: defaults.string(forKey: Key.modelBackend) ?? "") ?? .direct
        modelPath = defaults.string(forKey: Key.modelPath) ?? modelDefault
        llamaServerPath = defaults.string(forKey: Key.llamaServerPath) ?? serverDefault
        serverPort = defaults.object(forKey: Key.serverPort) as? Int ?? 18080
        directContextSize = defaults.object(forKey: Key.directContextSize) as? Int ?? 4096
        directGPULayers = defaults.object(forKey: Key.directGPULayers) as? Int ?? 99
        directThreads = defaults.object(forKey: Key.directThreads) as? Int ?? max(2, ProcessInfo.processInfo.processorCount - 2)
        autoLoadDirectModel = defaults.object(forKey: Key.autoLoadDirectModel) as? Bool ?? true
        autoStartServer = defaults.object(forKey: Key.autoStartServer) as? Bool ?? false
        completionsEnabled = defaults.object(forKey: Key.completionsEnabled) as? Bool ?? true
        showAccessoryButton = defaults.object(forKey: Key.showAccessoryButton) as? Bool ?? true
        clipboardContextEnabled = defaults.object(forKey: Key.clipboardContextEnabled) as? Bool ?? false
        screenContextEnabled = defaults.object(forKey: Key.screenContextEnabled) as? Bool ?? false
        screenContextMaxCharacters = defaults.object(forKey: Key.screenContextMaxCharacters) as? Int ?? 1_200
        midLineCompletionsEnabled = defaults.object(forKey: Key.midLineCompletionsEnabled) as? Bool ?? true
        includeTrailingSpace = defaults.object(forKey: Key.includeTrailingSpace) as? Bool ?? true
        suppressTypos = defaults.object(forKey: Key.suppressTypos) as? Bool ?? true
        showSuggestedFixes = defaults.object(forKey: Key.showSuggestedFixes) as? Bool ?? true
        emojiSuggestionsEnabled = defaults.object(forKey: Key.emojiSuggestionsEnabled) as? Bool ?? true
        collectInputsForPersonalization = defaults.object(forKey: Key.collectInputsForPersonalization) as? Bool ?? false
        storeInputsWithoutAcceptedCompletions = defaults.object(forKey: Key.storeInputsWithoutAcceptedCompletions) as? Bool ?? false
        personalizationStrength = defaults.object(forKey: Key.personalizationStrength) as? Double ?? 0.25
        maxLength = CompletionLength(rawValue: defaults.integer(forKey: Key.maxLength)) ?? .medium
        customInstructions = defaults.string(forKey: Key.customInstructions) ?? ""

        if let data = defaults.data(forKey: Key.appRules),
           let decoded = try? JSONDecoder().decode([AppRule].self, from: data) {
            appRules = decoded
        } else {
            appRules = []
        }

        if let data = defaults.data(forKey: Key.shortcutSet),
           let decoded = try? JSONDecoder().decode(ShortcutSet.self, from: data) {
            shortcutSet = decoded
        } else {
            shortcutSet = Self.defaultShortcutSet
        }
        mergeDefaultRules()
        normalizeLegacyRulePresentation()
        normalizeKnownCompatibilityRules()
        normalizeLegacyShortcutBindings()
    }

    func rule(for bundleID: String, appName: String) -> AppRule {
        if let rule = appRules.first(where: { $0.bundleID == bundleID }) {
            return rule
        }
        return AppRule(bundleID: bundleID, appName: appName)
    }

    func upsertRule(_ rule: AppRule) {
        if let index = appRules.firstIndex(where: { $0.bundleID == rule.bundleID }) {
            appRules[index] = rule
        } else {
            appRules.append(rule)
        }
    }

    func temporarilyPause(bundleID: String, appName: String, minutes: TimeInterval = 5) {
        var rule = rule(for: bundleID, appName: appName)
        rule.temporaryPauseUntil = Date().addingTimeInterval(minutes * 60)
        upsertRule(rule)
    }

    func rememberSeenApp(bundleID: String, appName: String) -> AppRule {
        let rule = rule(for: bundleID, appName: appName)
        upsertRule(rule)
        return rule
    }

    private func mergeDefaultRules() {
        var merged = appRules
        for defaultRule in AppRuleDefaults.known where !merged.contains(where: { $0.bundleID == defaultRule.bundleID }) {
            merged.append(defaultRule)
        }
        appRules = merged.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
    }

    private func normalizeLegacyRulePresentation() {
        var updated = appRules
        var changed = false

        for index in updated.indices {
            guard updated[index].bundleID == "com.apple.TextEdit" else { continue }
            guard updated[index].insertionStrategy == .automatic else { continue }
            guard !updated[index].troubleshootingMode else { continue }
            guard updated[index].mirrorMode else { continue }

            updated[index].mirrorMode = false
            changed = true
        }

        if changed {
            appRules = updated.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
        }
    }

    private func normalizeKnownCompatibilityRules() {
        var updated = appRules
        var changed = false

        for index in updated.indices {
            switch updated[index].bundleID {
            case "com.openai.codex":
                guard updated[index].insertionStrategy != .pasteboard else { continue }
                updated[index].insertionStrategy = .pasteboard
                changed = true
            case "com.microsoft.teams2", "com.microsoft.teams":
                if updated[index].insertionStrategy != .pasteboard {
                    updated[index].insertionStrategy = .pasteboard
                    changed = true
                }
                if updated[index].mirrorMode == true {
                    updated[index].mirrorMode = false
                    changed = true
                }
                if updated[index].troubleshootingMode == true {
                    updated[index].troubleshootingMode = false
                    changed = true
                }
            default:
                continue
            }
        }

        if changed {
            appRules = updated.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
        }
    }

    private func saveRules() {
        guard let data = try? JSONEncoder().encode(appRules) else { return }
        defaults.set(data, forKey: Key.appRules)
    }

    private func saveShortcutSet() {
        guard let data = try? JSONEncoder().encode(shortcutSet) else { return }
        defaults.set(data, forKey: Key.shortcutSet)
    }

    private static var defaultShortcutSet: ShortcutSet {
        let forceModifiers = normalizedModifiers([.maskControl, .maskAlternate])
        let pauseModifiers = normalizedModifiers([.maskControl, .maskAlternate, .maskCommand])
        let toggleModifiers = normalizedModifiers([.maskControl, .maskAlternate, .maskCommand, .maskShift])
        let shiftModifiers = normalizedModifiers([.maskShift])

        return ShortcutSet(
            acceptNextWord: KeyShortcut(keyCode: 48),
            acceptFullCompletion: KeyShortcut(keyCode: 48, modifiers: shiftModifiers),
            dismissSuggestion: KeyShortcut(keyCode: 53),
            forceCompletion: KeyShortcut(keyCode: 49, modifiers: forceModifiers),
            pauseCurrentApp: KeyShortcut(keyCode: 1, modifiers: pauseModifiers),
            toggleCompletions: KeyShortcut(keyCode: 3, modifiers: toggleModifiers)
        )
    }

    private static var shortcutSetsToMigrate: [ShortcutSet] {
        let forceModifiers = normalizedModifiers([.maskControl, .maskAlternate])
        let pauseModifiers = normalizedModifiers([.maskControl, .maskAlternate, .maskCommand])
        let toggleModifiers = normalizedModifiers([.maskControl, .maskAlternate, .maskCommand, .maskShift])
        let alternateModifiers = normalizedModifiers([.maskAlternate])

        return [
            ShortcutSet(
                acceptNextWord: KeyShortcut(keyCode: 48),
                acceptFullCompletion: KeyShortcut(keyCode: 50),
                dismissSuggestion: KeyShortcut(keyCode: 53),
                forceCompletion: KeyShortcut(keyCode: 49, modifiers: forceModifiers),
                pauseCurrentApp: KeyShortcut(keyCode: 1, modifiers: pauseModifiers),
                toggleCompletions: KeyShortcut(keyCode: 3, modifiers: toggleModifiers)
            ),
            ShortcutSet(
                acceptNextWord: KeyShortcut(keyCode: 48, modifiers: alternateModifiers),
                acceptFullCompletion: KeyShortcut(keyCode: 48),
                dismissSuggestion: KeyShortcut(keyCode: 53),
                forceCompletion: KeyShortcut(keyCode: 49, modifiers: forceModifiers),
                pauseCurrentApp: KeyShortcut(keyCode: 1, modifiers: pauseModifiers),
                toggleCompletions: KeyShortcut(keyCode: 3, modifiers: toggleModifiers)
            )
        ]
    }

    private func normalizeLegacyShortcutBindings() {
        guard Self.shortcutSetsToMigrate.contains(shortcutSet) else {
            return
        }
        shortcutSet = Self.defaultShortcutSet
        saveShortcutSet()
    }

    private static func normalizedModifiers(_ flags: CGEventFlags) -> UInt64 {
        ShortcutModifierNormalizer.normalized(flags)
    }
}
