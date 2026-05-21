import AppKit
import Combine
import LocalTypistCore
import OSLog

@MainActor
final class CompletionController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var currentAppName = "No app"
    @Published private(set) var currentAppRule: AppRule?
    @Published private(set) var statusMessage = "Stopped"
    @Published private(set) var directModelLoaded = false
    @Published private(set) var isModelSelfTestRunning = false
    @Published private(set) var modelSelfTestMessage = "Not tested"
    @Published private(set) var inputMonitoringTapStarted = false
    @Published private(set) var inputMonitoringVerified = false
    @Published private(set) var lastGenerationDiagnostic = "No generation attempts yet."
    @Published var serverManager = LlamaServerManager()

    private let accessibility = AccessibilityMonitor()
    private let overlay = SuggestionPanelController()
    private let accessory = AccessoryButtonController()
    private let injector = TextInjector()
    private let keyboardTap = KeyboardEventTap()
    private let spellCorrectionProvider = SpellCorrectionProvider()
    private let directEngine = DirectLlamaEngine()
    private let screenContextProvider = ScreenContextProvider()
    private let contextSectionBuilder = ContextSectionBuilder()
    private let suggestionGenerator = ModelSuggestionGenerator()
    private let logger = Logger(subsystem: "local.typist.app", category: "CompletionController")

    private weak var preferences: Preferences?
    private weak var statsStore: StatsStore?
    private weak var typingHistoryStore: TypingHistoryStore?
    private var fallbackTimer: Timer?
    private var debounceTask: Task<Void, Never>?
    private var generationTask: Task<Void, Never>?
    private var modelSelfTestTask: Task<Void, Never>?
    private var directModelLoadTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private var generationID = 0
    private var lastCompletionKey = ""
    private var didAttemptInitialStart = false
    private var focusedElement: AXUIElement?
    private var focusedSnapshot: TextSnapshot?
    private var activeRule: AppRule?
    private var keyboardTextBuffer = ""
    private var keyboardTextBufferBundleID: String?
    private let maxKeyboardTextBufferSize = 4_000

    func configure(preferences: Preferences, statsStore: StatsStore, typingHistoryStore: TypingHistoryStore) {
        logger.info("Configuring LocalTypist controller")
        DebugLog.append("configure completionsEnabled=\(preferences.completionsEnabled) backend=\(preferences.modelBackend.rawValue) screenContext=\(preferences.screenContextEnabled)")
        guard self.preferences !== preferences ||
            self.statsStore !== statsStore else {
            return
        }
        self.preferences = preferences
        self.statsStore = statsStore
        self.typingHistoryStore = typingHistoryStore

        keyboardTap.update(shortcuts: preferences.shortcutSet)
        cancellables.removeAll()
        preferences.$shortcutSet
            .sink { [weak self] shortcuts in
                self?.keyboardTap.update(shortcuts: shortcuts)
            }
            .store(in: &cancellables)
        installRuntimeSettingsObservers(preferences: preferences)
        keyboardTap.acceptNextWord = { [weak self] in self?.acceptNextWord() }
        keyboardTap.acceptFullCompletion = { [weak self] in self?.acceptFullCompletion() }
        keyboardTap.dismiss = { [weak self] in self?.dismissSuggestion() }
        keyboardTap.forceCompletion = { [weak self] in self?.forceCompletion() }
        keyboardTap.pauseCurrentApp = { [weak self] in self?.pauseCurrentApp() }
        keyboardTap.toggleCompletions = { [weak self] in self?.toggleCompletions() }
        keyboardTap.inputEvent = { [weak self] event in self?.handleKeyboardInput(event) }
        keyboardTap.observedEvent = { [weak self] in
            self?.inputMonitoringVerified = true
        }
        ensureKeyboardTapRunning()

        NotificationCenter.default.addObserver(
            forName: .localTypistWillTerminate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stop()
                self?.serverManager.stop()
            }
        }

        startAutomaticallyIfReady()
        preloadDirectModelIfNeeded()
    }

    func start(promptForPermission: Bool = true) {
        guard !isRunning else { return }
        guard AccessibilityMonitor.hasPermission(prompt: false) else {
            DebugLog.append("start blocked: accessibility permission missing prompt=\(promptForPermission)")
            statusMessage = "Accessibility permission required"
            if promptForPermission {
                _ = AccessibilityMonitor.hasPermission(prompt: true)
            }
            return
        }

        isRunning = true
        statusMessage = "Watching text fields"
        DebugLog.append("start watching")

        accessibility.start { [weak self] in
            self?.schedulePoll()
        }

        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 1.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.schedulePoll()
            }
        }

        preloadDirectModelIfNeeded()
    }

    func stop() {
        DebugLog.append("stop")
        isRunning = false
        statusMessage = "Stopped"
        accessibility.stop()
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        debounceTask?.cancel()
        debounceTask = nil
        generationTask?.cancel()
        generationTask = nil
        lastCompletionKey = ""
        modelSelfTestTask?.cancel()
        modelSelfTestTask = nil
        directModelLoadTask?.cancel()
        directModelLoadTask = nil
        isModelSelfTestRunning = false
        hideSuggestion()
        accessory.hide()
    }

    func requestAccessibilityPermission() {
        _ = AccessibilityMonitor.hasPermission(prompt: true)
    }

    func startServer() {
        guard let preferences else { return }
        do {
            let config = try runtimeConfig(from: preferences)
            try serverManager.start(
                binaryPath: preferences.llamaServerPath,
                modelPath: config.canonicalModelPath,
                port: config.serverPort
            )
            statusMessage = "Starting model server"
            DebugLog.append("server start modelPath=\(config.canonicalModelPath) port=\(config.serverPort)")
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func stopServer() {
        serverManager.stop()
    }

    func unloadDirectModel() {
        Task {
        await directEngine.unloadAsync()
        await MainActor.run {
            directModelLoaded = false
            statusMessage = "Direct model unloaded"
            lastCompletionKey = ""
        }
        }
    }

    func loadDirectModel() {
        guard let preferences else { return }
        guard directModelLoadTask == nil else {
            statusMessage = "Local model is already loading"
            return
        }
        let config: ModelRuntimeConfig
        do {
            config = try runtimeConfig(from: preferences)
        } catch {
            directModelLoaded = false
            statusMessage = error.localizedDescription
            DebugLog.append("direct load blocked error=\(error.localizedDescription)")
            return
        }
        statusMessage = "Loading local model"
        logger.info("Loading direct model from \(config.canonicalModelPath, privacy: .public)")
        DebugLog.append("direct load modelPath=\(config.canonicalModelPath) ctx=\(config.directContextSize)")
        directModelLoadTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.directEngine.load(
                    modelPath: config.canonicalModelPath,
                    contextSize: config.directContextSize,
                    gpuLayers: config.directGPULayers,
                    threads: config.directThreads
                )
                await MainActor.run {
                    self.directModelLoaded = true
                    self.directModelLoadTask = nil
                    self.statusMessage = "Direct model loaded"
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.directModelLoadTask = nil
                }
            } catch {
                await MainActor.run {
                    self.directModelLoaded = false
                    self.directModelLoadTask = nil
                    self.statusMessage = error.localizedDescription
                    self.logger.error("Direct model load failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    func runModelSelfTest() {
        guard let preferences else { return }
        modelSelfTestTask?.cancel()
        isModelSelfTestRunning = true
        modelSelfTestMessage = "Testing selected backend..."
        statusMessage = "Testing model"

        let config: ModelRuntimeConfig
        do {
            config = try runtimeConfig(from: preferences)
        } catch {
            isModelSelfTestRunning = false
            modelSelfTestMessage = error.localizedDescription
            statusMessage = "Model self-test failed"
            return
        }
        DebugLog.append("self-test backend=\(config.backend.rawValue) modelPath=\(config.canonicalModelPath) ctx=\(config.directContextSize)")

        modelSelfTestTask = Task { [weak self] in
            guard let self else { return }
            let startedAt = Date()
            do {
        let prefix = "Thank you for"
        let suffix = ""
                let raw = try await self.directEngine.complete(
                    prefix: prefix,
                    suffix: suffix,
                    modelPath: config.canonicalModelPath,
                    contextSize: config.directContextSize,
                    gpuLayers: config.directGPULayers,
                    threads: config.directThreads,
                    maxTokens: 6
                )
                await MainActor.run {
                    self.directModelLoaded = true
                }

                try Task.checkCancellation()
                let elapsed = Date().timeIntervalSince(startedAt)
                let preview = InlineCompletionText.normalize(raw)
                await MainActor.run {
                    self.isModelSelfTestRunning = false
                    self.modelSelfTestMessage = preview.isEmpty
                        ? String(format: "Backend responded in %.1f s with empty output.", elapsed)
                        : String(format: "Backend responded in %.1f s: %@", elapsed, preview)
                    self.statusMessage = "Model self-test complete"
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isModelSelfTestRunning = false
                    self.modelSelfTestMessage = "Test cancelled"
                    self.statusMessage = "Model self-test cancelled"
                }
            } catch {
                await MainActor.run {
                    self.isModelSelfTestRunning = false
                    self.modelSelfTestMessage = error.localizedDescription
                    self.statusMessage = "Model self-test failed"
                }
            }
        }
    }

    func forceCompletion() {
        triggerCompletion(manual: true)
    }

    func toggleCompletions() {
        setGlobalCompletionsEnabled(!isRunning)
    }

    func setGlobalCompletionsEnabled(_ enabled: Bool) {
        preferences?.completionsEnabled = enabled
        enabled ? start() : stop()
    }

    private func startAutomaticallyIfReady() {
        guard !didAttemptInitialStart else { return }
        didAttemptInitialStart = true

        guard preferences?.completionsEnabled == true else {
            statusMessage = "Completions disabled"
            return
        }

        start(promptForPermission: false)
    }

    private func preloadDirectModelIfNeeded() {
        guard let preferences,
              preferences.autoLoadDirectModel,
              !directModelLoaded else {
            return
        }

        loadDirectModel()
    }

    private func installRuntimeSettingsObservers(preferences: Preferences) {
        preferences.$modelPath.dropFirst()
            .sink { [weak self] _ in self?.runtimeSettingsChanged() }
            .store(in: &cancellables)
        preferences.$serverPort.dropFirst()
            .sink { [weak self] _ in self?.runtimeSettingsChanged() }
            .store(in: &cancellables)
        preferences.$directContextSize.dropFirst()
            .sink { [weak self] _ in self?.runtimeSettingsChanged() }
            .store(in: &cancellables)
        preferences.$directGPULayers.dropFirst()
            .sink { [weak self] _ in self?.runtimeSettingsChanged() }
            .store(in: &cancellables)
        preferences.$directThreads.dropFirst()
            .sink { [weak self] _ in self?.runtimeSettingsChanged() }
            .store(in: &cancellables)
    }

    private func runtimeSettingsChanged() {
        cancelPendingGeneration(reason: "runtime settings changed")
        directModelLoadTask?.cancel()
        directModelLoadTask = nil
        lastCompletionKey = ""
        Task { [weak self] in
            guard let self else { return }
            await self.directEngine.unloadAsync()
            await MainActor.run {
                self.directModelLoaded = false
                self.statusMessage = "Model runtime changed"
                self.preloadDirectModelIfNeeded()
            }
        }
    }

    private func runtimeConfig(from preferences: Preferences) throws -> ModelRuntimeConfig {
        try ModelRuntimeConfig(
            backend: .direct,
            modelPath: preferences.modelPath,
            serverPort: preferences.serverPort,
            directContextSize: preferences.directContextSize,
            directGPULayers: preferences.directGPULayers,
            directThreads: preferences.directThreads
        )
    }

    func pauseCurrentApp() {
        guard let preferences,
              let snapshot = accessibility.snapshot() else { return }
        preferences.temporarilyPause(bundleID: snapshot.bundleID, appName: snapshot.appName)
        currentAppRule = preferences.rule(for: snapshot.bundleID, appName: snapshot.appName)
        activeRule = currentAppRule
        hideSuggestion()
        statusMessage = "Paused \(snapshot.appName) for 5 minutes"
    }

    func resumeCurrentApp() {
        guard let currentAppRule else { return }
        var rule = currentAppRule
        rule.temporaryPauseUntil = nil
        preferences?.upsertRule(rule)
        self.currentAppRule = rule
        activeRule = rule
        statusMessage = "Resumed \(rule.appName)"
    }

    func setCurrentAppEnabled(_ enabled: Bool) {
        updateCurrentAppRule { $0.enabled = enabled }
        statusMessage = enabled ? "Enabled current app" : "Disabled current app"
    }

    func setCurrentAppMirrorMode(_ enabled: Bool) {
        updateCurrentAppRule { $0.mirrorMode = enabled }
        statusMessage = enabled ? "Mirror mode enabled" : "Mirror mode disabled"
    }

    func setCurrentAppTroubleshootingMode(_ enabled: Bool) {
        updateCurrentAppRule { $0.troubleshootingMode = enabled }
        statusMessage = enabled ? "Troubleshooting mode enabled" : "Troubleshooting mode disabled"
    }

    func setCurrentAppClipboardContext(_ enabled: Bool) {
        updateCurrentAppRule { $0.allowsClipboardContext = enabled }
        statusMessage = enabled ? "Clipboard context allowed" : "Clipboard context blocked"
    }

    func setCurrentAppScreenContext(_ enabled: Bool) {
        updateCurrentAppRule { $0.allowsScreenContext = enabled }
        statusMessage = enabled ? "Screen context allowed" : "Screen context blocked"
    }

    func setCurrentAppPersonalization(_ enabled: Bool) {
        updateCurrentAppRule { $0.allowsPersonalization = enabled }
        statusMessage = enabled ? "Personalization allowed" : "Personalization blocked"
    }

    func acceptNextWord() {
        guard let candidate = overlay.candidate else { return }
        let text: String
        if candidate.kind == .completion {
            let nextWord = InlineCompletionText.nextWordInsertText(
                from: candidate.fullInsertText,
                includeTrailingSpace: preferences?.includeTrailingSpace ?? true
            )
            text = InlineCompletionText.insertText(
                nextWord,
                after: acceptancePrefix(for: candidate)
            )
        } else {
            text = candidate.nextWordInsertText
        }
        accept(candidate: candidate, text: text, acceptanceKind: .nextWord)
    }

    func acceptFullCompletion() {
        guard let candidate = overlay.candidate else { return }
        let text = candidate.kind == .completion
            ? InlineCompletionText.insertText(
                candidate.fullInsertText,
                after: acceptancePrefix(for: candidate)
            )
            : candidate.fullInsertText
        accept(candidate: candidate, text: text, acceptanceKind: .full)
    }

    func dismissSuggestion() {
        hideSuggestion()
    }

    private func handleKeyboardInput(_ event: KeyboardInputEvent) {
        syncKeyboardTextBufferApp()

        switch event {
        case .text(let text):
            keyboardTextBuffer.append(text)
            if keyboardTextBuffer.count > maxKeyboardTextBufferSize {
                keyboardTextBuffer = String(keyboardTextBuffer.suffix(maxKeyboardTextBufferSize))
            }
            if overlay.isVisible { hideSuggestion() }
            schedulePoll()
        case .deleteBackward:
            if !keyboardTextBuffer.isEmpty {
                keyboardTextBuffer.removeLast()
            }
            if overlay.isVisible { hideSuggestion() }
            schedulePoll()
        case .newline:
            keyboardTextBuffer.append("\n")
            if keyboardTextBuffer.count > maxKeyboardTextBufferSize {
                keyboardTextBuffer = String(keyboardTextBuffer.suffix(maxKeyboardTextBufferSize))
            }
            if overlay.isVisible { hideSuggestion() }
        case .dismissingKey:
            if overlay.isVisible { hideSuggestion() }
        }
    }

    private func schedulePoll(delayNanoseconds: UInt64 = 220_000_000) {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.triggerCompletion(manual: false)
            }
        }
    }

    private func fallbackKeyboardSnapshot() -> TextSnapshot? {
        syncKeyboardTextBufferApp()

        guard accessibility.hasFocusedTextInputCandidate() else {
            keyboardTextBuffer = ""
            DebugLog.append("keyboard fallback skipped: focused element is not text input")
            return nil
        }

        let before = keyboardTextBuffer
        guard before.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else {
            return nil
        }

        let app = NSWorkspace.shared.frontmostApplication
        let bundleID = app?.bundleIdentifier ?? keyboardTextBufferBundleID ?? "unknown"
        let appName = app?.localizedName ?? bundleID
        let mouse = NSEvent.mouseLocation

        return TextSnapshot(
            bundleID: bundleID,
            appName: appName,
            beforeCursor: before,
            afterCursor: "",
            selectedRange: NSRange(location: before.utf16.count, length: 0),
            caretFrame: CGRect(x: mouse.x, y: mouse.y, width: 1, height: 18),
            isSecureField: false
        )
    }

    private func syncKeyboardTextBuffer(with snapshot: TextSnapshot) {
        keyboardTextBufferBundleID = snapshot.bundleID
        keyboardTextBuffer = String(snapshot.beforeCursor.suffix(maxKeyboardTextBufferSize))
    }

    private func syncKeyboardTextBufferApp() {
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
        if keyboardTextBufferBundleID != bundleID {
            keyboardTextBufferBundleID = bundleID
            keyboardTextBuffer = ""
        }
    }

    private func triggerCompletion(manual: Bool) {
        guard isRunning || manual, let preferences else {
            DebugLog.append("trigger skipped: stopped manual=\(manual) hasPreferences=\(self.preferences != nil)")
            return
        }
        guard preferences.completionsEnabled || manual else {
            hideSuggestion()
            accessory.hide()
            DebugLog.append("trigger skipped: completions disabled")
            return
        }

        let accessibilitySnapshot = accessibility.snapshot()
        guard let snapshot = accessibilitySnapshot ?? fallbackKeyboardSnapshot() else {
            hideSuggestion()
            accessory.hide()
            DebugLog.append("trigger skipped: no accessibility snapshot or keyboard buffer")
            return
        }

        currentAppName = snapshot.appName
        focusedElement = accessibility.focusedElement
        focusedSnapshot = snapshot
        if accessibilitySnapshot != nil {
            syncKeyboardTextBuffer(with: snapshot)
        } else {
            DebugLog.append("trigger using keyboard buffer fallback app=\(snapshot.appName) beforeLen=\(snapshot.beforeCursor.count)")
        }
        DebugLog.append("trigger snapshot app=\(snapshot.appName) bundle=\(snapshot.bundleID) beforeLen=\(snapshot.beforeCursor.count) afterLen=\(snapshot.afterCursor.count) secure=\(snapshot.isSecureField) manual=\(manual)")

        guard !snapshot.isSecureField else {
            hideSuggestion()
            accessory.hide()
            statusMessage = "Secure field ignored"
            DebugLog.append("trigger skipped: secure field")
            return
        }

        let rule = preferences.rememberSeenApp(bundleID: snapshot.bundleID, appName: snapshot.appName)
        activeRule = rule
        currentAppRule = rule
        if rule.enabled == false || (rule.temporaryPauseUntil ?? .distantPast) > Date() {
            hideSuggestion()
            accessory.hide()
            statusMessage = "\(snapshot.appName) paused"
            DebugLog.append("trigger skipped: app rule disabledOrPaused app=\(snapshot.appName) enabled=\(rule.enabled)")
            return
        }

        updateAccessoryButton(snapshot: snapshot, preferences: preferences, force: manual)

        let prefix = snapshot.beforeCursor
        let suffix = accessibilitySnapshot == nil ? "" : snapshot.afterCursor
        guard !prefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            hideSuggestion()
            DebugLog.append("trigger skipped: empty prefix")
            return
        }

        if preferences.suppressTypos,
           preferences.showSuggestedFixes,
           let fixCandidate = spellCorrectionProvider.candidate(beforeCursor: prefix) {
            cancelPendingGeneration(reason: "completed-word spelling fix")
            overlay.show(
                candidate: fixCandidate,
                near: snapshot.caretFrame,
                mirrorMode: rule.mirrorMode || rule.troubleshootingMode,
                shortcutHints: shortcutHints(from: preferences)
            )
            showSuggestionControls()
            statusMessage = "Suggested typo fix"
            lastGenerationDiagnostic = "Completed-word spelling fix"
            DebugLog.append("suggested completed-word typo fix app=\(snapshot.appName)")
            return
        }

        let completionKey = "\(snapshot.bundleID)|\(prefix.suffix(240))|\(suffix.prefix(120))"
        guard manual || completionKey != lastCompletionKey else {
            DebugLog.append("trigger skipped: duplicate direct context")
            return
        }
        lastCompletionKey = completionKey

        let runtime: ModelRuntimeConfig
        do {
            runtime = try runtimeConfig(from: preferences)
        } catch {
            hideSuggestion()
            statusMessage = error.localizedDescription
            DebugLog.append("trigger blocked error=\(error.localizedDescription)")
            return
        }

        statusMessage = directModelLoaded ? "Preparing suggestion" : "Waiting for local model"
        logger.info("Queueing completion for \(snapshot.appName, privacy: .public), manual=\(manual)")
        DebugLog.append("queue direct completion app=\(snapshot.appName) directModelLoaded=\(directModelLoaded) manual=\(manual)")

        generationTask?.cancel()
        generationID += 1
        let requestID = generationID
        let generationStartedAt = Date()
        let mode: CompletionMode = manual ? .forced : .inline
        let includeTrailingSpace = preferences.includeTrailingSpace
        let maxLength = preferences.maxLength
        let allowScreenContext = preferences.screenContextEnabled && rule.allowsScreenContext
        let screenContextMaxCharacters = preferences.screenContextMaxCharacters
        let allowPersonalization = preferences.collectInputsForPersonalization && rule.allowsPersonalization
        let personalizationStrength = preferences.personalizationStrength
        let customInstructions = combinedInstructions(global: preferences.customInstructions, app: rule.customInstructions)

        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let windowText = self.accessibility.focusedWindowContext(maxCharacters: 2_000)
                let screenText = allowScreenContext
                    ? await self.screenContextProvider.visibleText(
                        for: snapshot.bundleID,
                        maxCharacters: screenContextMaxCharacters
                    )
                    : nil
                let personalizationText = allowPersonalization
                    ? self.typingHistoryStore?.context(maxCharacters: 1_000, strength: personalizationStrength)
                    : nil
                let contextSections = self.contextSectionBuilder.sections(
                    snapshot: snapshot,
                    clipboardText: nil,
                    windowText: windowText,
                    screenText: screenText,
                    personalizationText: personalizationText
                )
                let envelope = CompletionContextEnvelope(
                    snapshot: snapshot,
                    contextSections: contextSections,
                    customInstructions: customInstructions,
                    maxLength: maxLength,
                    mode: mode
                )
                var result = try await self.suggestionGenerator.generate(
                    envelope: envelope,
                    includeTrailingSpace: includeTrailingSpace
                ) { prompt, maxTokens in
                    try await self.directEngine.complete(
                        prompt: prompt,
                        modelPath: runtime.canonicalModelPath,
                        contextSize: runtime.directContextSize,
                        gpuLayers: runtime.directGPULayers,
                        threads: runtime.directThreads,
                        maxTokens: maxTokens
                    )
                }
                if result.rankedCandidate == nil,
                   let fallback = try await self.legacyFallbackSuggestion(
                    snapshot: snapshot,
                    runtime: runtime,
                    maxLength: maxLength
                   ) {
                    result = fallback
                }

                await MainActor.run {
                    guard !Task.isCancelled,
                          requestID == self.generationID else {
                        DebugLog.append("direct completion discarded stale id=\(requestID) current=\(self.generationID) cancelled=\(Task.isCancelled)")
                        return
                    }
                    self.directModelLoaded = true
                    self.handleModelSuggestionResult(
                        result,
                        snapshot: snapshot,
                        rule: rule,
                        requestID: requestID,
                        startedAt: generationStartedAt
                    )
                }
            } catch {
                await MainActor.run {
                    guard !Task.isCancelled,
                          requestID == self.generationID else { return }
                    self.hideSuggestion()
                    self.lastGenerationDiagnostic = error.localizedDescription
                    self.statusMessage = "Model unavailable: \(error.localizedDescription)"
                    DebugLog.append("direct completion error id=\(requestID) error=\(error.localizedDescription)")
                    self.logger.error("Generation failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    private func handleModelSuggestionResult(
        _ result: ModelSuggestionGenerationResult,
        snapshot: TextSnapshot,
        rule: AppRule,
        requestID: Int,
        startedAt: Date
    ) {
        guard let preferences else { return }
        let selected = result.rankedCandidate
        DebugLog.append("contextual completion result id=\(requestID) promptLen=\(result.promptLength) rawOptions=\(result.rawOptionCount) processable=\(result.processableOptionCount) selected=\(selected?.candidate.displayText.debugDescription ?? "nil") rejected=\(result.rejectedReasons.prefix(4).joined(separator: ","))")

        guard let selected else {
            if preferences.suppressTypos,
               preferences.showSuggestedFixes,
               let currentWordFix = spellCorrectionProvider.currentWordCandidate(beforeCursor: snapshot.beforeCursor) {
                overlay.show(
                    candidate: currentWordFix,
                    near: snapshot.caretFrame,
                    mirrorMode: rule.mirrorMode || rule.troubleshootingMode,
                    shortcutHints: shortcutHints(from: preferences)
                )
                showSuggestionControls()
                lastGenerationDiagnostic = "Current-word spelling fallback"
                statusMessage = "Suggested typo fix"
                DebugLog.append("direct completion fallback typo fix id=\(requestID) display=\(currentWordFix.displayText.debugDescription)")
                return
            }

            hideSuggestion()
            lastGenerationDiagnostic = result.rejectedReasons.isEmpty
                ? "empty model output"
                : "no acceptable candidate: \(result.rejectedReasons.prefix(3).joined(separator: ", "))"
            statusMessage = "No suggestion: \(lastGenerationDiagnostic)"
            DebugLog.append("direct completion unusable id=\(requestID)")
            return
        }

        var candidate = selected.candidate
        candidate.contextPrefix = snapshot.beforeCursor

        overlay.show(
            candidate: candidate,
            near: snapshot.caretFrame,
            mirrorMode: rule.mirrorMode || rule.troubleshootingMode,
            shortcutHints: shortcutHints(from: preferences)
        )
        showSuggestionControls()
        statsStore?.recordGenerated(latencyMilliseconds: Date().timeIntervalSince(startedAt) * 1_000)
        lastGenerationDiagnostic = "Accepted contextual model output score=\(selected.score) reasons=\(selected.reasons.joined(separator: ","))"
        statusMessage = "Suggestion ready"
        DebugLog.append("overlay requested id=\(requestID) latencyMs=\(Int(Date().timeIntervalSince(startedAt) * 1_000))")
        logger.info("Suggestion ready in \(Date().timeIntervalSince(startedAt), privacy: .public)s")
    }

    private func combinedInstructions(global: String, app: String) -> String {
        [global, app]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private func legacyFallbackSuggestion(
        snapshot: TextSnapshot,
        runtime: ModelRuntimeConfig,
        maxLength: CompletionLength
    ) async throws -> ModelSuggestionGenerationResult? {
        let raw = try await directEngine.complete(
            prefix: snapshot.beforeCursor,
            suffix: snapshot.afterCursor,
            modelPath: runtime.canonicalModelPath,
            contextSize: runtime.directContextSize,
            gpuLayers: runtime.directGPULayers,
            threads: runtime.directThreads,
            maxTokens: max(8, maxLength.rawValue * 8)
        )
        let normalized = InlineCompletionText.normalize(raw)
        guard InlineCompletionText.isUsableCompletion(
            normalized,
            prefix: snapshot.beforeCursor,
            suffix: snapshot.afterCursor
        ) else {
            return nil
        }

        let candidate = CompletionCandidate(
            displayText: normalized,
            fullInsertText: normalized,
            nextWordInsertText: normalized,
            kind: .completion,
            contextPrefix: snapshot.beforeCursor
        )
        let option = GeneratedCompletionOption(index: -2, rawText: normalized)
        let ranked = RankedCompletionCandidate(
            option: option,
            candidate: candidate,
            score: 40,
            reasons: ["legacy fallback"]
        )
        return ModelSuggestionGenerationResult(
            promptLength: 0,
            rawText: raw,
            rawOptionCount: 1,
            processableOptionCount: 1,
            rejectedReasons: ["contextual fallback used"],
            rankedCandidate: ranked
        )
    }

    private func accept(candidate: CompletionCandidate, text: String, acceptanceKind: CompletionAcceptanceKind) {
        switch candidate.kind {
        case .completion:
            injector.insert(
                text,
                into: focusedElement,
                snapshot: focusedSnapshot,
                strategy: activeRule?.insertionStrategy ?? .automatic
            )
            appendAcceptedTextToKeyboardBuffer(text)
            statsStore?.recordAccepted(text, kind: acceptanceKind)
        case .spellingFix, .emoji:
            injector.replaceTrailingText(
                matching: candidate.sourceText,
                with: candidate.fullInsertText,
                into: focusedElement,
                snapshot: focusedSnapshot,
                strategy: activeRule?.insertionStrategy ?? .automatic
            )
            replaceAcceptedSourceInKeyboardBuffer(sourceText: candidate.sourceText, replacement: candidate.fullInsertText)
            statsStore?.recordAccepted(candidate.fullInsertText, kind: .full)
        }
        hideSuggestion()
    }

    private func acceptancePrefix(for candidate: CompletionCandidate) -> String {
        if let contextPrefix = candidate.contextPrefix {
            return contextPrefix
        }
        return focusedSnapshot?.beforeCursor ?? keyboardTextBuffer
    }

    private func appendAcceptedTextToKeyboardBuffer(_ text: String) {
        guard !text.isEmpty else { return }
        keyboardTextBuffer.append(text)
        if keyboardTextBuffer.count > maxKeyboardTextBufferSize {
            keyboardTextBuffer = String(keyboardTextBuffer.suffix(maxKeyboardTextBufferSize))
        }
    }

    private func replaceAcceptedSourceInKeyboardBuffer(sourceText: String?, replacement: String) {
        guard let sourceText, !sourceText.isEmpty, keyboardTextBuffer.hasSuffix(sourceText) else {
            appendAcceptedTextToKeyboardBuffer(replacement)
            return
        }

        keyboardTextBuffer = String(keyboardTextBuffer.dropLast(sourceText.count)) + replacement
        if keyboardTextBuffer.count > maxKeyboardTextBufferSize {
            keyboardTextBuffer = String(keyboardTextBuffer.suffix(maxKeyboardTextBufferSize))
        }
    }

    private func shortcutHints(from preferences: Preferences) -> SuggestionShortcutHints {
        SuggestionShortcutHints(
            nextWord: ShortcutFormatter.string(from: preferences.shortcutSet.acceptNextWord),
            fullCompletion: ShortcutFormatter.string(from: preferences.shortcutSet.acceptFullCompletion)
        )
    }

    private func updateAccessoryButton(snapshot: TextSnapshot, preferences: Preferences, force: Bool) {
        accessory.hide()
    }

    private func updateCurrentAppRule(_ update: (inout AppRule) -> Void) {
        guard let preferences,
              var rule = currentAppRule else { return }
        update(&rule)
        preferences.upsertRule(rule)
        currentAppRule = rule
        activeRule = rule
        if rule.enabled == false {
            hideSuggestion()
            accessory.hide()
        }
    }

    private func hideSuggestion() {
        overlay.hide()
        keyboardTap.setSuggestionVisible(false)
    }

    private func showSuggestionControls() {
        keyboardTap.setSuggestionVisible(true)
        ensureKeyboardTapRunning()
    }

    private func ensureKeyboardTapRunning() {
        guard !keyboardTap.isStarted else { return }
        let keyboardTapStarted = keyboardTap.start()
        inputMonitoringTapStarted = keyboardTapStarted
        if !keyboardTapStarted {
            inputMonitoringVerified = false
        }
        if keyboardTapStarted {
            logger.info("Keyboard event tap started")
            DebugLog.append("keyboard tap started")
        } else {
            statusMessage = "Input Monitoring permission required for Tab"
            DebugLog.append("keyboard tap failed: input monitoring missing")
            logger.error("Keyboard event tap failed to start")
        }
    }

    private func cancelPendingGeneration(reason: String) {
        guard generationTask != nil else { return }
        generationTask?.cancel()
        generationTask = nil
        generationID += 1
        lastCompletionKey = ""
        DebugLog.append("generation canceled reason=\(reason) current=\(generationID)")
    }

}
