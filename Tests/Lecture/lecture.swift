import AppKit
import Foundation
import Vision

// Essai de lecture sur Mac : la même image préparée de plusieurs façons, ce que Vision en lit, et en combien de temps.
// swift lecture.swift <image> <dossier de sortie>

struct Line: Codable { let text: String; let minX: Double; let minY: Double; let width: Double; let height: Double; let confidence: Double }

func load(_ path: String) -> CGImage {
    let data = NSData(contentsOfFile: path)!
    let source = CGImageSourceCreateWithData(data, nil)!
    return CGImageSourceCreateImageAtIndex(source, 0, nil)!
}

func draw(_ image: CGImage, _ part: CGRect, _ factor: Double) -> CGImage {
    let piece = image.cropping(to: part)!
    let width = Int((part.width * factor).rounded()), height = Int((part.height * factor).rounded())
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(piece, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

func read(_ image: CGImage, corrected: Bool = false) -> [Line] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = corrected
    request.recognitionLanguages = ["fr-FR"]
    try! VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    return (request.results ?? []).compactMap { one in
        guard let top = one.topCandidates(1).first else { return nil }
        let box = one.boundingBox
        return Line(text: top.string, minX: box.minX, minY: 1 - box.maxY, width: box.width, height: box.height, confidence: Double(top.confidence))
    }
}

let image = load(CommandLine.arguments[1])
let folder = CommandLine.arguments[2]
let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
let page = CGRect(x: 20, y: 882, width: 1138, height: 806)

func save(_ name: String, _ body: () -> [Line]) {
    let start = Date()
    let lines = body()
    print("\(name) | \(lines.count) lignes | \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
    try! JSONEncoder().encode(lines).write(to: URL(fileURLWithPath: "\(folder)/\(name).json"))
}

/// Des morceaux qui se recouvrent, chacun agrandi, rangés dans les coordonnées de `area`. Une ligne coupée par un bord est laissée au morceau voisin.
func tiles(_ area: CGRect, _ columns: Int, _ rows: Int, _ factor: Double) -> [Line] {
    var all: [Line] = []
    let w = area.width / Double(columns), h = area.height / Double(rows), px = w * 0.2, py = h * 0.12
    for r in 0..<rows {
        for c in 0..<columns {
            let part = CGRect(x: area.minX + Double(c) * w - px, y: area.minY + Double(r) * h - py, width: w + 2 * px, height: h + 2 * py).intersection(area).integral
            for l in read(draw(image, part, factor)) {
                let line = Line(text: l.text, minX: (part.minX - area.minX + l.minX * part.width) / area.width, minY: (part.minY - area.minY + l.minY * part.height) / area.height,
                                width: l.width * part.width / area.width, height: l.height * part.height / area.height, confidence: l.confidence)
                let x = (line.minX + line.width / 2) * Double(columns), y = (line.minY + line.height / 2) * Double(rows)
                if Int(x) == c && Int(y) == r { all.append(line) }
            }
        }
    }
    return all
}

save("a-comme-aujourdhui") { read(draw(image, full, 1)) }
save("b-page-x1") { read(draw(image, page, 1)) }
for factor in [1.5, 2, 2.5, 3, 4] { save("c-page-x\(factor)") { read(draw(image, page, factor)) } }
save("d-page-x3-corrige") { read(draw(image, page, 3), corrected: true) }
for (c, r) in [(2, 1), (2, 2), (3, 2)] { for factor in [2.0, 3, 4] { save("e-\(c)x\(r)-x\(factor)") { tiles(page, c, r, factor) } } }
