import Foundation

@MainActor
final class AuthViewModel: ObservableObject {
    @Published var householdId = SessionStore.shared.lastHouseholdId
    @Published var pin = ""
    @Published var helperCode = ""
    @Published var isBusy = false
    @Published var errorMessage: String?
    @Published var createdHelperCode: String?
    @Published var createdHouseholdId: String?
    @Published var createdHouseholdCode: String?
    @Published var pendingSession: SessionState?

    private let api: APIClient
    private let sessionStore: SessionStore

    init(api: APIClient? = nil, sessionStore: SessionStore? = nil) {
        self.api = api ?? .shared
        self.sessionStore = sessionStore ?? .shared
    }

    func createHousehold() async {
        errorMessage = nil
        guard pin.range(of: #"^[0-9]{4,6}$"#, options: .regularExpression) != nil else {
            errorMessage = L10n.t("error.pin_format", language: sessionStore.language)
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let response = try await api.createHousehold(pin: pin)
            pendingSession = SessionState(
                sessionToken: response.sessionToken,
                role: response.role,
                householdId: response.householdId,
                householdCode: response.householdCode
            )
            createdHelperCode = response.helperCode
            createdHouseholdId = response.householdId
            createdHouseholdCode = response.householdCode ?? response.householdId
            sessionStore.lastHouseholdId = response.householdCode ?? response.householdId
            pin = ""
        } catch {
            errorMessage = localizedAuthError(error)
        }
    }

    func joinAsEmployer() async {
        errorMessage = nil
        guard pin.range(of: #"^[0-9]{4,6}$"#, options: .regularExpression) != nil else {
            errorMessage = L10n.t("error.pin_format", language: sessionStore.language)
            return
        }
        await join(mode: .employer, secret: pin)
    }

    func joinAsHelper() async {
        errorMessage = nil
        guard helperCode.range(of: #"^[0-9]{6}$"#, options: .regularExpression) != nil else {
            errorMessage = L10n.t("error.invite_format", language: sessionStore.language)
            return
        }
        await join(mode: .helper, secret: helperCode)
    }

    func confirmCreatedHousehold() {
        guard let pendingSession else { return }
        sessionStore.save(pendingSession)
        self.pendingSession = nil
    }

    private func join(mode: UserRole, secret: String) async {
        let trimmedId = householdId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty else {
            errorMessage = L10n.t("error.household_required", language: sessionStore.language)
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let response = try await api.joinHousehold(mode: mode, secret: secret, householdId: trimmedId)
            sessionStore.save(
                SessionState(
                    sessionToken: response.sessionToken,
                    role: response.role,
                    householdId: response.householdId,
                    householdCode: response.householdCode
                )
            )
            pin = ""
            helperCode = ""
        } catch {
            errorMessage = localizedAuthError(error)
        }
    }

    private func localizedAuthError(_ error: Error) -> String {
        if let apiError = error as? APIClientError {
            switch apiError {
            case .offline:
                return L10n.t("error.offline", language: sessionStore.language)
            case .server(let code, _):
                if code == "INVALID_PIN" || code == "INVALID_PIN_FORMAT" {
                    return L10n.t("error.invalid_pin", language: sessionStore.language)
                }
                if code == "INVALID_INVITE" {
                    return L10n.t("error.invalid_invite", language: sessionStore.language)
                }
                return L10n.t("error.join_failed", language: sessionStore.language)
            default:
                return L10n.t("error.join_failed", language: sessionStore.language)
            }
        }
        return L10n.t("error.join_failed", language: sessionStore.language)
    }
}
