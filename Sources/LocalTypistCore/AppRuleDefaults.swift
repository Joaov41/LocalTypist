import Foundation

public enum AppRuleDefaults {
    public static let known: [AppRule] = [
        AppRule(bundleID: "com.apple.Terminal", appName: "Terminal", enabled: false, mirrorMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "com.googlecode.iterm2", appName: "iTerm", enabled: false, mirrorMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "com.openai.codex", appName: "Codex", mirrorMode: false, insertionStrategy: .pasteboard),
        AppRule(bundleID: "com.microsoft.VSCode", appName: "Visual Studio Code", enabled: false, mirrorMode: true, troubleshootingMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "com.todesktop.230313mzl4w4u92", appName: "Cursor", enabled: false, mirrorMode: true, troubleshootingMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "md.obsidian", appName: "Obsidian", mirrorMode: true, troubleshootingMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "com.hnc.Discord", appName: "Discord", mirrorMode: true, troubleshootingMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", mirrorMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "com.microsoft.teams2", appName: "Microsoft Teams", mirrorMode: false, troubleshootingMode: false, insertionStrategy: .pasteboard),
        AppRule(bundleID: "com.microsoft.teams", appName: "Microsoft Teams Classic", mirrorMode: false, troubleshootingMode: false, insertionStrategy: .pasteboard),
        AppRule(bundleID: "company.thebrowser.Browser", appName: "Arc", mirrorMode: true, troubleshootingMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "app.zen-browser.zen", appName: "Zen Browser", mirrorMode: true, troubleshootingMode: true, insertionStrategy: .pasteboard),
        AppRule(bundleID: "org.mozilla.firefox", appName: "Firefox", mirrorMode: true, troubleshootingMode: true, insertionStrategy: .pasteboard)
    ]
}
