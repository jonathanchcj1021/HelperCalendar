import SwiftUI

struct RootView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @State private var selectedTab = 0

    var body: some View {
        Group {
            if sessionStore.session == nil {
                AuthView()
            } else {
                TabView(selection: $selectedTab) {
                    WeekView()
                        .tabItem {
                            Label(L10n.t("tab.week", language: sessionStore.language), systemImage: "calendar")
                        }
                        .tag(0)
                    ProgressViewScreen()
                        .tabItem {
                            Label(L10n.t("tab.progress", language: sessionStore.language), systemImage: "checkmark.circle")
                        }
                        .tag(1)
                    if sessionStore.session?.role == .employer {
                        SalaryView()
                            .tabItem {
                                Label(L10n.t("tab.salary", language: sessionStore.language), systemImage: "dollarsign.circle")
                            }
                            .tag(2)
                    }
                    SettingsView()
                        .tabItem {
                            Label(L10n.t("tab.settings", language: sessionStore.language), systemImage: "gearshape")
                        }
                        .tag(3)
                }
                .tint(AppTheme.accent)
            }
        }
        .preferredColorScheme(.light)
    }
}
