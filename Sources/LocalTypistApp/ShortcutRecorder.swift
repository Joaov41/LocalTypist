import AppKit
import LocalTypistCore
import SwiftUI

struct ShortcutRecorderButton: View {
    @Binding var shortcut: KeyShortcut
    @State private var isRecording = false

    var body: some View {
        Button(isRecording ? "Press Shortcut" : ShortcutFormatter.string(from: shortcut)) {
            isRecording = true
        }
        .buttonStyle(.bordered)
        .background {
            ShortcutCaptureView(isRecording: $isRecording) { event in
                shortcut = KeyShortcut(
                    keyCode: Int64(event.keyCode),
                    modifiers: ShortcutModifierNormalizer.normalized(CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)))
                )
                isRecording = false
            }
        }
    }
}

enum ShortcutFormatter {
    static func string(from shortcut: KeyShortcut) -> String {
        guard shortcut.isEnabled else { return "Disabled" }

        var parts: [String] = []
        let flags = NSEvent.ModifierFlags(rawValue: UInt(shortcut.modifiers))
        if flags.contains(.control) { parts.append("^") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }
        parts.append(keyName(for: shortcut.keyCode))
        return parts.joined()
    }

    private static func keyName(for keyCode: Int64) -> String {
        switch keyCode {
        case 0: "A"
        case 1: "S"
        case 2: "D"
        case 3: "F"
        case 4: "H"
        case 5: "G"
        case 6: "Z"
        case 7: "X"
        case 8: "C"
        case 9: "V"
        case 11: "B"
        case 12: "Q"
        case 13: "W"
        case 14: "E"
        case 15: "R"
        case 16: "Y"
        case 17: "T"
        case 18: "1"
        case 19: "2"
        case 20: "3"
        case 21: "4"
        case 22: "6"
        case 23: "5"
        case 24: "="
        case 25: "9"
        case 26: "7"
        case 27: "-"
        case 28: "8"
        case 29: "0"
        case 30: "]"
        case 31: "O"
        case 32: "U"
        case 33: "["
        case 34: "I"
        case 35: "P"
        case 36: "↩"
        case 37: "L"
        case 38: "J"
        case 39: "'"
        case 40: "K"
        case 41: ";"
        case 42: "\\"
        case 43: ","
        case 44: "/"
        case 45: "N"
        case 46: "M"
        case 47: "."
        case 48: "⇥"
        case 49: "Space"
        case 50: "`"
        case 51: "⌫"
        case 53: "Esc"
        case 123: "←"
        case 124: "→"
        case 125: "↓"
        case 126: "↑"
        default: "Key \(keyCode)"
        }
    }
}

private struct ShortcutCaptureView: NSViewRepresentable {
    @Binding var isRecording: Bool
    var onCapture: (NSEvent) -> Void

    func makeNSView(context: Context) -> RecorderView {
        let view = RecorderView()
        view.onCapture = onCapture
        return view
    }

    func updateNSView(_ nsView: RecorderView, context: Context) {
        nsView.onCapture = onCapture
        nsView.isRecording = isRecording

        if isRecording {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }

    final class RecorderView: NSView {
        var isRecording = false
        var onCapture: ((NSEvent) -> Void)?

        override var acceptsFirstResponder: Bool { true }

        override func keyDown(with event: NSEvent) {
            guard isRecording else {
                super.keyDown(with: event)
                return
            }
            onCapture?(event)
        }
    }
}
