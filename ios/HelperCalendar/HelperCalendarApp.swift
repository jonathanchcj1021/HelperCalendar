import SwiftUI

@main
struct HelperCalendarApp: App {
    @StateObject private var sessionStore = SessionStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(sessionStore)
                .environment(\.locale, Locale(identifier: sessionStore.language.rawValue))
        }
    }
}
