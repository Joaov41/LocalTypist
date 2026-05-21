import Carbon.HIToolbox
import CoreGraphics
import Foundation
import LocalTypistCore

enum KeyboardInputEvent {
    case text(String)
    case deleteBackward
    case newline
    case dismissingKey
}

final class KeyboardEventTap: @unchecked Sendable {
    var acceptNextWord: (@MainActor @Sendable () -> Void)?
    var acceptFullCompletion: (@MainActor @Sendable () -> Void)?
    var dismiss: (@MainActor @Sendable () -> Void)?
    var forceCompletion: (@MainActor @Sendable () -> Void)?
    var pauseCurrentApp: (@MainActor @Sendable () -> Void)?
    var toggleCompletions: (@MainActor @Sendable () -> Void)?
    var inputEvent: (@MainActor @Sendable (KeyboardInputEvent) -> Void)?
    var observedEvent: (@MainActor @Sendable () -> Void)?

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let stateLock = NSLock()
    private var shortcutSet: ShortcutSet?
    private var suggestionVisible = false

    var isStarted: Bool {
        tap != nil
    }

    func update(shortcuts: ShortcutSet) {
        stateLock.lock()
        shortcutSet = shortcuts
        stateLock.unlock()
    }

    func setSuggestionVisible(_ visible: Bool) {
        stateLock.lock()
        suggestionVisible = visible
        stateLock.unlock()
    }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }

        if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let unmanagedSelf = Unmanaged.passUnretained(self).toOpaque()

        guard let eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }

                let owner = Unmanaged<KeyboardEventTap>.fromOpaque(refcon).takeUnretainedValue()

                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = owner.tap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }

                guard type == .keyDown else {
                    return Unmanaged.passUnretained(event)
                }

                Task { @MainActor in owner.observedEvent?() }

                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let modifiers = ShortcutModifierNormalizer.normalized(event.flags)

                guard let action = owner.action(for: keyCode, modifiers: modifiers) else {
                    if let inputEvent = owner.classifyInputEvent(for: keyCode, flags: event.flags, event: event) {
                        Task { @MainActor in owner.inputEvent?(inputEvent) }
                    }
                    return Unmanaged.passUnretained(event)
                }

                DebugLog.append("shortcut action=\(action.debugName) keyCode=\(keyCode) modifiers=\(modifiers)")
                switch action {
                case .acceptNextWord:
                    Task { @MainActor in owner.acceptNextWord?() }
                case .acceptFullCompletion:
                    Task { @MainActor in owner.acceptFullCompletion?() }
                case .dismiss:
                    Task { @MainActor in owner.dismiss?() }
                case .forceCompletion:
                    Task { @MainActor in owner.forceCompletion?() }
                case .pauseCurrentApp:
                    Task { @MainActor in owner.pauseCurrentApp?() }
                case .toggleCompletions:
                    Task { @MainActor in owner.toggleCompletions?() }
                }
                return nil
            },
            userInfo: unmanagedSelf
        ) else {
            return false
        }

        tap = eventTap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: eventTap, enable: true)
        return true
    }

    func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        runLoopSource = nil
        tap = nil
    }

    private func action(for keyCode: Int64, modifiers: UInt64) -> ShortcutAction? {
        stateLock.lock()
        let shortcuts = shortcutSet
        let isSuggestionVisible = suggestionVisible
        stateLock.unlock()

        guard let shortcuts else { return nil }

        if isSuggestionVisible {
            if shortcuts.acceptNextWord.matches(keyCode: keyCode, modifiers: modifiers) {
                return .acceptNextWord
            }
            if shortcuts.acceptFullCompletion.matches(keyCode: keyCode, modifiers: modifiers) {
                return .acceptFullCompletion
            }
            if shortcuts.dismissSuggestion.matches(keyCode: keyCode, modifiers: modifiers) {
                return .dismiss
            }
        }

        if shortcuts.forceCompletion.matches(keyCode: keyCode, modifiers: modifiers) {
            return .forceCompletion
        }
        if shortcuts.pauseCurrentApp.matches(keyCode: keyCode, modifiers: modifiers) {
            return .pauseCurrentApp
        }
        if shortcuts.toggleCompletions.matches(keyCode: keyCode, modifiers: modifiers) {
            return .toggleCompletions
        }

        return nil
    }

    private func classifyInputEvent(for keyCode: Int64, flags: CGEventFlags, event: CGEvent) -> KeyboardInputEvent? {
        let blockingModifiers: CGEventFlags = [.maskCommand, .maskControl]
        if !flags.intersection(blockingModifiers).isEmpty {
            return .dismissingKey
        }

        switch Int(keyCode) {
        case kVK_Delete, kVK_ForwardDelete:
            return .deleteBackward
        case kVK_Return, kVK_ANSI_KeypadEnter:
            return .newline
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
             kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown,
             kVK_Escape, kVK_Tab:
            return .dismissingKey
        default:
            break
        }

        var length = 0
        var buffer = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: buffer.count, actualStringLength: &length, unicodeString: &buffer)
        guard length > 0 else { return nil }

        let text = String(utf16CodeUnits: buffer, count: length)
        guard !text.isEmpty else { return nil }
        if let scalar = text.unicodeScalars.first, scalar.value < 0x20 {
            return nil
        }

        return .text(text)
    }
}

private enum ShortcutAction {
    case acceptNextWord
    case acceptFullCompletion
    case dismiss
    case forceCompletion
    case pauseCurrentApp
    case toggleCompletions

    var debugName: String {
        switch self {
        case .acceptNextWord: "acceptNextWord"
        case .acceptFullCompletion: "acceptFullCompletion"
        case .dismiss: "dismiss"
        case .forceCompletion: "forceCompletion"
        case .pauseCurrentApp: "pauseCurrentApp"
        case .toggleCompletions: "toggleCompletions"
        }
    }
}

enum ShortcutModifierNormalizer {
    static func normalized(_ flags: CGEventFlags) -> UInt64 {
        let relevant: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        return UInt64(flags.intersection(relevant).rawValue)
    }
}
