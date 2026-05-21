import Foundation

public struct CompletionEligibility: Sendable {
    public init() {}

    public func shouldAttemptCompletion(snapshot: TextSnapshot, allowMidLine: Bool) -> Bool {
        let trimmedBefore = snapshot.beforeCursor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedBefore.count >= 3 else { return false }

        if snapshot.beforeCursor.last == "\n" {
            return false
        }

        if !allowMidLine,
           !snapshot.afterCursor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }

        return true
    }
}
