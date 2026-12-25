import Foundation

@MainActor
final class SalaryViewModel: ObservableObject {
    @Published var year: Int
    @Published var payments: [SalaryPayment] = []
    @Published var isOffline = false
    @Published var isLoading = false
    @Published var isSaving = false
    @Published var errorMessage: String?

    private let api: SalaryAPIClient
    private let sessionStore: SessionStore
    private let networkMonitor: ConnectivityMonitoring
    private let role: UserRole

    nonisolated static func canManageSalary(role: UserRole) -> Bool {
        role == .employer
    }

    var months: [String] {
        (1...12).map { String(format: "%04d-%02d", year, $0) }
    }

    init(
        api: SalaryAPIClient? = nil,
        sessionStore: SessionStore? = nil,
        networkMonitor: ConnectivityMonitoring? = nil
    ) {
        let resolvedStore = sessionStore ?? .shared
        self.api = api ?? APIClient.shared
        self.sessionStore = resolvedStore
        self.networkMonitor = networkMonitor ?? NetworkMonitor.shared
        self.role = resolvedStore.session?.role ?? .employer
        self.year = Calendar.current.component(.year, from: Date())
    }

    func payment(for month: String) -> SalaryPayment? {
        payments.first { $0.payMonth == month }
    }

    func loadYear() async {
        isLoading = true
        defer { isLoading = false }
        isOffline = api.isOffline || !networkMonitor.isOnline
        do {
            let response = try await api.getSalary(year: year)
            year = response.year
            payments = response.payments
            errorMessage = nil
        } catch {
            isOffline = api.isOffline || !networkMonitor.isOnline
            errorMessage = localizedError(error, fallback: "error.load_salary")
        }
    }

    func changeYear(_ delta: Int) async {
        year += delta
        await loadYear()
    }

    @discardableResult
    func savePayment(payMonth: String, amount: String, paidOn: String, note: String) async -> Bool {
        guard Self.canManageSalary(role: role) else { return false }
        guard !api.isOffline && networkMonitor.isOnline else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await api.mutateSalary([
                "action": "upsert_payment",
                "pay_month": payMonth,
                "amount_hkd": amount,
                "paid_on": paidOn,
                "note": note,
            ])
            await loadYear()
            return true
        } catch {
            errorMessage = localizedError(error, fallback: "error.save_failed")
            return false
        }
    }

    @discardableResult
    func deletePayment(payMonth: String) async -> Bool {
        guard Self.canManageSalary(role: role) else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            try await api.mutateSalary([
                "action": "delete_payment",
                "pay_month": payMonth,
            ])
            await loadYear()
            return true
        } catch {
            errorMessage = localizedError(error, fallback: "error.save_failed")
            return false
        }
    }

    @discardableResult
    func uploadReceipt(payMonth: String, data: Data, contentType: String, fileName: String) async -> Bool {
        isSaving = true
        defer { isSaving = false }
        do {
            try await api.uploadSalaryReceipt(payMonth: payMonth, data: data, contentType: contentType, fileName: fileName)
            await loadYear()
            return true
        } catch {
            errorMessage = localizedError(error, fallback: "error.save_failed")
            return false
        }
    }

    @discardableResult
    func deleteReceipt(_ receipt: SalaryReceipt) async -> Bool {
        isSaving = true
        defer { isSaving = false }
        do {
            try await api.mutateSalary([
                "action": "delete_receipt",
                "receipt_id": receipt.id,
            ])
            await loadYear()
            return true
        } catch {
            errorMessage = localizedError(error, fallback: "error.save_failed")
            return false
        }
    }

    private func localizedError(_ error: Error, fallback: String) -> String {
        if case APIClientError.offline = error {
            return L10n.t("error.offline", language: sessionStore.language)
        }
        if case APIClientError.unauthenticated = error {
            return L10n.t("error.unauthenticated", language: sessionStore.language)
        }
        return L10n.t(fallback, language: sessionStore.language)
    }
}
