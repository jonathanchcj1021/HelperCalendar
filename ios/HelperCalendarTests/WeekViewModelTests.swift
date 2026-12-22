import XCTest
@testable import HelperCalendar

final class WeekViewModelTests: XCTestCase {
    func testHelperCannotEditPlan() {
        XCTAssertFalse(WeekViewModel.canEditPlan(role: .helper))
        XCTAssertTrue(WeekViewModel.canEditPlan(role: .employer))
    }
}
