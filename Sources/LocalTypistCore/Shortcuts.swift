import Foundation

public struct KeyShortcut: Codable, Equatable, Sendable {
    public var keyCode: Int64
    public var modifiers: UInt64

    public init(keyCode: Int64, modifiers: UInt64 = 0) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var isEnabled: Bool {
        keyCode >= 0
    }

    public func matches(keyCode: Int64, modifiers: UInt64) -> Bool {
        isEnabled && self.keyCode == keyCode && self.modifiers == modifiers
    }
}

public struct ShortcutSet: Codable, Equatable, Sendable {
    public var acceptNextWord: KeyShortcut
    public var acceptFullCompletion: KeyShortcut
    public var dismissSuggestion: KeyShortcut
    public var forceCompletion: KeyShortcut
    public var pauseCurrentApp: KeyShortcut
    public var toggleCompletions: KeyShortcut

    public init(
        acceptNextWord: KeyShortcut,
        acceptFullCompletion: KeyShortcut,
        dismissSuggestion: KeyShortcut,
        forceCompletion: KeyShortcut,
        pauseCurrentApp: KeyShortcut,
        toggleCompletions: KeyShortcut
    ) {
        self.acceptNextWord = acceptNextWord
        self.acceptFullCompletion = acceptFullCompletion
        self.dismissSuggestion = dismissSuggestion
        self.forceCompletion = forceCompletion
        self.pauseCurrentApp = pauseCurrentApp
        self.toggleCompletions = toggleCompletions
    }
}
