import SwiftUI
import UIKit

struct AuthView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @StateObject private var viewModel = AuthViewModel()
    @State private var path: AuthPath = .family

    private enum AuthPath: String, CaseIterable {
        case family
        case helper
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    Picker("", selection: $path) {
                        Text(L10n.t("auth.family_pin", language: sessionStore.language)).tag(AuthPath.family)
                        Text(L10n.t("auth.helper_invite", language: sessionStore.language)).tag(AuthPath.helper)
                    }
                    .pickerStyle(.segmented)

                    if path == .family {
                        familyPath
                    } else {
                        helperPath
                    }

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(AppTheme.bodyFont)
                            .foregroundStyle(.red)
                    }

                    if let helperCode = viewModel.createdHelperCode {
                        createdHouseholdCard(helperCode: helperCode)
                    }
                }
                .padding(20)
            }
            .background(AppTheme.background)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("app.name", language: sessionStore.language))
                .font(AppTheme.titleFont)
                .foregroundStyle(.white)
            Text(L10n.t("auth.subtitle", language: sessionStore.language))
                .font(AppTheme.captionFont)
                .foregroundStyle(Color.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(AppTheme.header)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var familyPath: some View {
        VStack(alignment: .leading, spacing: 16) {
            labeledField(
                title: L10n.t("auth.pin", language: sessionStore.language),
                text: $viewModel.pin,
                keyboard: .numberPad
            )
            Button(L10n.t("auth.create_household", language: sessionStore.language)) {
                Task { await viewModel.createHousehold() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(viewModel.isBusy)

            Divider()

            Text(L10n.t("auth.join_family", language: sessionStore.language))
                .font(AppTheme.headingFont)
                .foregroundStyle(AppTheme.text)
            labeledField(
                title: L10n.t("auth.household_id", language: sessionStore.language),
                text: $viewModel.householdId,
                keyboard: .asciiCapable
            )
            Button(L10n.t("auth.join_with_pin", language: sessionStore.language)) {
                Task { await viewModel.joinAsEmployer() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(viewModel.isBusy)
        }
    }

    private var helperPath: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.t("auth.helper_hint", language: sessionStore.language))
                .font(AppTheme.captionFont)
                .foregroundStyle(AppTheme.muted)
            labeledField(
                title: L10n.t("auth.household_id", language: sessionStore.language),
                text: $viewModel.householdId,
                keyboard: .asciiCapable
            )
            labeledField(
                title: L10n.t("auth.invite_code", language: sessionStore.language),
                text: $viewModel.helperCode,
                keyboard: .numberPad
            )
            Button(L10n.t("auth.join_as_helper", language: sessionStore.language)) {
                Task { await viewModel.joinAsHelper() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(viewModel.isBusy)
        }
    }

    private func createdHouseholdCard(helperCode: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("auth.created", language: sessionStore.language))
                .font(AppTheme.headingFont)
            if let householdCode = viewModel.createdHouseholdCode {
                HStack {
                    Text("\(L10n.t("auth.household_id", language: sessionStore.language)): \(householdCode)")
                        .font(AppTheme.headingFont)
                        .textSelection(.enabled)
                    Spacer()
                    Button(L10n.t("common.copy", language: sessionStore.language)) {
                        UIPasteboard.general.string = householdCode
                    }
                    .font(AppTheme.captionFont)
                }
            }
            Text("\(L10n.t("auth.invite_code", language: sessionStore.language)): \(helperCode)")
                .font(AppTheme.bodyFont)
            Text(L10n.t("auth.invite_once", language: sessionStore.language))
                .font(AppTheme.captionFont)
                .foregroundStyle(AppTheme.muted)
            Button(L10n.t("auth.continue", language: sessionStore.language)) {
                viewModel.confirmCreatedHousehold()
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func labeledField(title: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(AppTheme.captionFont)
                .foregroundStyle(AppTheme.muted)
            TextField(title, text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(AppTheme.bodyFont)
                .padding(14)
                .background(AppTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTheme.bodyFont)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(AppTheme.header.opacity(!isEnabled ? 0.45 : (configuration.isPressed ? 0.8 : 1)))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
