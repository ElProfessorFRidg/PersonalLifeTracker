import UIKit
import XCTest
@testable import PersonalLifeTracker

/// Un nom de pictogramme mal écrit n'affiche rien, sans erreur : ils sont tous demandés à iOS.
final class SymbolsExistTests: XCTestCase {
    private func assertExist(_ names: [String], file: StaticString = #filePath, line: UInt = #line) {
        let missing: [String] = Array(Set(names.filter { UIImage(systemName: $0) == nil })).sorted()
        XCTAssertEqual(missing, [], file: file, line: line)
    }

    func testEveryNameIsKnownToIOS() {
        assertExist(ModuleRegistry.all.map { ModuleIcons.symbol(for: $0.id) })
        assertExist(News.editions.flatMap { $0.items.map { $0.symbol } })
        assertExist(QuoChecklistRules.allSymbols)
    }
}
