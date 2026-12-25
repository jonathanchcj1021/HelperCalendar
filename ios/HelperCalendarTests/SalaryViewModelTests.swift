import XCTest
@testable import HelperCalendar

final class SalaryViewModelTests: XCTestCase {
    func testHelperCannotOpenSalaryTab() {
        XCTAssertFalse(SalaryViewModel.canManageSalary(role: .helper))
        XCTAssertTrue(SalaryViewModel.canManageSalary(role: .employer))
    }

    @MainActor
    func testEmployerLoadsYearPayments() async {
        let api = FakeSalaryAPI()
        api.response = SalaryYearResponse(
            year: 2026,
            payments: [
                SalaryPayment(
                    id: "pay-1",
                    payMonth: "2026-12",
                    amountHkd: "4990.00",
                    paidOn: "2026-12-05",
                    note: "銀行轉帳",
                    receipts: []
                ),
            ]
        )
        let viewModel = SalaryViewModel(api: api, networkMonitor: FakeNetworkMonitor(isOnline: true))
        viewModel.year = 2026

        await viewModel.loadYear()

        XCTAssertEqual(viewModel.payment(for: "2026-12")?.amountHkd, "4990.00")
        XCTAssertNil(viewModel.payment(for: "2026-11"))
        XCTAssertEqual(api.lastYear, 2026)
    }

    @MainActor
    func testSavePaymentSendsUpsertPayload() async {
        let api = FakeSalaryAPI()
        api.response = SalaryYearResponse(year: 2026, payments: [])
        let viewModel = SalaryViewModel(api: api, networkMonitor: FakeNetworkMonitor(isOnline: true))
        viewModel.year = 2026
        await viewModel.loadYear()

        let saved = await viewModel.savePayment(
            payMonth: "2026-12",
            amount: "4990",
            paidOn: "2026-12-05",
            note: "銀行轉帳"
        )

        XCTAssertTrue(saved)
        XCTAssertEqual(api.lastPayload?["action"] as? String, "upsert_payment")
        XCTAssertEqual(api.lastPayload?["pay_month"] as? String, "2026-12")
        XCTAssertEqual(api.lastPayload?["amount_hkd"] as? String, "4990")
    }
}

@MainActor
private final class FakeSalaryAPI: SalaryAPIClient {
    var isOffline = false
    var response = SalaryYearResponse(year: 2026, payments: [])
    var lastYear: Int?
    var lastPayload: [String: Any]?

    func getSalary(year: Int) async throws -> SalaryYearResponse {
        lastYear = year
        return response
    }

    func mutateSalary(_ payload: [String: Any]) async throws {
        lastPayload = payload
    }

    func uploadSalaryReceipt(payMonth: String, data: Data, contentType: String, fileName: String) async throws {}
}

private final class FakeNetworkMonitor: ConnectivityMonitoring {
    var isOnline: Bool

    init(isOnline: Bool) {
        self.isOnline = isOnline
    }

    func addObserver(_ handler: @escaping (Bool) -> Void) -> UUID {
        UUID()
    }

    func removeObserver(_ id: UUID) {}
}
