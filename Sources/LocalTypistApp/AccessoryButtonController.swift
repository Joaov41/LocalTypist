import AppKit
import SwiftUI

@MainActor
final class AccessoryButtonController {
    private var panel: NSPanel?

    func show(near frame: CGRect?, action: @escaping () -> Void) {
        guard let frame else {
            hide()
            return
        }

        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: AccessoryButton(action: action))

        let size = CGSize(width: 30, height: 30)
        let screenFrame = screenFrame(containing: frame)
        let origin = origin(anchor: frame, contentSize: size, screenFrame: screenFrame)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 30, height: 30),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    private func origin(anchor: CGRect, contentSize: CGSize, screenFrame: CGRect) -> CGPoint {
        let margin: CGFloat = 8
        var x = anchor.maxX + 8
        let maxX = screenFrame.maxX - contentSize.width - margin
        if x > maxX {
            x = anchor.minX - contentSize.width - 8
        }
        x = min(max(x, screenFrame.minX + margin), maxX)

        let minY = screenFrame.minY + margin
        let maxY = screenFrame.maxY - contentSize.height - margin
        let y = min(max(anchor.midY - contentSize.height / 2, minY), maxY)
        return CGPoint(x: x, y: y)
    }

    private func screenFrame(containing frame: CGRect) -> CGRect {
        let point = CGPoint(x: frame.midX, y: frame.midY)
        if let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(point) || $0.frame.contains(point) }) {
            return screen.visibleFrame
        }
        return NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1_024, height: 768)
    }
}

private struct AccessoryButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.accentColor, in: Circle())
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .help("Force LocalTypist completion")
    }
}
