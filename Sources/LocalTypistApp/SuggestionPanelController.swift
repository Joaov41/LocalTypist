import AppKit
import LocalTypistCore
import SwiftUI

@MainActor
final class SuggestionPanelController: ObservableObject {
    @Published private(set) var candidate: CompletionCandidate?

    private var panel: NSPanel?

    var isVisible: Bool {
        candidate != nil && panel?.isVisible == true
    }

    func show(
        candidate: CompletionCandidate,
        near frame: CGRect?,
        mirrorMode: Bool,
        shortcutHints: SuggestionShortcutHints
    ) {
        self.candidate = candidate
        let mode: SuggestionOverlayMode = mirrorMode ? .mirror : .inline

        let panel = panel ?? makePanel()
        self.panel = panel

        let size: CGSize
        if candidate.kind == .completion, mode == .inline {
            panel.contentView = NSHostingView(rootView: GhostCompletionOverlay(text: candidate.displayText))
            size = ghostSize(for: candidate)
        } else {
            panel.contentView = NSHostingView(
                rootView: SuggestionBubble(
                    candidate: candidate,
                    mode: mode,
                    shortcutHints: shortcutHints
                )
            )
            size = bestSize(for: candidate, mode: mode, shortcutHints: shortcutHints)
        }

        let screenFrame = screenFrame(containing: frame)
        let origin = SuggestionLayout().origin(anchor: frame, contentSize: size, screenFrame: screenFrame, mode: mode)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
        DebugLog.append("panel show visible=\(panel.isVisible) mode=\(mode) origin=\(Int(origin.x)),\(Int(origin.y)) size=\(Int(size.width))x\(Int(size.height)) hasCaretFrame=\(frame != nil)")
    }

    func hide() {
        candidate = nil
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 38),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    private func bestSize(
        for candidate: CompletionCandidate,
        mode: SuggestionOverlayMode,
        shortcutHints: SuggestionShortcutHints
    ) -> CGSize {
        let font = NSFont.systemFont(ofSize: 14, weight: mode == .mirror ? .semibold : .medium)
        let hintFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let displayText = switch candidate.kind {
        case .completion:
            candidate.displayText
        case .spellingFix, .emoji:
            "\(candidate.sourceText ?? "") \(candidate.displayText)"
        }
        let measured = ceil((displayText as NSString).size(withAttributes: [.font: font]).width)
        let hintText = mode == .mirror
            ? "\(shortcutHints.nextWord) word \(shortcutHints.fullCompletion) full"
            : "\(shortcutHints.nextWord) word"
        let measuredHint = ceil((hintText as NSString).size(withAttributes: [.font: hintFont]).width)
        let hintChromeWidth: CGFloat = mode == .mirror ? 58 : 22
        let chromeWidth: CGFloat = (mode == .mirror ? 112 : 56) + measuredHint + hintChromeWidth
        let minimumWidth: CGFloat = mode == .mirror ? 360 : 136
        let maximumWidth: CGFloat = mode == .mirror ? 560 : 430
        let width = min(max(measured + chromeWidth, minimumWidth), maximumWidth)
        let height: CGFloat = mode == .mirror ? 48 : 36
        return CGSize(width: width, height: height)
    }

    private func ghostSize(for candidate: CompletionCandidate) -> CGSize {
        let font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        let measured = ceil((candidate.displayText as NSString).size(withAttributes: [.font: font]).width)
        let width = min(max(measured + 48, 96), 500)
        return CGSize(width: width, height: 32)
    }

    private func screenFrame(containing frame: CGRect?) -> CGRect {
        if let frame {
            let point = CGPoint(x: frame.midX, y: frame.midY)
            if let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(point) || $0.frame.contains(point) }) {
                return screen.visibleFrame
            }
        }

        return NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1_024, height: 768)
    }
}

private struct GhostCompletionOverlay: View {
    var text: String

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.system(size: 14, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

            Image(systemName: "arrow.right.to.line")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary.opacity(0.7))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.96), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
        }
    }
}

struct SuggestionShortcutHints: Equatable {
    var nextWord: String
    var fullCompletion: String
}

private struct SuggestionBubble: View {
    var candidate: CompletionCandidate
    var mode: SuggestionOverlayMode
    var shortcutHints: SuggestionShortcutHints

    var body: some View {
        HStack(spacing: mode == .mirror ? 10 : 8) {
            LeadingIcon(kind: candidate.kind, mode: mode)
            CandidateText(candidate: candidate, mode: mode)
                .layoutPriority(2)

            Spacer(minLength: 0)

            ShortcutHint(mode: mode, shortcutHints: shortcutHints)
                .layoutPriority(1)
        }
        .padding(.horizontal, mode == .mirror ? 14 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backgroundMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(mode == .mirror ? Color.accentColor.opacity(0.24) : Color.primary.opacity(0.10))
        }
    }

    private var backgroundMaterial: Material {
        mode == .mirror ? .regularMaterial : .thinMaterial
    }
}

private struct LeadingIcon: View {
    var kind: CompletionCandidateKind
    var mode: SuggestionOverlayMode

    var body: some View {
        if mode == .mirror || kind != .completion {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
        }
    }

    private var systemImage: String {
        switch kind {
        case .completion:
            "sparkle"
        case .spellingFix:
            "text.badge.checkmark"
        case .emoji:
            "face.smiling"
        }
    }

    private var color: Color {
        switch kind {
        case .completion:
            .accentColor
        case .spellingFix:
            .green
        case .emoji:
            .orange
        }
    }
}

private struct CandidateText: View {
    var candidate: CompletionCandidate
    var mode: SuggestionOverlayMode

    var body: some View {
        switch candidate.kind {
        case .completion:
            Text(candidate.displayText)
                .font(.system(size: 14, weight: mode == .mirror ? .semibold : .medium, design: .default))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        case .spellingFix:
            HStack(spacing: 6) {
                Text(candidate.sourceText ?? "")
                    .strikethrough()
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(candidate.displayText)
                    .foregroundStyle(.primary)
            }
            .font(.system(size: 14, weight: .semibold, design: .default))
            .lineLimit(1)
            .truncationMode(.tail)
        case .emoji:
            HStack(spacing: 8) {
                Text(candidate.sourceText ?? "")
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(candidate.displayText)
                    .font(.system(size: 18, weight: .medium, design: .default))
            }
            .lineLimit(1)
            .truncationMode(.tail)
        }
    }
}

private struct ShortcutHint: View {
    var mode: SuggestionOverlayMode
    var shortcutHints: SuggestionShortcutHints

    var body: some View {
        HStack(spacing: 6) {
            HintKey(label: shortcutHints.nextWord)

            if mode == .mirror {
                Text("word")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                HintKey(label: shortcutHints.fullCompletion)

                Text("full")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }
}

private struct HintKey: View {
    var label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}
