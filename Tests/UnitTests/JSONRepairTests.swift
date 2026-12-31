import XCTest
@testable import PersonalLifeTracker

final class JSONRepairTests: XCTestCase {

    private struct Item: Codable, Equatable {
        enum Kind: String, Codable { case one, two }
        var id: Int
        var kind: Kind
    }

    private struct Box: Codable, Equatable {
        var items: [Item] = []
        var goal: Int = 7
        var names: [String: Int] = [:]
        var places: [UUID: Int] = [:]
        var note: String? = nil
    }

    private var folder: URL = FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func store<T: Codable>(_ text: String, _ type: T.Type) throws -> JSONFileStore<T> {
        let store: JSONFileStore<T> = JSONFileStore(fileName: "essai.json", directory: folder)
        try Data(text.utf8).write(to: store.url)
        return store
    }

    /// Un seul élément illisible dans la liste : les autres restent, et l'original est gardé.
    func testOneBrokenItemDoesNotLoseTheOthers() throws {
        let text: String = #"[{"id":1,"kind":"one"},{"id":2,"kind":"inconnu"},{"id":3,"kind":"two"}]"#
        let file: JSONFileStore<[Item]> = try store(text, [Item].self)
        XCTAssertEqual(file.load(defaultValue: []), [Item(id: 1, kind: .one), Item(id: 3, kind: .two)])
        file.save([])
        XCTAssertEqual(try String(contentsOf: file.damagedURL, encoding: .utf8), text)
        XCTAssertEqual(file.load(defaultValue: [Item(id: 9, kind: .one)]), [])
    }

    /// Un champ ajouté depuis prend sa valeur de départ, le reste ne bouge pas.
    func testAMissingFieldTakesItsDefault() throws {
        let place: UUID = UUID()
        let text: String = #"{"items":[{"id":1,"kind":"one"}],"names":{"a":1},"places":["\#(place.uuidString)",4],"note":"ok"}"#
        let box: Box = try store(text, Box.self).load(defaultValue: Box())
        XCTAssertEqual(box, Box(items: [Item(id: 1, kind: .one)], goal: 7, names: ["a": 1], places: [place: 4], note: "ok"))
    }

    /// Une mise à jour ajoute des champs aux éléments d'une liste : aucun élément ne se perd, et rien n'est dit abîmé.
    func testNewFieldsInsideAListLoseNothing() throws {
        struct Detail: Codable, Equatable { var size: Int = 3; var tags: [String] = [] }
        struct Chore: Codable, Equatable { var id: UUID; var name: String; var isPinned: Bool; var price: Double; var note: String; var detail: Detail; var after: String? }
        struct Chores: Codable, Equatable { var items: [Chore] = []; var detail: Detail = Detail(size: 5) }
        let text: String = #"{"items":[{"name":"pain","price":2.5},{"name":"clés"},{"name":"colis","detail":{"size":9}}],"detail":{"tags":["a"]}}"#
        let file: JSONFileStore<Chores> = try store(text, Chores.self)
        let read: Chores = file.load(defaultValue: Chores())
        XCTAssertEqual(read.items.map { $0.name }, ["pain", "clés", "colis"])
        XCTAssertEqual(read.items.map { $0.price }, [2.5, 0, 0])
        XCTAssertEqual(read.items.map { $0.detail.size }, [0, 0, 9])
        XCTAssertEqual(Set(read.items.map { $0.id }).count, 3, "Un identifiant chacun")
        XCTAssertEqual(read.detail, Detail(size: 5, tags: ["a"]), "Le réglage absent prend sa valeur de départ")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.damagedURL.path))
        XCTAssertEqual(try JSONRepair.read([Item].self, from: Data(#"[{"kind":"two"},{"kind":"one"}]"#.utf8)).map { $0.kind }, [.two, .one])
        XCTAssertThrowsError(try JSONRepair.read([Item].self, from: Data("rien".utf8)))
    }

    /// Chaque champ se répare seul : liste, dictionnaire, dictionnaire à clé, nombre.
    func testEachFieldIsRepairedAlone() throws {
        let place: UUID = UUID()
        let text: String = #"{"items":[{"id":1,"kind":"x"},{"id":2,"kind":"two"}],"goal":"beaucoup","names":{"a":1,"b":"?"},"#
            + #""places":["\#(place.uuidString)",4,"pas un lieu",5]}"#
        let box: Box = try store(text, Box.self).load(defaultValue: Box())
        XCTAssertEqual(box, Box(items: [Item(id: 2, kind: .two)], goal: 7, names: ["a": 1], places: [place: 4]))
    }

    func testAFileCutInTheMiddleFallsBackAndIsKept() throws {
        let file: JSONFileStore<Box> = try store(#"{"items":[{"id":1,"ki"#, Box.self)
        XCTAssertEqual(file.load(defaultValue: Box()), Box())
        XCTAssertEqual(JSONRepair.recentCopies(in: folder, now: Date()).map { $0.lastPathComponent }, ["essai.json.abime"])
        XCTAssertEqual(JSONRepair.recentCopies(in: folder, now: Date().addingTimeInterval(31 * 86_400)), [])
    }

    /// Un fichier sain ou absent ne laisse aucune copie.
    func testAHealthyFileLeavesNoCopy() throws {
        let file: JSONFileStore<Box> = JSONFileStore(fileName: "sain.json", directory: folder)
        XCTAssertEqual(file.load(defaultValue: Box()), Box())
        file.save(Box(items: [Item(id: 1, kind: .one)], goal: 3))
        XCTAssertEqual(file.load(defaultValue: Box()).goal, 3)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.damagedURL.path))
    }
}
