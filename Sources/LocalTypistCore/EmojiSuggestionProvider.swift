import Foundation

public struct EmojiSuggestionProvider: Sendable {
    public init() {}

    public func candidate(beforeCursor: String) -> CompletionCandidate? {
        guard let token = currentToken(in: beforeCursor),
              token.hasPrefix(":"),
              token.count >= 3 else {
            return nil
        }

        let query = String(token.dropFirst()).lowercased()
        guard let match = Self.entries
            .filter({ $0.key.hasPrefix(query) || $0.aliases.contains(where: { $0.hasPrefix(query) }) })
            .sorted(by: { lhs, rhs in
                if lhs.key == query { return true }
                if rhs.key == query { return false }
                return lhs.key.count < rhs.key.count
            })
            .first else {
            return nil
        }

        return CompletionCandidate(
            displayText: match.symbol,
            fullInsertText: match.symbol,
            nextWordInsertText: match.symbol,
            kind: .emoji,
            sourceText: token
        )
    }

    private func currentToken(in text: String) -> String? {
        guard let last = text.unicodeScalars.last,
              !CharacterSet.whitespacesAndNewlines.contains(last) else {
            return nil
        }

        var start = text.endIndex
        while start > text.startIndex {
            let previous = text.index(before: start)
            if text[previous].unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }) {
                break
            }
            start = previous
        }

        let token = String(text[start...])
        return token.isEmpty ? nil : token
    }

    private static let entries: [EmojiEntry] = [
        EmojiEntry(key: "smile", symbol: "😊", aliases: ["happy", "joy"]),
        EmojiEntry(key: "laugh", symbol: "😂", aliases: ["lol", "haha"]),
        EmojiEntry(key: "heart", symbol: "❤️", aliases: ["love"]),
        EmojiEntry(key: "thumbsup", symbol: "👍", aliases: ["yes", "ok", "like"]),
        EmojiEntry(key: "thumbsdown", symbol: "👎", aliases: ["no", "dislike"]),
        EmojiEntry(key: "fire", symbol: "🔥", aliases: ["lit"]),
        EmojiEntry(key: "sparkles", symbol: "✨", aliases: ["magic"]),
        EmojiEntry(key: "check", symbol: "✅", aliases: ["done", "success"]),
        EmojiEntry(key: "cross", symbol: "❌", aliases: ["x", "nope"]),
        EmojiEntry(key: "warning", symbol: "⚠️", aliases: ["alert"]),
        EmojiEntry(key: "eyes", symbol: "👀", aliases: ["look"]),
        EmojiEntry(key: "pray", symbol: "🙏", aliases: ["thanks", "please"]),
        EmojiEntry(key: "rocket", symbol: "🚀", aliases: ["ship", "launch"]),
        EmojiEntry(key: "party", symbol: "🎉", aliases: ["celebrate", "tada"]),
        EmojiEntry(key: "thinking", symbol: "🤔", aliases: ["hmm"]),
        EmojiEntry(key: "cry", symbol: "😢", aliases: ["sad"]),
        EmojiEntry(key: "angry", symbol: "😠", aliases: ["mad"]),
        EmojiEntry(key: "wave", symbol: "👋", aliases: ["hello", "hi"]),
        EmojiEntry(key: "clap", symbol: "👏", aliases: ["applause"]),
        EmojiEntry(key: "coffee", symbol: "☕️", aliases: ["cafe"]),
        EmojiEntry(key: "calendar", symbol: "📅", aliases: ["date"]),
        EmojiEntry(key: "email", symbol: "✉️", aliases: ["mail"]),
        EmojiEntry(key: "phone", symbol: "📞", aliases: ["call"]),
        EmojiEntry(key: "money", symbol: "💰", aliases: ["cash", "price"]),
        EmojiEntry(key: "idea", symbol: "💡", aliases: ["lightbulb"]),
        EmojiEntry(key: "bug", symbol: "🐞", aliases: ["issue"]),
        EmojiEntry(key: "lock", symbol: "🔒", aliases: ["secure", "privacy"]),
        EmojiEntry(key: "star", symbol: "⭐️", aliases: ["favorite"]),
        EmojiEntry(key: "pin", symbol: "📌", aliases: ["note"]),
        EmojiEntry(key: "write", symbol: "✍️", aliases: ["typing"]),
        EmojiEntry(key: "up", symbol: "⬆️", aliases: ["increase"]),
        EmojiEntry(key: "down", symbol: "⬇️", aliases: ["decrease"]),
        EmojiEntry(key: "left", symbol: "⬅️", aliases: ["back"]),
        EmojiEntry(key: "right", symbol: "➡️", aliases: ["next"]),
        EmojiEntry(key: "portugal", symbol: "🇵🇹", aliases: ["pt"]),
        EmojiEntry(key: "usa", symbol: "🇺🇸", aliases: ["us"]),
        EmojiEntry(key: "brazil", symbol: "🇧🇷", aliases: ["br"]),
        EmojiEntry(key: "uk", symbol: "🇬🇧", aliases: ["gb"])
    ]
}

private struct EmojiEntry: Sendable {
    var key: String
    var symbol: String
    var aliases: [String]
}
