import Foundation

public struct SensitiveTextRedactor: Sendable {
    public init() {}

    public func redacted(_ text: String) -> String {
        guard !text.isEmpty else { return text }

        var output = text
        for replacement in replacements {
            output = replacing(pattern: replacement.pattern, in: output, with: replacement.template, options: replacement.options)
        }
        return output
    }

    private func replacing(
        pattern: String,
        in text: String,
        with template: String,
        options: NSRegularExpression.Options = []
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return text
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    private var replacements: [(pattern: String, template: String, options: NSRegularExpression.Options)] {
        [
            (
                #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----"#,
                "[REDACTED PRIVATE KEY]",
                []
            ),
            (
                #"\b(password|passcode|api[ _-]?key|secret|client[ _-]?secret|refresh[ _-]?token|access[ _-]?token|token)\b\s*[:=]\s*("[^"\r\n]{1,200}"|'[^'\r\n]{1,200}'|[A-Za-z0-9._~+/=\-]{6,})"#,
                "$1: [REDACTED]",
                [.caseInsensitive]
            ),
            (
                #"\b(authorization)\b\s*[:=]\s*(?:bearer\s+)?[A-Za-z0-9._~+/=\-]{8,}"#,
                "$1: [REDACTED]",
                [.caseInsensitive]
            ),
            (
                #"\bbearer\s+[A-Za-z0-9._~+/=\-]{8,}"#,
                "Bearer [REDACTED]",
                [.caseInsensitive]
            ),
            (
                #"\bsk-[A-Za-z0-9_-]{16,}\b"#,
                "sk-[REDACTED]",
                []
            ),
            (
                #"\bgithub_pat_[A-Za-z0-9_]{20,}\b"#,
                "github_pat_[REDACTED]",
                []
            ),
            (
                #"\bgh[pousr]_[A-Za-z0-9_]{20,}\b"#,
                "ghp_[REDACTED]",
                []
            ),
            (
                #"\bxox[a-z]-[A-Za-z0-9-]{10,}\b"#,
                "xox-[REDACTED]",
                [.caseInsensitive]
            ),
            (
                #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#,
                "AWS_KEY_[REDACTED]",
                []
            ),
            (
                #"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b"#,
                "[REDACTED JWT]",
                []
            )
        ]
    }
}
