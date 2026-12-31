import SwiftUI
import XCTest
@testable import PersonalLifeTracker

/// L'écran est fermé, « Annuler » reste : le fichier change quand même.
@MainActor
final class SavedUndoTests: XCTestCase {
    func testUndoSavesWhatIsOnDisk() throws {
        let folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store: JSONFileStore<[String]> = JSONFileStore(fileName: "liste.json", directory: folder)
        // Le fichier a gagné « lait » depuis que l'écran est parti.
        XCTAssertTrue(store.save(["pain", "lait"]))
        var shown: [String] = ["pain"]
        let binding: Binding<[String]> = Binding(get: { shown }, set: { shown = $0 })
        binding.undo(in: store) { $0.insert("œufs", at: 0) }
        XCTAssertEqual(store.load(defaultValue: []), ["œufs", "pain", "lait"])
        XCTAssertEqual(shown, ["œufs", "pain", "lait"])
    }
}
