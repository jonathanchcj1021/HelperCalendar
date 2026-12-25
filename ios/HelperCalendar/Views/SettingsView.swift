import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @State private var rotatedCode: String?
    @State private var errorMessage: String?
    @State private var isBusy = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        languageSection
                        householdSection
                        if sessionStore.session?.role == .employer {
                            inviteSection
                        }
                        Button(L10n.t("settings.logout", language: sessionStore.language)) {
                            Task { await logout() }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isBusy)
                        if let errorMessage {
                            Text(errorMessage)
                                .font(AppTheme.captionFont)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(20)
                }
            }
            .background(AppTheme.background)
            .navigationBarHidden(true)
        }
    }

    private var header: some View {
        HStack {
            Text(L10n.t("settings.title", language: sessionStore.language))
                .font(AppTheme.titleFont)
                .foregroundStyle(.white)
            Spacer()
        }
        .padding(20)
        .background(AppTheme.header)
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("settings.language", language: sessionStore.language))
                .font(AppTheme.headingFont)
            Picker(L10n.t("settings.language", language: sessionStore.language), selection: $sessionStore.language) {
                Text("繁體中文").tag(AppLanguage.zhHant)
                Text("English").tag(AppLanguage.en)
            }
            .pickerStyle(.segmented)
        }
    }

    private var householdSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("auth.household_id", language: sessionStore.language))
                .font(AppTheme.headingFont)
            HStack {
                Text(sessionStore.session?.householdCode ?? sessionStore.session?.householdId ?? "")
                    .font(AppTheme.headingFont)
                    .textSelection(.enabled)
                Spacer()
                Button(L10n.t("common.copy", language: sessionStore.language)) {
                    UIPasteboard.general.string = sessionStore.session?.householdCode ?? sessionStore.session?.householdId
                }
                .font(AppTheme.captionFont)
            }
            Text(sessionStore.session?.role == .helper
                 ? L10n.t("role.helper", language: sessionStore.language)
                 : L10n.t("role.family", language: sessionStore.language))
                .font(AppTheme.bodyFont)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var inviteSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("settings.invite", language: sessionStore.language))
                .font(AppTheme.headingFont)
            Text(L10n.t("settings.invite_hint", language: sessionStore.language))
                .font(AppTheme.captionFont)
                .foregroundStyle(AppTheme.muted)
            Button(L10n.t("settings.rotate_invite", language: sessionStore.language)) {
                Task { await rotateInvite() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isBusy)
            if let rotatedCode {
                Text("\(L10n.t("auth.invite_code", language: sessionStore.language)): \(rotatedCode)")
                    .font(AppTheme.titleFont)
                    .foregroundStyle(AppTheme.header)
                Text(L10n.t("auth.invite_once", language: sessionStore.language))
                    .font(AppTheme.captionFont)
                    .foregroundStyle(AppTheme.muted)
            }
        }
    }

    private func logout() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await APIClient.shared.logout()
        } catch {
            // Revoke is best-effort; local session must still be cleared.
        }
        sessionStore.clear()
    }

    private func rotateInvite() async {
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            let response = try await APIClient.shared.rotateHelperCode()
            rotatedCode = response.helperCode
        } catch APIClientError.offline {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
        } catch {
            errorMessage = L10n.t("error.save_failed", language: sessionStore.language)
        }
    }
}
