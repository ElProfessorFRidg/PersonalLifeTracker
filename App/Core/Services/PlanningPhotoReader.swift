import CoreGraphics
import Foundation

/// Photo ou capture d'un planning : trouve la feuille, la lit, et relit de plus près seulement si le compte n'y est pas.
/// Tout se passe sur l'appareil.
enum PlanningPhotoReader {
    struct Page {
        /// La feuille seule quand l'image avait du vide autour. Les positions de `lines` sont les siennes.
        let image: CGImage
        let lines: [OCRTextLine]
    }

    /// La feuille et son texte.
    static func page(_ image: CGImage, options: ScheduleParseOptions, progress: ((Double) -> Void)? = nil) async throws -> Page {
        var tried: [Page] = []
        if let sheet = sheet(image) {
            let page: Page = Page(image: sheet, lines: try await ScheduleOCR.recognizeLines(in: sheet, progress: progress))
            if ScheduleReading(page.lines, options: options).isTable { return page }
            tried.append(page)
        }
        let whole: Page = Page(image: image, lines: try await ScheduleOCR.recognizeLines(in: image, progress: tried.isEmpty ? progress : nil))
        tried.append(whole)
        // Même tableau perdu au milieu, mais sur fond clair : ce sont ses jours et ses heures qui disent où regarder.
        if let band = SchedulePage.band(whole.lines), let closer = cropped(image, band) {
            tried.append(Page(image: closer, lines: try await ScheduleOCR.recognizeLines(in: closer)))
        }
        var best: Page = tried[0]
        var score: Int = ScheduleReading(best.lines, options: options).score
        for page in tried.dropFirst() {
            let other: Int = ScheduleReading(page.lines, options: options).score
            if other > score || (other == 0 && score == 0 && page.lines.count > best.lines.count) { (best, score) = (page, other) }
        }
        return best
    }

    /// Une deuxième lecture, agrandie, quand des heures ne font pas le total imprimé, qu'une case est illisible ou qu'il en manque sur un texte minuscule.
    static func checked(_ page: Page, options: ScheduleParseOptions) async -> Page {
        let first: ScheduleReading = ScheduleReading(page.lines, options: options)
        let height: Double = ScheduleTextParser.median(page.lines.map { $0.height }) * Double(page.image.height)
        if !first.isTable || height <= 0 || !(first.isDoubtful || (first.hasEmptyCells && height < 16)) { return page }
        var result: ScheduleReading = first
        for (columns, factor) in [(2, 2.0), (2, 3.0)] {
            if Task.isCancelled { return page }
            // Un texte déjà grand ne gagne rien à être agrandi encore.
            let scale: Double = min(factor, max(1, 40 / height), 3600 / Double(max(page.image.width / columns, page.image.height)))
            guard let lines = await closer(page.image, columns: columns, scale: scale) else { continue }
            result = result.completed(by: ScheduleReading(lines, options: options), options: options)
            if !result.isDoubtful { break }
        }
        return Page(image: page.image, lines: result.lines)
    }

    // MARK: - Image

    private static func sheet(_ image: CGImage) -> CGImage? {
        let width: Int = 160
        let height: Int = max(1, image.height * width / max(1, image.width))
        var luma: [UInt8] = [UInt8](repeating: 0, count: width * height)
        let isDrawn: Bool = luma.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn, let found = SchedulePage.sheet(luma: luma, width: width, height: height) else { return nil }
        return cropped(image, found)
    }

    private static func cropped(_ image: CGImage, _ part: NormalizedRect) -> CGImage? {
        let width: Double = Double(image.width), height: Double = Double(image.height)
        return image.cropping(to: CGRect(x: part.x * width, y: part.y * height, width: part.width * width, height: part.height * height).integral)
    }

    /// La page lue par morceaux agrandis qui se recouvrent. Chaque texte vient du morceau où tombe son milieu.
    private static func closer(_ image: CGImage, columns: Int, scale: Double) async -> [OCRTextLine]? {
        let whole: Double = Double(image.width), step: Double = whole / Double(columns)
        var all: [OCRTextLine] = []
        for column in 0..<columns {
            let left: Double = max(0, (Double(column) - 0.2) * step).rounded(), right: Double = min(whole, (Double(column) + 1.2) * step).rounded()
            guard let piece = image.cropping(to: CGRect(x: left, y: 0, width: right - left, height: Double(image.height))),
                  let large = enlarged(piece, scale), let lines = try? await ScheduleOCR.recognizeLines(in: large) else { return nil }
            for line in lines {
                let moved: OCRTextLine = OCRTextLine(text: line.text, minX: (left + line.minX * (right - left)) / whole, minY: line.minY,
                                                     width: line.width * (right - left) / whole, height: line.height, confidence: line.confidence)
                if min(columns - 1, max(0, Int(moved.midX * Double(columns)))) == column { all.append(moved) }
            }
        }
        return all
    }

    private static func enlarged(_ image: CGImage, _ scale: Double) -> CGImage? {
        let width: Int = Int((Double(image.width) * scale).rounded()), height: Int = Int((Double(image.height) * scale).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
