import XCTest
import SwiftData
@testable import PersonalLifeTracker

/// Un avenant dans la base : l'ancien contrat s'arrête la veille, le nouveau prend la suite, et tout s'annule.
@MainActor
final class ContractChangeTests: XCTestCase {
    private let calendar: Calendar = Calendar.current

    private func contracts(_ context: ModelContext) throws -> [Contract] {
        return try context.fetch(FetchDescriptor<Contract>(sortBy: [SortDescriptor(\Contract.startDate)]))
    }

    private func make(_ context: ModelContext, months: Int) throws -> Contract {
        let today: Date = calendar.startOfDay(for: Date())
        let shop: Employer = Employer(name: "Boutique")
        let contract: Contract = Contract(kind: .cdi, startDate: calendar.date(byAdding: .month, value: -months, to: today) ?? today, endDate: nil, weeklyHours: 10, employer: nil)
        contract.hourlyGrossRate = 12
        context.insert(shop)
        context.insert(contract)
        contract.employer = shop
        try context.save()
        return contract
    }

    func testNewHoursStartANewContractAndUndoBringsBackTheOld() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let undo: UndoCenter = UndoCenter()
        let old: Contract = try make(context, months: 6)
        let from: Date = calendar.startOfDay(for: Date())
        let later: Date = try XCTUnwrap(calendar.date(byAdding: .month, value: 2, to: from))
        context.insert(PayRate(contractUID: old.uid, effectiveDate: later, hourlyGross: 13))
        try context.save()

        XCTAssertTrue(EmploiActions.change(old, to: HoursChange(weeklyHours: 20, from: from), context: context, undo: undo))
        let all: [Contract] = try contracts(context)
        XCTAssertEqual(all.map { $0.weeklyHours }, [10, 20])
        XCTAssertEqual(all.first?.endDate, calendar.date(byAdding: .day, value: -1, to: from))
        XCTAssertNil(all.last?.endDate)
        XCTAssertEqual(all.last?.hourlyGrossRate, 12)
        XCTAssertEqual(all.last?.employer?.name, "Boutique")
        XCTAssertEqual(try context.fetch(FetchDescriptor<PayRate>()).first?.contractUID, all.last?.uid)
        // Les taux de tout le job se suivent.
        let next: Contract = try XCTUnwrap(all.last)
        let rates: [PayRateEntry] = PaieData.rateEntries(contract: next, payRates: try context.fetch(FetchDescriptor<PayRate>()))
        XCTAssertEqual(rates.map { $0.hourlyGross }, [12, 12, 13])
        XCTAssertTrue(EmploiContrat.goesOn(old, calendar: calendar))

        undo.performUndo()
        let back: [Contract] = try contracts(context)
        XCTAssertEqual(back.map { $0.weeklyHours }, [10])
        XCTAssertNil(back.first?.endDate)
        XCTAssertEqual(try context.fetch(FetchDescriptor<PayRate>()).first?.contractUID, back.first?.uid)
    }

    func testAWrongNumberIsCorrectedInPlace() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let undo: UndoCenter = UndoCenter()
        let contract: Contract = try make(context, months: 6)
        XCTAssertTrue(EmploiActions.change(contract, to: HoursChange(weeklyHours: 12, from: contract.startDate), context: context, undo: undo))
        XCTAssertEqual(try contracts(context).map { $0.weeklyHours }, [12])
        undo.performUndo()
        XCTAssertEqual(try contracts(context).map { $0.weeklyHours }, [10])
    }
}
