import CoreGraphics
import Foundation

public enum SuggestionOverlayMode: String, Codable, Sendable {
    case inline
    case mirror
}

public struct SuggestionLayout: Sendable {
    public static let screenMargin: CGFloat = 8

    public init() {}

    public func origin(
        anchor: CGRect?,
        contentSize: CGSize,
        screenFrame: CGRect,
        mode: SuggestionOverlayMode
    ) -> CGPoint {
        let boundedFrame = screenFrame.isEmpty
            ? CGRect(x: 0, y: 0, width: max(contentSize.width, 1), height: max(contentSize.height, 1))
            : screenFrame

        guard let anchor, !anchor.isNull else {
            return clamp(
                CGPoint(
                    x: boundedFrame.midX - contentSize.width / 2,
                    y: boundedFrame.maxY - contentSize.height - 80
                ),
                contentSize: contentSize,
                screenFrame: boundedFrame
            )
        }

        let horizontalGap: CGFloat = mode == .mirror ? 0 : 4
        let belowGap: CGFloat = mode == .mirror ? 8 : 2
        let aboveGap: CGFloat = mode == .mirror ? 8 : 4

        let preferredX: CGFloat = switch mode {
        case .inline:
            anchor.maxX + horizontalGap
        case .mirror:
            anchor.midX - contentSize.width / 2
        }

        let preferredBelowY = anchor.minY - contentSize.height - belowGap
        let preferredAboveY = anchor.maxY + aboveGap
        let minY = boundedFrame.minY + Self.screenMargin
        let maxY = boundedFrame.maxY - Self.screenMargin

        let preferredY: CGFloat
        if preferredBelowY < minY, preferredAboveY + contentSize.height <= maxY {
            preferredY = preferredAboveY
        } else {
            preferredY = preferredBelowY
        }

        return clamp(
            CGPoint(x: preferredX, y: preferredY),
            contentSize: contentSize,
            screenFrame: boundedFrame
        )
    }

    private func clamp(_ point: CGPoint, contentSize: CGSize, screenFrame: CGRect) -> CGPoint {
        let minX = screenFrame.minX + Self.screenMargin
        let maxX = screenFrame.maxX - Self.screenMargin - contentSize.width
        let minY = screenFrame.minY + Self.screenMargin
        let maxY = screenFrame.maxY - Self.screenMargin - contentSize.height

        return CGPoint(
            x: clamped(point.x, min: minX, max: maxX),
            y: clamped(point.y, min: minY, max: maxY)
        )
    }

    private func clamped(_ value: CGFloat, min: CGFloat, max: CGFloat) -> CGFloat {
        guard max >= min else { return min }
        return Swift.min(Swift.max(value, min), max)
    }
}
