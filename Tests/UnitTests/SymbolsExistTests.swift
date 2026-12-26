import UIKit
import XCTest
@testable import PersonalLifeTracker

/// Un nom de pictogramme mal écrit n'affiche rien, sans erreur : ils sont tous demandés à iOS.
final class SymbolsExistTests: XCTestCase {
    private func missing(_ names: [String]) -> [String] {
        return Array(Set(names.filter { UIImage(systemName: $0) == nil })).sorted()
    }

    func testEveryNameIsKnownToIOS() {
        XCTAssertEqual(missing(ModuleRegistry.all.map { ModuleIcons.symbol(for: $0.id) }), [])
        XCTAssertEqual(missing(News.editions.flatMap { $0.items.map { $0.symbol } }), [])
        XCTAssertEqual(missing(Resolution.Kind.allCases.map { Resolutions.symbol($0) }), [])
        XCTAssertEqual(missing(QuoChecklistRules.allSymbols), [])
    }
}
