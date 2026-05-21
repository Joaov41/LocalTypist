import ApplicationServices
import AppKit
import Foundation
import LocalTypistCore

@MainActor
final class TextInjector {
    func insert(_ text: String, into element: AXUIElement?, snapshot: TextSnapshot?, strategy: InsertionStrategy) {
        guard !text.isEmpty else { return }

        switch strategy {
        case .automatic:
            if replaceSelectedText(text, into: element) { return }
            paste(text)
        case .valueReplacement:
            if replaceValue(text, into: element, snapshot: snapshot) { return }
            if replaceSelectedText(text, into: element) { return }
            paste(text)
        case .pasteboard:
            paste(text)
        }
    }

    func replaceCurrentWord(with text: String, into element: AXUIElement?, snapshot: TextSnapshot?, strategy: InsertionStrategy) {
        guard !text.isEmpty else { return }
        replaceTrailingText(matching: nil, with: text, into: element, snapshot: snapshot, strategy: strategy)
    }

    func replaceTrailingText(
        matching sourceText: String?,
        with replacement: String,
        into element: AXUIElement?,
        snapshot: TextSnapshot?,
        strategy: InsertionStrategy
    ) {
        guard !replacement.isEmpty else { return }

        switch strategy {
        case .automatic:
            if replaceTrailingTextByValue(matching: sourceText, with: replacement, into: element, snapshot: snapshot) { return }
            replacePreviousTextViaKeyboard(sourceText: sourceText, replacement: replacement)
        case .valueReplacement:
            if replaceTrailingTextByValue(matching: sourceText, with: replacement, into: element, snapshot: snapshot) { return }
            replacePreviousTextViaKeyboard(sourceText: sourceText, replacement: replacement)
        case .pasteboard:
            replacePreviousTextViaKeyboard(sourceText: sourceText, replacement: replacement)
        }
    }

    private func replaceSelectedText(_ text: String, into element: AXUIElement?) -> Bool {
        guard let element else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFTypeRef) == .success
    }

    private func replaceValue(_ text: String, into element: AXUIElement?, snapshot: TextSnapshot?) -> Bool {
        guard let element,
              let snapshot else {
            return false
        }

        let newValue = snapshot.beforeCursor + text + snapshot.afterCursor
        guard AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, newValue as CFTypeRef) == .success else {
            return false
        }

        var range = CFRange(location: snapshot.beforeCursor.utf16.count + text.utf16.count, length: 0)
        if let rangeValue = AXValueCreate(.cfRange, &range) {
            _ = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, rangeValue)
        }
        return true
    }

    private func replaceTrailingTextByValue(
        matching sourceText: String?,
        with replacement: String,
        into element: AXUIElement?,
        snapshot: TextSnapshot?
    ) -> Bool {
        guard let element,
              let snapshot else {
            return false
        }

        let prefix: String
        if let sourceText, !sourceText.isEmpty, snapshot.beforeCursor.hasSuffix(sourceText) {
            prefix = String(snapshot.beforeCursor.dropLast(sourceText.count))
        } else if let cursorWord = TypoHeuristic().currentWord(in: snapshot.beforeCursor) {
            prefix = cursorWord.prefixBeforeWord
        } else {
            return false
        }

        let newBeforeCursor = prefix + replacement
        let newValue = newBeforeCursor + snapshot.afterCursor
        guard AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, newValue as CFTypeRef) == .success else {
            return false
        }

        var range = CFRange(location: newBeforeCursor.utf16.count, length: 0)
        if let rangeValue = AXValueCreate(.cfRange, &range) {
            _ = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, rangeValue)
        }
        return true
    }

    private func replacePreviousTextViaKeyboard(sourceText: String?, replacement: String) {
        guard let sourceText, !sourceText.isEmpty else {
            selectPreviousWordAndPaste(replacement)
            return
        }

        let source = CGEventSource(stateID: .hidSystemState)
        for _ in 0..<sourceText.count {
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: true)
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: false)
            keyDown?.post(tap: .cghidEventTap)
            keyUp?.post(tap: .cghidEventTap)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            self.paste(replacement)
        }
    }

    private func selectPreviousWordAndPaste(_ replacement: String) {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 123, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 123, keyDown: false)
        keyDown?.flags = [.maskAlternate, .maskShift]
        keyUp?.flags = [.maskAlternate, .maskShift]
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            self.paste(replacement)
        }
    }

    private func paste(_ text: String) {
        let pasteboard = NSPasteboard.general
        let previous = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            pasteboard.clearContents()
            if let previous {
                pasteboard.setString(previous, forType: .string)
            }
        }
    }
}
