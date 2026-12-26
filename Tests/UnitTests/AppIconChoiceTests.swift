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
        XCTAssertTrue(AppIconSwitcher.shared.isSupported)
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

    // MARK: - Changement

    private struct Refused: Error {}

    /// L'écran relit le choix pendant qu'iOS travaille : la réponse vient d'ici, sans rien redemander à iOS.
    func testTheChoiceIsKnownWhileIOSIsStillWorking() async throws {
        var asked: [String?] = []
        var seen: [AppIconChoice] = []
        var switcher: AppIconSwitcher?
        switcher = AppIconSwitcher(isSupported: true, name: "AppIcon-hibou") { (name: String?) in
            asked.append(name)
            if let running = switcher {
                seen.append(running.current)
                XCTAssertTrue(running.isChanging)
                // Un second toucher pendant le changement ne part pas chez iOS.
                try await running.apply(.crayon)
            }
        }
        let tested: AppIconSwitcher = try XCTUnwrap(switcher)
        XCTAssertEqual(tested.current, .hibou)
        try await tested.apply(.ticket)
        XCTAssertEqual(seen, [.ticket])
        XCTAssertEqual(asked, ["AppIcon-ticket"])
        XCTAssertEqual(tested.current, .ticket)
        XCTAssertFalse(tested.isChanging)
        try await tested.apply(.ticket)
        XCTAssertEqual(asked.count, 1, "l'icône déjà mise est redemandée")
    }

    func testARefusedIconGivesThePreviousOneBack() async {
        let tested: AppIconSwitcher = AppIconSwitcher(isSupported: true, name: "AppIcon-coche") { (_: String?) in throw Refused() }
        do {
            try await tested.apply(.origine)
            XCTFail("le refus d'iOS est passé sous silence")
        } catch {
            XCTAssertTrue(error is Refused)
        }
        XCTAssertEqual(tested.current, .coche)
        XCTAssertFalse(tested.isChanging)
    }
}
