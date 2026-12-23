import UIKit
import XCTest
@testable import PersonalLifeTracker

@MainActor
final class AppIconChoiceTests: XCTestCase {

    /// Sans le réglage de compilation, Xcode laisse ces icônes hors de l'app et iOS refuse de les mettre.
    func testEveryAlternateIconIsDeclaredInTheBuiltApp() throws {
        let icons: [String: Any] = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternates: [String: Any] = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        XCTAssertEqual(alternates.keys.sorted(), ["AppIcon-cadran", "AppIcon-coche", "AppIcon-crayon", "AppIcon-epingle", "AppIcon-hibou",
                                                  "AppIcon-joursoir", "AppIcon-lettre", "AppIcon-mallette", "AppIcon-sourire", "AppIcon-ticket"])
        XCTAssertEqual(Set(alternates.keys), Set(AppIconChoice.allCases.compactMap { $0.alternateName }))
        XCTAssertTrue(AppIconSwitcher.isSupported)
    }

    func testEveryChoiceHasItsPreview() {
        for choice in AppIconChoice.allCases {
            XCTAssertNotNil(UIImage(named: choice.previewName), "aperçu absent : \(choice.previewName)")
        }
    }

    func testChoiceFromTheNameGivenByIOS() {
        XCTAssertEqual(AppIconChoice.matching(alternateName: nil), .origine)
        XCTAssertEqual(AppIconChoice.matching(alternateName: "AppIcon-hibou"), .hibou)
        XCTAssertEqual(AppIconChoice.matching(alternateName: "AppIcon-joursoir"), .joursoir)
        // Une icône retirée dans une version suivante.
        XCTAssertEqual(AppIconChoice.matching(alternateName: "AppIcon-disparue"), .origine)
    }

    func testElevenChoicesWithDistinctNames() {
        XCTAssertEqual(AppIconChoice.allCases.count, 11)
        XCTAssertEqual(AppIconChoice.allCases.first, .origine)
        XCTAssertNil(AppIconChoice.origine.alternateName)
        XCTAssertEqual(Set(AppIconChoice.allCases.map { $0.title }).count, 11)
    }
}
