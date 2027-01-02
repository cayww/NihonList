import XCTest
@testable import NihonList

final class RootViewTests: XCTestCase {
    @MainActor
    func testPhaseStaysLaunchingUntilStoreIsReady() {
        XCTAssertEqual(
            RootView.phase(isReady: false, hasAnyPlan: true, setupSkipped: true),
            .launching
        )
    }

    @MainActor
    func testPhaseShowsSetupWhenNoPlanAndNotSkipped() {
        XCTAssertEqual(
            RootView.phase(isReady: true, hasAnyPlan: false, setupSkipped: false),
            .setup
        )
    }

    @MainActor
    func testPhaseShowsMainWhenPlanExists() {
        XCTAssertEqual(
            RootView.phase(isReady: true, hasAnyPlan: true, setupSkipped: false),
            .main
        )
    }

    @MainActor
    func testPhaseShowsMainWhenSetupSkipped() {
        XCTAssertEqual(
            RootView.phase(isReady: true, hasAnyPlan: false, setupSkipped: true),
            .main
        )
    }

    func testBootstrapMarksSetupCompletedOnlyWhenAnyPlanExists() {
        XCTAssertFalse(RootView.shouldMarkSetupCompleted(hasWordPlan: false, hasGrammarPlan: false))
        XCTAssertTrue(RootView.shouldMarkSetupCompleted(hasWordPlan: true, hasGrammarPlan: false))
        XCTAssertTrue(RootView.shouldMarkSetupCompleted(hasWordPlan: false, hasGrammarPlan: true))
        XCTAssertTrue(RootView.shouldMarkSetupCompleted(hasWordPlan: true, hasGrammarPlan: true))
    }
}