import XCTest
@testable import PersonalLifeTracker

/// Annuler ne remet que ce que l'action a touché.
final class ItemRevertTests: XCTestCase {
    private struct Item: Identifiable, Equatable {
        let id: Int
        var text: String = ""
    }

    private func list(_ ids: Int...) -> [Item] { return ids.map { Item(id: $0) } }

    func testDeletedComesBackAtItsPlace() {
        XCTAssertEqual(ItemRevert.items(before: list(1, 2, 3), after: list(1, 3), now: list(1, 3)), list(1, 2, 3))
        // Ajouté depuis : gardé.
        XCTAssertEqual(ItemRevert.items(before: list(1, 2, 3), after: list(1, 3), now: list(1, 3, 4)), list(1, 2, 3, 4))
        XCTAssertEqual(ItemRevert.items(before: list(1, 2), after: [], now: []), list(1, 2))
    }

    func testChangedAndCreated() {
        let before: [Item] = [Item(id: 1), Item(id: 2)]
        let after: [Item] = [Item(id: 1, text: "fait"), Item(id: 2), Item(id: 3)]
        // Le 2 a changé depuis, par une autre action : il garde son changement.
        let now: [Item] = [Item(id: 1, text: "fait"), Item(id: 2, text: "autre"), Item(id: 3), Item(id: 4)]
        XCTAssertEqual(ItemRevert.items(before: before, after: after, now: now), [Item(id: 1), Item(id: 2, text: "autre"), Item(id: 4)])
        // Déjà supprimé depuis : il ne revient pas.
        XCTAssertEqual(ItemRevert.items(before: before, after: after, now: [Item(id: 2)]), [Item(id: 2)])
    }
}
