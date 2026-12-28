import XCTest
@testable import PersonalLifeTracker

final class ToolTwinsTests: XCTestCase {
    /// Le même écran n'a qu'une tuile. Sa jumelle éteinte, la fonction garde la sienne.
    func testTwinsShareOneTile() {
        XCTAssertEqual(ToolTwins.visible(["weekly_review", "missing_hours", "pay"]), ["weekly_review", "pay"])
        XCTAssertEqual(ToolTwins.visible(["missing_hours", "pay"]), ["missing_hours", "pay"])
        XCTAssertEqual(ToolTwins.visible(["reliability_center", "clock_check", "battery_recovery"]), ["reliability_center"])
        XCTAssertEqual(ToolTwins.visible(["clock_check", "battery_recovery"]), ["clock_check"])
    }

    /// Une tuile en moins, seulement si l'écran gardé mène à l'autre.
    func testTheKeptScreenLeadsToTheHiddenOne() {
        for hidden in ["low_period_alert", "end_prediction", "pay_reconciliation", "exam_budget", "multi_site", "delay_log", "pay_date", "send_hours_reminder", "return_recap", "tamper_log",
                       "biometric_lock", "now_card", "search", "schedule_archive", "travel_calibration", "undo_safety"] {
            for main in ToolTwins.table[hidden] ?? [] { XCTAssertTrue(ToolLinks.after(main).contains(hidden), hidden) }
        }
        XCTAssertEqual(ToolTwins.visible(["planning_ocr", "share_import"]), ["planning_ocr"])
        XCTAssertEqual(ToolTwins.visible(["reliability_center", "data_trust"]), ["reliability_center"])
    }

    /// Aucune fonction ne peut disparaître : celle qui remplace existe et reste visible.
    func testNothingIsLost() {
        let known: Set<String> = Set(ModuleRegistry.all.map { $0.id })
        for (hidden, mains) in ToolTwins.table {
            XCTAssertTrue(known.contains(hidden), hidden)
            XCTAssertTrue(Set(mains).isSubset(of: known), hidden)
            XCTAssertFalse(ToolTwins.visible(Set(mains + [hidden])).isEmpty)
        }
    }
}
