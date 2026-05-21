import CoreGraphics
import Foundation

public struct TextSnapshot: Equatable, Sendable {
    public var bundleID: String
    public var appName: String
    public var beforeCursor: String
    public var afterCursor: String
    public var selectedRange: NSRange
    public var caretFrame: CGRect?
    public var isSecureField: Bool

    public init(
        bundleID: String,
        appName: String,
        beforeCursor: String,
        afterCursor: String,
        selectedRange: NSRange,
        caretFrame: CGRect?,
        isSecureField: Bool
    ) {
        self.bundleID = bundleID
        self.appName = appName
        self.beforeCursor = beforeCursor
        self.afterCursor = afterCursor
        self.selectedRange = selectedRange
        self.caretFrame = caretFrame
        self.isSecureField = isSecureField
    }
}

public enum CompletionMode: String, Codable, Sendable {
    case inline
    case forced
}

public enum CompletionLength: Int, CaseIterable, Codable, Sendable {
    case short = 1
    case medium = 4
    case long = 10

    public var title: String {
        switch self {
        case .short: "Short (1 word)"
        case .medium: "Medium (2-4 words)"
        case .long: "Long (5-10 words)"
        }
    }
}

public struct CompletionRequest: Equatable, Sendable {
    public var snapshot: TextSnapshot
    public var clipboardText: String?
    public var windowText: String?
    public var screenText: String?
    public var personalizationText: String?
    public var contextSections: [CompletionContextSection]
    public var customInstructions: String
    public var maxLength: CompletionLength
    public var mode: CompletionMode

    public init(
        snapshot: TextSnapshot,
        clipboardText: String?,
        windowText: String? = nil,
        screenText: String? = nil,
        personalizationText: String? = nil,
        contextSections: [CompletionContextSection] = [],
        customInstructions: String,
        maxLength: CompletionLength,
        mode: CompletionMode
    ) {
        self.snapshot = snapshot
        self.clipboardText = clipboardText
        self.windowText = windowText
        self.screenText = screenText
        self.personalizationText = personalizationText
        self.contextSections = contextSections
        self.customInstructions = customInstructions
        self.maxLength = maxLength
        self.mode = mode
    }
}

public struct CompletionContextSection: Equatable, Sendable {
    public var kind: CompletionContextKind
    public var title: String
    public var text: String
    public var priority: Int

    public init(kind: CompletionContextKind, title: String, text: String, priority: Int) {
        self.kind = kind
        self.title = title
        self.text = text
        self.priority = priority
    }
}

public enum CompletionContextKind: String, Codable, Sendable {
    case repliedMessage
    case conversationThread
    case appWindow
    case clipboard
    case screen
    case writingExamples
}

public struct CompletionCandidate: Equatable, Sendable {
    public var displayText: String
    public var fullInsertText: String
    public var nextWordInsertText: String
    public var createdAt: Date
    public var kind: CompletionCandidateKind
    public var sourceText: String?
    public var contextPrefix: String?

    public init(
        displayText: String,
        fullInsertText: String,
        nextWordInsertText: String,
        createdAt: Date = Date(),
        kind: CompletionCandidateKind = .completion,
        sourceText: String? = nil,
        contextPrefix: String? = nil
    ) {
        self.displayText = displayText
        self.fullInsertText = fullInsertText
        self.nextWordInsertText = nextWordInsertText
        self.createdAt = createdAt
        self.kind = kind
        self.sourceText = sourceText
        self.contextPrefix = contextPrefix
    }
}

public enum CompletionCandidateKind: String, Codable, Sendable {
    case completion
    case spellingFix
    case emoji
}

public enum InsertionStrategy: String, CaseIterable, Codable, Sendable {
    case automatic
    case valueReplacement
    case pasteboard

    public var title: String {
        switch self {
        case .automatic: "Automatic"
        case .valueReplacement: "Value replacement"
        case .pasteboard: "Pasteboard"
        }
    }
}

public struct AppRule: Codable, Identifiable, Equatable, Sendable {
    public var id: String { bundleID }
    public var bundleID: String
    public var appName: String
    public var enabled: Bool
    public var mirrorMode: Bool
    public var troubleshootingMode: Bool
    public var insertionStrategy: InsertionStrategy
    public var allowsClipboardContext: Bool
    public var allowsScreenContext: Bool
    public var allowsPersonalization: Bool
    public var customInstructions: String
    public var temporaryPauseUntil: Date?

    public init(
        bundleID: String,
        appName: String,
        enabled: Bool = true,
        mirrorMode: Bool = false,
        troubleshootingMode: Bool = false,
        insertionStrategy: InsertionStrategy = .automatic,
        allowsClipboardContext: Bool = true,
        allowsScreenContext: Bool = true,
        allowsPersonalization: Bool = true,
        customInstructions: String = "",
        temporaryPauseUntil: Date? = nil
    ) {
        self.bundleID = bundleID
        self.appName = appName
        self.enabled = enabled
        self.mirrorMode = mirrorMode
        self.troubleshootingMode = troubleshootingMode
        self.insertionStrategy = insertionStrategy
        self.allowsClipboardContext = allowsClipboardContext
        self.allowsScreenContext = allowsScreenContext
        self.allowsPersonalization = allowsPersonalization
        self.customInstructions = customInstructions
        self.temporaryPauseUntil = temporaryPauseUntil
    }

    private enum CodingKeys: String, CodingKey {
        case bundleID
        case appName
        case enabled
        case mirrorMode
        case troubleshootingMode
        case insertionStrategy
        case allowsClipboardContext
        case allowsScreenContext
        case allowsPersonalization
        case customInstructions
        case temporaryPauseUntil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try container.decode(String.self, forKey: .bundleID)
        appName = try container.decode(String.self, forKey: .appName)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        mirrorMode = try container.decodeIfPresent(Bool.self, forKey: .mirrorMode) ?? false
        troubleshootingMode = try container.decodeIfPresent(Bool.self, forKey: .troubleshootingMode) ?? false
        insertionStrategy = try container.decodeIfPresent(InsertionStrategy.self, forKey: .insertionStrategy) ?? .automatic
        allowsClipboardContext = try container.decodeIfPresent(Bool.self, forKey: .allowsClipboardContext) ?? true
        allowsScreenContext = try container.decodeIfPresent(Bool.self, forKey: .allowsScreenContext) ?? true
        allowsPersonalization = try container.decodeIfPresent(Bool.self, forKey: .allowsPersonalization) ?? true
        customInstructions = try container.decodeIfPresent(String.self, forKey: .customInstructions) ?? ""
        temporaryPauseUntil = try container.decodeIfPresent(Date.self, forKey: .temporaryPauseUntil)
    }
}
