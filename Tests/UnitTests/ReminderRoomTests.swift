import XCTest
@testable import PersonalLifeTracker

/// iOS ne garde que 64 rappels : les plus proches passent toujours.
final class ReminderRoomTests: XCTestCase {
    private let now: Date = Date(timeIntervalSince1970: 1_800_000_000)

    private func reminder(_ hours: Double) -> ModuleReminder {
        return ModuleReminder(key: "\(hours)", date: now.addingTimeInterval(hours * 3600), title: "", body: "")
    }

    private func pending(_ hours: [Double]) -> [(id: String, date: Date?)] {
        return hours.map { ("plt.module.a.\($0)", now.addingTimeInterval($0 * 3600)) }
    }

    func testEverythingFitsWhenThereIsRoom() {
        let plan = ReminderRoom.fitting([reminder(5), reminder(2)], pending: pending([1, 3]), limit: 4)
        XCTAssertEqual(plan.added.map(\.key), ["2.0", "5.0"])
        XCTAssertTrue(plan.evicted.isEmpty)
    }

    func testTheClosestTakesThePlaceOfTheFarthest() {
        let plan = ReminderRoom.fitting([reminder(2), reminder(50)], pending: pending([1, 30, 40]), limit: 3)
        XCTAssertEqual(plan.added.map(\.key), ["2.0"])
        XCTAssertEqual(plan.evicted, ["plt.module.a.40.0"])
    }

    func testRepeatingAndForeignRemindersAreLeftAlone() {
        let kept: [(id: String, date: Date?)] = [("plt.hours.send", now.addingTimeInterval(900 * 3600)), ("plt.module.a.week", nil)]
        let plan = ReminderRoom.fitting([reminder(2)], pending: kept, limit: 2)
        XCTAssertTrue(plan.added.isEmpty)
        XCTAssertTrue(plan.evicted.isEmpty)
    }

    func testAnOldOverflowIsTrimmed() {
        let plan = ReminderRoom.fitting([reminder(2)], pending: pending([1, 10, 20, 30, 40]), limit: 3)
        XCTAssertEqual(plan.evicted, ["plt.module.a.40.0", "plt.module.a.30.0", "plt.module.a.20.0"])
        XCTAssertEqual(plan.added.map(\.key), ["2.0"])
        XCTAssertEqual(ReminderRoom.maxPending, 60)
    }

    /// « Rappelle-moi dans trois semaines » : c'est toi qui l'as demandé, il reste.
    func testWhatYouAskedForStays() {
        let mine: String = "plt.module.todos.\(Todos.askedKey)1"
        let kept: [(id: String, date: Date?)] = [(mine, now.addingTimeInterval(500 * 3600))] + pending([10])
        XCTAssertEqual(ReminderRoom.fitting([reminder(2)], pending: kept, limit: 2).evicted, ["plt.module.a.10.0"])
        let asked: ModuleReminder = ModuleReminder(key: Todos.askedKey + "2", date: now.addingTimeInterval(400 * 3600), title: "", body: "")
        let plan = ReminderRoom.fitting([asked], pending: pending([1, 10]), limit: 2)
        XCTAssertEqual(plan.added, [asked])
        XCTAssertEqual(plan.evicted, ["plt.module.a.10.0"])
    }
}
