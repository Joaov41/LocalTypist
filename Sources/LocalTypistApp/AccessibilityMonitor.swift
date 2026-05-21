import ApplicationServices
import AppKit
import CoreGraphics
import Foundation
import LocalTypistCore

@MainActor
final class AccessibilityMonitor: @unchecked Sendable {
    private(set) var focusedElement: AXUIElement?
    private var observer: AXObserver?
    private var observedAppElement: AXUIElement?
    private var observedPID: pid_t?
    private var workspaceToken: NSObjectProtocol?
    private var onChange: (() -> Void)?
    private let rangeContextLimit = 4_000

    static func hasPermission(prompt: Bool) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func start(onChange: @escaping () -> Void) {
        self.onChange = onChange
        attachToFrontmostApplication()

        workspaceToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.attachToFrontmostApplication()
                self?.onChange?()
            }
        }
    }

    func stop() {
        if let workspaceToken {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceToken)
        }
        workspaceToken = nil

        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }

        observer = nil
        observedAppElement = nil
        observedPID = nil
        focusedElement = nil
        onChange = nil
    }

    func snapshot() -> TextSnapshot? {
        guard Self.hasPermission(prompt: false) else { return nil }
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let bundleID = app.bundleIdentifier ?? "unknown"
        let appName = app.localizedName ?? bundleID

        guard let axElement = bestFocusedTextElement() else { return nil }
        focusedElement = axElement
        observeFocusedElement(axElement)

        let role = stringAttribute(axElement, kAXRoleAttribute as String) ?? ""
        let subrole = stringAttribute(axElement, kAXSubroleAttribute as String) ?? ""
        let isSecure = subrole == "AXSecureTextField" || role == "AXSecureTextField"
        guard !isSecure else {
            return TextSnapshot(
                bundleID: bundleID,
                appName: appName,
                beforeCursor: "",
                afterCursor: "",
                selectedRange: NSRange(location: 0, length: 0),
                caretFrame: nil,
                isSecureField: true
            )
        }

        if let snapshot = valueSnapshot(
            element: axElement,
            bundleID: bundleID,
            appName: appName
        ) {
            return snapshot
        }

        if let snapshot = rangeSnapshot(
            element: axElement,
            bundleID: bundleID,
            appName: appName
        ) {
            return snapshot
        }

        DebugLog.append("accessibility snapshot unavailable role=\(role) subrole=\(subrole)")
        return nil
    }

    func hasFocusedTextInputCandidate() -> Bool {
        guard Self.hasPermission(prompt: false) else { return false }
        return bestFocusedTextElement() != nil
    }

    private func valueSnapshot(element: AXUIElement, bundleID: String, appName: String) -> TextSnapshot? {
        guard let fullText = stringAttribute(element, kAXValueAttribute as String), !fullText.isEmpty else {
            return nil
        }

        let selectedRange = correctedSelectedRange(
            selectedTextRange(element) ?? NSRange(location: fullText.utf16.count, length: 0),
            fullText: fullText
        )
        let clampedLocation = min(max(selectedRange.location, 0), fullText.utf16.count)

        let before = substring(fullText, utf16Range: NSRange(location: 0, length: clampedLocation))
        let afterStart = min(clampedLocation + selectedRange.length, fullText.utf16.count)
        let after = substring(fullText, utf16Range: NSRange(location: afterStart, length: fullText.utf16.count - afterStart))

        return TextSnapshot(
            bundleID: bundleID,
            appName: appName,
            beforeCursor: before,
            afterCursor: after,
            selectedRange: selectedRange,
            caretFrame: caretFrame(for: element, selectedRange: selectedRange),
            isSecureField: false
        )
    }

    private func rangeSnapshot(element: AXUIElement, bundleID: String, appName: String) -> TextSnapshot? {
        guard let selectedRange = selectedTextRange(element) else { return nil }

        let cursorLocation = max(selectedRange.location, 0)
        let beforeStart = max(0, cursorLocation - rangeContextLimit)
        let beforeLength = cursorLocation - beforeStart
        let before = stringForRange(
            element,
            range: NSRange(location: beforeStart, length: beforeLength)
        ) ?? ""

        let afterStart = max(cursorLocation + selectedRange.length, 0)
        let after = stringForRange(
            element,
            range: NSRange(location: afterStart, length: rangeContextLimit)
        ) ?? ""

        guard !before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        return TextSnapshot(
            bundleID: bundleID,
            appName: appName,
            beforeCursor: before,
            afterCursor: after,
            selectedRange: selectedRange,
            caretFrame: caretFrame(for: element, selectedRange: selectedRange),
            isSecureField: false
        )
    }

    func focusedWindowContext(maxCharacters: Int) -> String? {
        guard Self.hasPermission(prompt: false),
              let app = NSWorkspace.shared.frontmostApplication else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var focusedWindow: CFTypeRef?
        let windowResult = AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedWindowAttribute as CFString,
            &focusedWindow
        )
        let rootElement: AXUIElement
        if windowResult == .success, let focusedWindow {
            rootElement = focusedWindow as! AXUIElement
        } else {
            rootElement = appElement
        }

        var lines: [String] = []
        var visitedCount = 0
        collectContextText(from: rootElement, depth: 0, visitedCount: &visitedCount, lines: &lines)

        var seen: Set<String> = []
        let joined = lines
            .map(sanitizedContextLine)
            .filter { !$0.isEmpty }
            .filter { line in
                let key = line.lowercased()
                guard !seen.contains(key) else { return false }
                seen.insert(key)
                return true
            }
            .joined(separator: "\n")

        guard !joined.isEmpty else { return nil }
        return String(joined.prefix(maxCharacters))
    }

    private func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private func collectContextText(
        from element: AXUIElement,
        depth: Int,
        visitedCount: inout Int,
        lines: inout [String]
    ) {
        guard depth <= 5, visitedCount < 180, lines.joined().count < 4_000 else { return }
        visitedCount += 1

        let role = stringAttribute(element, kAXRoleAttribute as String) ?? ""
        let subrole = stringAttribute(element, kAXSubroleAttribute as String) ?? ""
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" {
            return
        }

        for attribute in [
            kAXTitleAttribute as String,
            kAXDescriptionAttribute as String,
            kAXValueAttribute as String,
            kAXSelectedTextAttribute as String
        ] {
            if let value = stringAttribute(element, attribute) {
                lines.append(value)
            }
        }

        for child in children(of: element) {
            collectContextText(from: child, depth: depth + 1, visitedCount: &visitedCount, lines: &lines)
        }
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else {
            return []
        }
        return children
    }

    private func sanitizedContextLine(_ line: String) -> String {
        let trimmed = line
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard trimmed.count >= 2 else { return "" }

        let lower = trimmed.lowercased()
        let blockedExact: Set<String> = [
            "b", "i", "u", "s",
            "bold", "italic", "underline",
            "regular", "helvetica", "untitled", "edited",
            "word", "full"
        ]
        if blockedExact.contains(lower) { return "" }
        if trimmed.range(of: #"^[\d\s.,:;|/\\\-–—_]+$"#, options: .regularExpression) != nil {
            return ""
        }

        return trimmed
    }

    private func selectedTextRange(_ element: AXUIElement) -> NSRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let axValue = value else {
            return nil
        }

        var range = CFRange()
        guard AXValueGetValue(axValue as! AXValue, .cfRange, &range) else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    private func stringForRange(_ element: AXUIElement, range: NSRange) -> String? {
        var mutableRange = CFRange(location: range.location, length: range.length)
        guard let rangeValue = AXValueCreate(.cfRange, &mutableRange) else { return nil }

        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXStringForRangeParameterizedAttribute as CFString,
            rangeValue,
            &value
        ) == .success else {
            return nil
        }

        return value as? String
    }

    private func correctedSelectedRange(_ range: NSRange, fullText: String) -> NSRange {
        let textLength = fullText.utf16.count
        guard textLength > 0 else { return range }

        let clampedLocation = min(max(range.location, 0), textLength)
        let clampedLength = min(max(range.length, 0), textLength - clampedLocation)
        let clamped = NSRange(location: clampedLocation, length: clampedLength)

        if clamped.location == 0, clamped.length == 0, fullText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 {
            DebugLog.append("accessibility corrected zero cursor range to end textLen=\(textLength)")
            return NSRange(location: textLength, length: 0)
        }

        return clamped
    }

    private func caretFrame(for element: AXUIElement, selectedRange: NSRange) -> CGRect? {
        let location = max(0, selectedRange.location)

        if selectedRange.length > 0,
           let selectedBounds = bounds(for: element, range: CFRange(location: location, length: selectedRange.length)) {
            return appKitFrame(fromAccessibilityFrame: selectedBounds)
        }

        if let insertionBounds = bounds(for: element, range: CFRange(location: location, length: 0)) {
            return appKitFrame(fromAccessibilityFrame: insertionBounds)
        }

        if location > 0,
           let previousCharacterBounds = bounds(for: element, range: CFRange(location: location - 1, length: 1)) {
            var caret = previousCharacterBounds
            caret.origin.x = previousCharacterBounds.maxX
            caret.size.width = 1
            return appKitFrame(fromAccessibilityFrame: caret)
        }

        return elementFrame(element)
    }

    private func bounds(for element: AXUIElement, range: CFRange) -> CGRect? {
        var mutableRange = range
        guard let rangeValue = AXValueCreate(.cfRange, &mutableRange) else { return nil }

        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &value
        ) == .success, let axValue = value else {
            return nil
        }

        var rect = CGRect.zero
        guard AXValueGetValue(axValue as! AXValue, .cgRect, &rect),
              !rect.isNull,
              !rect.isEmpty else {
            return nil
        }
        return rect
    }

    private func elementFrame(_ element: AXUIElement) -> CGRect? {
        guard let position = axPoint(element, kAXPositionAttribute as String),
              let size = axSize(element, kAXSizeAttribute as String) else {
            return nil
        }
        return appKitFrame(fromAccessibilityFrame: CGRect(origin: position, size: size))
    }

    private func appKitFrame(fromAccessibilityFrame rect: CGRect) -> CGRect {
        let displayHeight = NSScreen.screens.map(\.frame.maxY).max()
            ?? NSScreen.main?.frame.height
            ?? rect.maxY
        return CGRect(
            x: rect.origin.x,
            y: displayHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }

    private func axPoint(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let axValue = value else {
            return nil
        }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue as! AXValue, .cgPoint, &point) else { return nil }
        return point
    }

    private func axSize(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let axValue = value else {
            return nil
        }
        var size = CGSize.zero
        guard AXValueGetValue(axValue as! AXValue, .cgSize, &size) else { return nil }
        return size
    }

    private func substring(_ text: String, utf16Range: NSRange) -> String {
        let lower = String.Index(utf16Offset: utf16Range.location, in: text)
        let upper = String.Index(utf16Offset: utf16Range.location + utf16Range.length, in: text)
        return String(text[lower..<upper])
    }

    private func bestFocusedTextElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        let focusedElement = focusedElement(from: system)

        guard let focusedElement else { return nil }

        if isTextInputRole(focusedElement) {
            return focusedElement
        }

        if let textChild = findTextElement(in: focusedElement, depth: 0, maxDepth: 6) {
            return textChild
        }

        if let parent = parent(of: focusedElement), isTextInputRole(parent) {
            return parent
        }

        return nil
    }

    private func focusedElement(from system: AXUIElement) -> AXUIElement? {
        var focusedApp: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            system,
            kAXFocusedApplicationAttribute as CFString,
            &focusedApp
        ) == .success,
           let appElement = focusedApp {
            var focused: CFTypeRef?
            if AXUIElementCopyAttributeValue(
                appElement as! AXUIElement,
                kAXFocusedUIElementAttribute as CFString,
                &focused
            ) == .success,
               let element = focused {
                return (element as! AXUIElement)
            }
        }

        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            system,
            kAXFocusedUIElementAttribute as CFString,
            &focused
        ) == .success,
              let element = focused else {
            return nil
        }

        return (element as! AXUIElement)
    }

    private func findTextElement(in element: AXUIElement, depth: Int, maxDepth: Int) -> AXUIElement? {
        guard depth < maxDepth else { return nil }

        if let focusedChild = focusedChild(of: element) {
            if isTextInputRole(focusedChild) {
                return focusedChild
            }
            if let deeper = findTextElement(in: focusedChild, depth: depth + 1, maxDepth: maxDepth) {
                return deeper
            }
        }

        for child in children(of: element).prefix(40) {
            if isTextInputRole(child) {
                return child
            }

            if isContainerRole(child),
               let found = findTextElement(in: child, depth: depth + 1, maxDepth: maxDepth) {
                return found
            }
        }

        return nil
    }

    private func focusedChild(of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value else {
            return nil
        }

        return (value as! AXUIElement)
    }

    private func parent(of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value) == .success,
              let value else {
            return nil
        }

        return (value as! AXUIElement)
    }

    private func hasTextContent(_ element: AXUIElement) -> Bool {
        if let value = stringAttribute(element, kAXValueAttribute as String), !value.isEmpty {
            return true
        }

        return selectedTextRange(element) != nil
    }

    private func isTextInputRole(_ element: AXUIElement) -> Bool {
        let role = stringAttribute(element, kAXRoleAttribute as String) ?? ""
        return role == kAXTextFieldRole as String ||
            role == kAXTextAreaRole as String ||
            role == kAXComboBoxRole as String ||
            role == "AXSecureTextField"
    }

    private func isContainerRole(_ element: AXUIElement) -> Bool {
        let role = stringAttribute(element, kAXRoleAttribute as String) ?? ""
        return role == "AXWebArea" ||
            role == kAXGroupRole as String ||
            role == kAXScrollAreaRole as String ||
            role == "AXGenericElement"
    }

    private func attachToFrontmostApplication() {
        guard Self.hasPermission(prompt: false),
              let app = NSWorkspace.shared.frontmostApplication else {
            return
        }

        let pid = app.processIdentifier
        guard observedPID != pid else { return }

        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }

        observedPID = pid
        let appElement = AXUIElementCreateApplication(pid)
        observedAppElement = appElement

        var newObserver: AXObserver?
        let createResult = AXObserverCreate(pid, accessibilityObserverCallback, &newObserver)
        guard createResult == .success, let newObserver else {
            observer = nil
            return
        }

        observer = newObserver
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(newObserver), .commonModes)

        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        addNotification(kAXFocusedUIElementChangedNotification, to: appElement, context: context)
        addNotification(kAXFocusedWindowChangedNotification, to: appElement, context: context)

        _ = snapshot()
    }

    private func observeFocusedElement(_ element: AXUIElement) {
        guard let observer else { return }
        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        _ = AXObserverAddNotification(observer, element, kAXValueChangedNotification as CFString, context)
        _ = AXObserverAddNotification(observer, element, kAXSelectedTextChangedNotification as CFString, context)
    }

    private func addNotification(_ name: String, to element: AXUIElement, context: UnsafeMutableRawPointer) {
        guard let observer else { return }
        _ = AXObserverAddNotification(observer, element, name as CFString, context)
    }

    fileprivate func handleAccessibilityChange() {
        _ = snapshot()
        onChange?()
    }
}

private let accessibilityObserverCallback: AXObserverCallback = { _, _, _, refcon in
    guard let refcon else { return }
    let monitor = Unmanaged<AccessibilityMonitor>.fromOpaque(refcon).takeUnretainedValue()
    DispatchQueue.main.async {
        Task { @MainActor in
            monitor.handleAccessibilityChange()
        }
    }
}
