import Metal
import UIKit
import XCTest
@testable import PersonalLifeTracker

/// Une année inventée, pour les captures et les essais de dessin : une épicerie, un restaurant, des cours et quelques courses.
enum RetroSample {
    static func year(_ calendar: Calendar) -> Retro? {
        func at(_ day: Date, _ hour: Int, _ minute: Int) -> Date { return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day }
        let start: Date = makeDate(calendar, 2026, 1, 1, 0, 0)
        // Heures par jour travaillé, mois par mois : l'été est chargé, la fin d'année calme.
        let lengths: [Int] = [4, 4, 5, 4, 5, 7, 8, 8, 5, 4, 4, 3]
        var sessions: [SessionFact] = []
        for offset in 0..<355 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let month: Int = calendar.component(.month, from: day)
            let weekday: Int = calendar.component(.weekday, from: day)
            let isAway: Bool = offset >= 226 && offset < 240
            if weekday >= 2 && weekday <= 5 && month != 7 && month != 8 {
                sessions.append(SessionFact(activity: .education, start: at(day, 8, 0), end: at(day, 12, 0), placeName: "Lycée"))
            }
            if !isAway && (weekday == 7 || weekday == 1 || weekday == 4 || (weekday == 6 && offset % 3 == 0)) {
                let isDinner: Bool = weekday == 6
                let from: Date = at(day, isDinner ? 18 : 13, offset % 4 * 5)
                sessions.append(SessionFact(start: from, end: from.addingTimeInterval(Double(lengths[month - 1] * 60 + offset % 5 * 7) * 60),
                                            placeName: isDinner ? "Restaurant du port" : "Épicerie du centre"))
            }
            if weekday == 3 && offset % 2 == 0 {
                sessions.append(SessionFact(activity: .shopping, start: at(day, 17, 0), end: at(day, 18, 10), placeName: "Marché"))
            }
        }
        let facts: AppFacts = AppFacts(sessions: sessions.sorted { $0.start < $1.start }, base: .exact)
        return RetroRules.make(.year, interval: FactPeriods.year(start, calendar: calendar), facts: facts, gross: "≈\u{00A0}6 204,50\u{00A0}€",
                               now: makeDate(calendar, 2026, 12, 24, 9, 0), calendar: calendar)
    }
}

/// Le dessin de la carte graphique, comparé point par point au calcul fait en Swift.
@MainActor
final class RetroShaderTests: XCTestCase {
    private let width: Int = 780
    private let height: Int = 1688
    private let arts: [(RetroArt, RetroLook)] = [
        (.opening, .opening), (.waves, .total), (.braids([5, 3, 1]), .share), (.riddle, .riddle), (.bloom(60), .place), (.twin, .duo),
        (.ridge([31, 28, 40, 35, 52, 61, 88, 74, 45, 38, 30, 12]), .month), (.dial((0..<24).map { Double($0 % 13) }), .hour), (.burst(3), .day), (.calm, .calm),
        (.night(27), .night), (.ticket, .ticket)]

    private func plate(_ art: RetroArt, _ look: RetroLook) -> RetroPlate {
        return RetroArtMath.plate(art, look: look, width: 390, height: 844, top: 230, bottom: 610, pulse: [1, 2, 3, 4, 5, 6, 7, 6, 5, 4, 3, 2])
    }

