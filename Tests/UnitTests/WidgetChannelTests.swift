import XCTest
@testable import PersonalLifeTracker

/// Le passage de l'app vers les widgets selon qui a signé l'IPA. Exécutables et profils fabriqués à la main, noms inventés.
final class WidgetChannelTests: XCTestCase {
    private let base: String = "group.io.github.elprofessorfridg.personallifetracker"

    private func little(_ v: UInt32) -> Data { return Data([UInt8(v & 255), UInt8(v >> 8 & 255), UInt8(v >> 16 & 255), UInt8(v >> 24 & 255)]) }
    private func big(_ v: UInt32) -> Data { return Data([UInt8(v >> 24 & 255), UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255)]) }

    private func plist(_ value: [String: Any]) throws -> Data {
        return try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
    }

    /// En-tête 64 bits, une commande quelconque, puis la signature : un bloc sans intérêt et celui des droits.
    private func executable(_ entitlements: [String: Any]) throws -> Data {
        let xml: Data = try plist(entitlements)
        var file: Data = little(0xFEED_FACF) + Data(count: 12) + little(2) + Data(count: 12)
        file += little(0x1B) + little(24) + Data(count: 16)
        file += little(0x1D) + little(16) + little(96) + little(0)
        file += Data(count: 96 - file.count)
        file += big(0xFADE_0CC0) + big(0) + big(2)
        file += big(0) + big(28) + big(5) + big(36)
        file += big(0xFADE_0C02) + big(8)
        file += big(0xFADE_7171) + big(UInt32(8 + xml.count)) + xml
        return file
    }

    func testGroupsComeFromTheSignature() throws {
        let rights: [String: Any] = ["com.apple.security.application-groups": ["group.zed.2", "group.zed.1", "group.*", "autre"]]
        let file: Data = try executable(rights)
        XCTAssertEqual(SignedEntitlements.groups(SignedEntitlements.fromExecutable(file)), ["group.zed.1", "group.zed.2"])
        // Le même dans un fichier à plusieurs architectures.
        var fat: Data = big(0xCAFE_BABE) + big(1) + big(0) + big(0) + big(64) + big(UInt32(file.count)) + big(0)
        fat += Data(count: 64 - fat.count) + file
        XCTAssertEqual(SignedEntitlements.groups(SignedEntitlements.fromExecutable(fat)), ["group.zed.1", "group.zed.2"])
    }

    /// Fichier coupé, vide ou sans rapport : rien, jamais de plantage.
    func testBrokenExecutablesGiveNothing() throws {
        let file: Data = try executable(["com.apple.security.application-groups": ["group.zed.1"]])
        for size in 0..<file.count {
            XCTAssertNil(SignedEntitlements.fromExecutable(file.prefix(size)), "coupé à \(size)")
        }
        XCTAssertNil(SignedEntitlements.fromExecutable(Data("bonjour, pas un exécutable".utf8)))
        XCTAssertEqual(SignedEntitlements.groups(SignedEntitlements.fromExecutable(try executable([:]))), [])
    }

    func testGroupsComeFromTheProfile() throws {
        let inside: Data = try plist(["Name": "Profil", "Entitlements": ["com.apple.security.application-groups": ["group.zed.1"]]])
        let profile: Data = Data([0x30, 0x82, 0xFF, 0x00]) + inside + Data([0xA0, 0x00, 0xFE])
        XCTAssertEqual(SignedEntitlements.groups(SignedEntitlements.fromProfile(profile)), ["group.zed.1"])
        XCTAssertNil(SignedEntitlements.fromProfile(Data([0x30, 0x82])))
        // Un App ID générique n'accorde aucun dossier.
        let wildcard: Data = try plist(["Entitlements": ["application-identifier": "ABCDE12345.*", "keychain-access-groups": ["ABCDE12345.*"]]])
        XCTAssertEqual(SignedEntitlements.groups(SignedEntitlements.fromProfile(wildcard)), [])
    }

    func testOurGroupIsTriedFirst() {
        let granted: [String] = ["group.zed.1", base + ".ABCDE12345"]
        XCTAssertEqual(WidgetAppGroup.candidates(info: nil, granted: granted), [base + ".ABCDE12345", base, "group.zed.1"])
        XCTAssertEqual(WidgetAppGroup.candidates(info: nil, granted: [base]), [base])
    }

    /// Un dossier du certificat peut servir à d'autres apps : le fichier y porte notre nom.
    func testFileNameInAForeignGroup() {
        XCTAssertEqual(WidgetAppGroup.fileName(.snapshot, group: base), "widget_snapshot.json")
        XCTAssertEqual(WidgetAppGroup.fileName(.snapshot, group: base + ".ABCDE12345"), "widget_snapshot.json")
        XCTAssertEqual(WidgetAppGroup.fileName(.receipt, group: "group.zed.1"), "io.github.elprofessorfridg.personallifetracker.widget_receipt.json")
    }

    /// Une ancienne copie, restée après une nouvelle signature, ne cache pas la bonne.
    func testNewestSnapshotWins() throws {
        func made(_ date: Date, on: Bool) throws -> Data {
            return try JSONEncoder().encode(WidgetSnapshot(generatedAt: date, moduleEnabled: on, running: nil, weekStart: nov16(0, 0), weekEnd: nov17(0, 0),
                                                           days: [], upcoming: []))
        }
        let old: Data = try made(nov16(8, 0), on: false)
        let recent: Data = try made(nov16(9, 0), on: true)
        guard case .ready(let kept) = WidgetContent.newest([old, Data("cassé".utf8), recent]) else { return XCTFail("rien de lisible") }
        XCTAssertEqual(kept.generatedAt, nov16(9, 0))
        XCTAssertEqual(WidgetContent.newest([recent, old]), .ready(kept))
        XCTAssertEqual(WidgetContent.newest([]), .unavailable)
    }

    func testLatestReceiptWins() throws {
        let list: [Data] = [try JSONEncoder().encode([nov16(8, 0)]), Data("cassé".utf8), try JSONEncoder().encode([nov16(9, 0)])]
        XCTAssertEqual(WidgetReceipt.newest(list), nov16(9, 0))
        XCTAssertNil(WidgetReceipt.newest([]))
    }
}
