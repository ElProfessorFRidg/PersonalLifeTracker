import UIKit

extension PixelGrid {
    /// Copie réduite d'une image, première ligne en haut, comme les positions de texte.
    init?(_ image: CGImage, maxSide: Int = 1800) {
        let longest: Int = max(image.width, image.height)
        if longest == 0 { return nil }
        let factor: Double = min(1, Double(maxSide) / Double(longest))
        let width: Int = max(2, Int(Double(image.width) * factor))
        let height: Int = max(2, Int(Double(image.height) * factor))
        var rgba: [UInt8] = [UInt8](repeating: 255, count: width * height * 4)
        let isDrawn: Bool = rgba.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        if !isDrawn { return nil }
        var rgb: [UInt8] = []
        rgb.reserveCapacity(width * height * 3)
        for i in stride(from: 0, to: rgba.count, by: 4) {
            rgb.append(rgba[i])
            rgb.append(rgba[i + 1])
            rgb.append(rgba[i + 2])
        }
        self.init(width: width, height: height, rgb: rgb)
    }
}

/// Photo ou capture d'un emploi du temps, lue sur l'iPhone. Rien ne part sur le réseau.
enum TimetablePhotoService {
    static func read(_ image: UIImage) async -> [TimetablePhotoCourse] {
        guard let picture = ScheduleOCR.normalizedImage(image),
              let lines = try? await ScheduleOCR.recognizeLines(in: picture) else { return [] }
        return await Task.detached(priority: .userInitiated) {
            TimetablePhotoReader.read(lines: lines, pixels: PixelGrid(picture))
        }.value
    }
}

/// Ce que la photo est : une fiche de paie ou un contrat.
enum WorkPaper {
    case payslip(PayslipReading)
    case contract(ContractReading)
}

/// Fiche de paie ou contrat, en photo ou en PDF, lu sur l'iPhone.
enum PayslipPhotoService {
    static func read(_ images: [UIImage]) async -> PayslipReading {
        return PayslipReader.read(await lines(images))
    }

    static func readContract(_ images: [UIImage]) async -> ContractReading {
        return ContractReader.read(await lines(images), calendar: Calendar.current)
    }

    static func readPaper(_ images: [UIImage]) async -> WorkPaper {
        let found: [OCRTextLine] = await lines(images)
        let slip: PayslipReading = PayslipReader.read(found)
        let contract: ContractReading = ContractReader.read(found, calendar: Calendar.current)
        if slip.isPayslip { return .payslip(slip) }
        return contract.isContract || (contract.hasValues && slip.hourlyRate == nil) ? .contract(contract) : .payslip(slip)
    }

    private static func lines(_ images: [UIImage]) async -> [OCRTextLine] {
        var lines: [OCRTextLine] = []
        for (page, image) in images.enumerated() {
            guard let picture = ScheduleOCR.normalizedImage(image),
                  let found = try? await ScheduleOCR.recognizeLines(in: picture) else { continue }
            // Les pages se suivent de haut en bas.
            lines += found.map {
                OCRTextLine(text: $0.text, minX: $0.minX, minY: $0.minY + Double(page), width: $0.width, height: $0.height, confidence: $0.confidence)
            }
        }
        return lines
    }
}