    /// Quatre octets par pixel : bleu, vert, rouge, opacité.
    private func pixels(_ press: RetroPress, from before: RetroPlate, to after: RetroPlate, progress: Float, edge: Float) throws -> [UInt8] {
        let d: MTLTextureDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: RetroPress.format, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let texture: MTLTexture = try XCTUnwrap(press.device.makeTexture(descriptor: d))
        let pass: MTLRenderPassDescriptor = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let buffer: MTLCommandBuffer = try XCTUnwrap(press.queue.makeCommandBuffer())
        press.draw(RetroShader.slots(from: before, to: after, width: 390, height: 844, scale: 2, clock: 0, progress: progress, edge: edge, force: 0,
                                     finger: SIMD2<Float>(0, 0)), pass: pass, buffer: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        XCTAssertNil(buffer.error)
        var bytes: [UInt8] = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return bytes
    }

    private func distance(_ bytes: [UInt8], _ x: Int, _ y: Int, _ color: SIMD3<Float>) -> Float {
        let i: Int = (y * width + x) * 4
        let seen: SIMD3<Float> = SIMD3<Float>(Float(bytes[i + 2]), Float(bytes[i + 1]), Float(bytes[i])) / 255
        let d: SIMD3<Float> = seen - color
        return (d * d).sum().squareRoot()
    }

    private func write(_ image: UIImage?, _ name: String) {
        guard let data = image?.pngData() else { return XCTFail("\(name) : image absente") }
        XCTAssertNoThrow(try data.write(to: ScreenSnapshotTests.prepareDirectory().appendingPathComponent(name), options: .atomic))
    }

    private func image(_ bytes: [UInt8]) -> UIImage? {
        var copy: [UInt8] = bytes
        let info: UInt32 = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return copy.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> UIImage? in
            CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)?.makeImage().map { UIImage(cgImage: $0) }
        }
    }

    func testTheGraphicsCardDrawsTheSameLines() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            // Machine sans carte graphique : l'app doit prendre le dessin fixe.
            XCTAssertNil(RetroPress.shared)
            return
        }
        XCTAssertNoThrow(try device.makeLibrary(source: RetroShader.source, options: nil))
        let press: RetroPress = try XCTUnwrap(RetroPress.shared)
        for (art, look) in arts {
            let p: RetroPlate = plate(art, look)
            let bytes: [UInt8] = try pixels(press, from: p, to: p, progress: 1, edge: 900)
            var seen: Int = 0
            var inked: Int = 0
            for group in 0..<RetroArtMath.groups where !p.shapes[group].isHidden {
                for line in stride(from: 0, to: 30, by: 6) {
                    for step in 0..<40 {
                        let q: SIMD2<Float> = RetroArtMath.point(p, group: group, u: Float(line) / 30, t: Float(step) / 40, time: 0, width: 390)
                        let x: Int = Int(q.x * 2)
                        let y: Int = Int(q.y * 2)
                        if x < 1 || y < 1 || x >= width - 1 || y >= height - 1 { continue }
                        seen += 1
                        if distance(bytes, x, y, p.background) > 0.08 { inked += 1 }
                    }
                }
            }
            XCTAssertGreaterThan(seen, 50, "\(art)")
            XCTAssertGreaterThan(Double(inked) / Double(max(1, seen)), 0.93, "\(art)")
        }
    }

    /// À mi-passage : la nouvelle couleur en haut, l'ancienne en bas, et les lignes en route.
    func testTheNewColorRollsDown() throws {
        guard let press = RetroPress.shared else {
            XCTAssertNil(MTLCreateSystemDefaultDevice())
            return
        }
        let before: RetroPlate = plate(.opening, .opening)
        let after: RetroPlate = plate(.waves, .total)
        let bytes: [UInt8] = try pixels(press, from: before, to: after, progress: 0.35, edge: 400)
        // Deux points du bord où aucune ligne ne passe à moins de 60 points.
        XCTAssertLessThan(distance(bytes, 2, 40, after.background), 0.02)
        XCTAssertLessThan(distance(bytes, 2, 1600, before.background), 0.02)
        write(image(bytes), "25-retro-passage.png")
    }

    func testTheSampleYearTellsEverything() {
        let retro: Retro? = RetroSample.year(TestCalendar.utc)
        XCTAssertEqual(retro?.pages.map { $0.id }, ["debut", "total", "partage", "devine", "mois", "jour", "lieu", "duo", "heure", "record", "calme", "soirs", "brut", "ticket"])
    }

    func testTheTicketIsDrawnForAStory() throws {
        let retro: Retro = try XCTUnwrap(RetroSample.year(TestCalendar.utc))
        let images: RetroTicketImages = RetroTicketImages(retro.ticket)
        XCTAssertEqual(images.poster.size, CGSize(width: 1080, height: 1920))
        XCTAssertEqual(images.ticket.size, CGSize(width: 1000, height: 1900))
        write(images.poster, "25-retro-partage.png")
    }
}
