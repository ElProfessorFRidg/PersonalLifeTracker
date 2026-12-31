import XCTest
@testable import PersonalLifeTracker

/// Mon contrat : les heures au-dessus du contrat au taux de la convention.
final class ExtraHoursRulesTests: XCTestCase {
    private func rule(_ weeklyMinutes: Int) -> PackOvertimeRule? {
        let pack: ConventionPack = ConventionPack(id: "t", name: "T", rules: ConventionRules(
            overtime: PackOvertimeRule(weeklyThresholdMinutes: 2100, bands: [PackOvertimeBand(overMinutes: 480, percent: 25),
                                                                             PackOvertimeBand(overMinutes: nil, percent: 50)], source: "Test"),
            complementary: PackComplementaryRule(firstPercent: 10, beyondPercent: 25, source: "Test")))
        return ConventionOverrides.effectiveRules(pack: pack, overrides: ConventionRules(), weeklyMinutes: weeklyMinutes).overtime
    }

    /// 13 h au contrat, 35 h prévues : 1 h 18 à +10 %, 20 h 42 à +25 %.
    func testPartTimeWeekIsSplitByTheConvention() {
        let parts: [ExtraHoursPart] = ExtraHoursRules.parts(worked: 2100, quota: 780, rule: rule(780))
        XCTAssertEqual(parts, [ExtraHoursPart(minutes: 78, percent: 10), ExtraHoursPart(minutes: 1242, percent: 25)])
        XCTAssertEqual(ExtraHoursRules.summary(parts), "+10\u{00A0}% puis +25\u{00A0}%")
        XCTAssertEqual(ExtraHoursRules.gross(parts, hourly: 12), 78.0 / 60 * 13.2 + 20.7 * 15, accuracy: 0.001)
        // Au-delà de 35 h, la fin du 25 % complémentaire et le 25 % des heures sup se suivent.
        XCTAssertEqual(ExtraHoursRules.parts(worked: 2100 + 600, quota: 780, rule: rule(780)),
                       [ExtraHoursPart(minutes: 78, percent: 10), ExtraHoursPart(minutes: 1722, percent: 25), ExtraHoursPart(minutes: 120, percent: 50)])
    }

    func testOnlyHoursAboveTheContractCount() {
        XCTAssertEqual(ExtraHoursRules.parts(worked: 2100, quota: 2100, rule: rule(2100)), [])
        XCTAssertEqual(ExtraHoursRules.parts(worked: 2160, quota: 2100, rule: rule(2100)), [ExtraHoursPart(minutes: 60, percent: 25)])
        // Contrat de 39 h : les 4 premières heures sup sont déjà dedans.
        XCTAssertEqual(ExtraHoursRules.parts(worked: 2400, quota: 2340, rule: rule(2340)), [ExtraHoursPart(minutes: 60, percent: 25)])
        XCTAssertEqual(ExtraHoursRules.parts(worked: 2700, quota: 2340, rule: rule(2340)),
                       [ExtraHoursPart(minutes: 240, percent: 25), ExtraHoursPart(minutes: 120, percent: 50)])
        XCTAssertEqual(ExtraHoursRules.parts(worked: 900, quota: 780, rule: nil), [])
        XCTAssertNil(ExtraHoursRules.summary([]))
    }

    /// Un congé baisse les heures attendues, pas le seuil des majorations.
    func testLeaveDoesNotLowerTheThreshold() {
        let parts: [ExtraHoursPart] = ExtraHoursRules.parts(worked: 840, quota: 480, rule: rule(780))
        XCTAssertEqual(parts, [ExtraHoursPart(minutes: 300, percent: 0), ExtraHoursPart(minutes: 60, percent: 10)])
        XCTAssertEqual(ExtraHoursRules.summary(parts), "taux normal puis +10\u{00A0}%")
        XCTAssertNil(ExtraHoursRules.summary([ExtraHoursPart(minutes: 60, percent: 0)]))
    }

    func testTooManyExtraHoursNeedAnAmendment() {
        XCTAssertEqual(ExtraHoursRules.limit(worked: 2100, contract: 780, maxShare: 0.3333), .fullTime)
        XCTAssertEqual(ExtraHoursRules.limit(worked: 1080, contract: 780, maxShare: 0.3333), .share(minutes: 260))
        XCTAssertNil(ExtraHoursRules.limit(worked: 1040, contract: 780, maxShare: 0.3333))
        XCTAssertNil(ExtraHoursRules.limit(worked: 1080, contract: 780, maxShare: nil))
        XCTAssertNil(ExtraHoursRules.limit(worked: 2400, contract: 2100, maxShare: 0.3333))
    }
}
