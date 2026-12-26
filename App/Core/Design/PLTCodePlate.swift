import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Un code à scanner sur sa plaque blanche : les points sortent du centre. Toujours sombre sur clair, pour l'appareil photo.
struct PLTCodePlate: View {
    @State private var dots: [[Bool]] = []
    let text: String
    let summary: String

    var body: some View {
        PLTGrow { (growth: Double) in
            CodeDots(dots: dots, growth: growth).fill(Color(red: 0.07, green: 0.08, blue: 0.12), style: FillStyle(eoFill: true))
        }
        // La plaque arrive vide, le code pousse dedans.
        .id(dots.count)
        .aspectRatio(1, contentMode: .fit)
        .padding(Theme.Spacing.m)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .onChange(of: text, initial: true) { (_: String, value: String) in dots = PLTCodePlate.read(value) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityAddTraits(.isImage)
    }

    /// Le code en cases, sans sa marge.
    static func read(_ text: String) -> [[Bool]] {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage, let drawn = CIContext().createCGImage(image, from: image.extent) else { return [] }
        let width: Int = drawn.width
        let height: Int = drawn.height
        var pixels: [UInt8] = [UInt8](repeating: 255, count: width * height)
        let isDrawn: Bool = pixels.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(drawn, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return [] }
        let rows: [[Bool]] = (0..<height).map { (y: Int) -> [Bool] in (0..<width).map { pixels[y * width + $0] < 128 } }
        let used: [Int] = rows.indices.filter { rows[$0].contains(true) }
        guard let top = used.first, let bottom = used.last else { return [] }
        let size: Int = bottom - top + 1
        let left: Int = rows[top].firstIndex(of: true) ?? 0
        guard left + size <= width else { return [] }
        return rows[top...bottom].map { Array($0[left..<(left + size)]) }
    }
}

struct CodeDots: Shape {
    let dots: [[Bool]]
    var growth: Double

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        let count: Int = dots.count
        guard count > 14 else { return path }
        let unit: CGFloat = min(rect.width, rect.height) / CGFloat(count)
        let middle: Double = Double(count - 1) / 2
        for y in dots.indices {
            for x in dots[y].indices where dots[y][x] && !isEye(x, y, count) {
                let far: Double = max(abs(Double(x) - middle), abs(Double(y) - middle)) / middle
                let size: CGFloat = unit * 0.96 * CGFloat(min(1, max(0, growth * 2 - far)))
                if size <= 0 { continue }
                let center: CGPoint = CGPoint(x: rect.minX + (CGFloat(x) + 0.5) * unit, y: rect.minY + (CGFloat(y) + 0.5) * unit)
                path.addRoundedRect(in: CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size),
                                    cornerSize: CGSize(width: size * 0.32, height: size * 0.32))
            }
        }
        for corner in [(0, 0), (count - 7, 0), (0, count - 7)] {
            let frame: CGRect = CGRect(x: rect.minX + CGFloat(corner.0) * unit, y: rect.minY + CGFloat(corner.1) * unit, width: 7 * unit, height: 7 * unit)
            eye(frame, unit: unit, into: &path)
        }
        return path
    }

    /// Les trois repères : un anneau et son centre, d'une pièce.
    private func eye(_ frame: CGRect, unit: CGFloat, into path: inout Path) {
        for (inset, radius) in [(CGFloat(0), CGFloat(2)), (1, 1.4), (2, 0.9)] {
            path.addRoundedRect(in: frame.insetBy(dx: inset * unit, dy: inset * unit), cornerSize: CGSize(width: radius * unit, height: radius * unit))
        }
    }

    private func isEye(_ x: Int, _ y: Int, _ count: Int) -> Bool {
        return (x < 7 && y < 7) || (x >= count - 7 && y < 7) || (x < 7 && y >= count - 7)
    }
}
