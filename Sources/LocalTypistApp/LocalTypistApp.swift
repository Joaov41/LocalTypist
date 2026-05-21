import SwiftUI

@main
struct LocalTypistApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var preferences: Preferences
    @StateObject private var controller: CompletionController
    @StateObject private var statsStore: StatsStore
    @StateObject private var typingHistoryStore: TypingHistoryStore

    init() {
        let preferences = Preferences()
        let controller = CompletionController()
        let statsStore = StatsStore()
        let typingHistoryStore = TypingHistoryStore()

        _preferences = StateObject(wrappedValue: preferences)
        _controller = StateObject(wrappedValue: controller)
        _statsStore = StateObject(wrappedValue: statsStore)
        _typingHistoryStore = StateObject(wrappedValue: typingHistoryStore)

        Task { @MainActor in
            controller.configure(
                preferences: preferences,
                statsStore: statsStore,
                typingHistoryStore: typingHistoryStore
            )
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(preferences)
                .environmentObject(controller)
                .environmentObject(statsStore)
                .environmentObject(typingHistoryStore)
                .task {
                    controller.configure(
                        preferences: preferences,
                        statsStore: statsStore,
                        typingHistoryStore: typingHistoryStore
                    )
                }
        } label: {
            Text("LT")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .environmentObject(preferences)
                .environmentObject(controller)
                .environmentObject(statsStore)
                .environmentObject(typingHistoryStore)
                .frame(minWidth: 820, minHeight: 560)
                .task {
                    controller.configure(
                        preferences: preferences,
                        statsStore: statsStore,
                        typingHistoryStore: typingHistoryStore
                    )
                }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            _ = SetupDiagnostics.requestInputMonitoringAccess()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.post(name: .localTypistWillTerminate, object: nil)
    }
}

extension Notification.Name {
    static let localTypistWillTerminate = Notification.Name("LocalTypistWillTerminate")
}
