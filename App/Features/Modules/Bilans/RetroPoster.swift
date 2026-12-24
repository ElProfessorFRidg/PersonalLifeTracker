import SwiftUI
import UIKit

/// La police des rétros : celle de l'iPhone, ronde et épaisse. Une ligne ne se coupe jamais au milieu d'un mot, elle rapetisse.
enum RetroType {
    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .black) -> UIFont {
        let plain: UIFont = UIFont.systemFont(ofSize: size, weight: weight)
        return plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? plain
    }

    static func measure(_ text: String, _ font: UIFont) -> CGFloat {
        return (text as NSString).size(withAttributes: [.font: font]).width
    }

    /// La plus grande taille qui tient dans la largeur : la ligne entière, ou seulement le mot le plus long pour un titre.
    static func fitted(_ text: String, width: CGFloat, maximum: CGFloat, byWord: Bool = false) -> CGFloat {
        let parts: [String] = byWord ? text.split(separator: " ").map { String($0) } : [text]
        let widest: CGFloat = parts.map { measure($0, font(maximum)) }.max() ?? 0
        return widest > width && widest > 0 ? maximum * width / widest : maximum
    }
}

/// L'image à garder et à partager, au format d'une story. Se dessine hors de l'écran.
enum RetroPoster {
    static let size: CGSize = CGSize(width: 1080, height: 1920)
    /// Le même plan que l'écran d'un iPhone, agrandi.
    static let width: Double = 390

    static func image(_ jar: RetroJar) -> UIImage {
        let zoom: CGFloat = size.width / CGFloat(width)
        let height: Double = Double(size.height / zoom)
        let lines: Int = (jar.facts.count + 1) / 2
        let base: Double = height - 34 - Double(lines) * 62
        let stage: RetroStage = RetroStage.settled(RetroPlan.scene(.jar(jar.stacks), in: RetroZone(width: width, top: 34, bottom: base - 24, floor: height)))
        let look: RetroLook = .jar
        let format: UIGraphicsImageRendererFormat = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { (renderer: UIGraphicsImageRendererContext) in
            let brush: RetroImageBrush = RetroImageBrush(context: renderer.cgContext)
            brush.fill(Path(CGRect(origin: .zero, size: size)), look.background, 1)
            renderer.cgContext.scaleBy(x: zoom, y: zoom)
            RetroPaint.draw(stage, look: look, jar: jar, top: 0, with: brush)
            for (i, fact) in jar.facts.enumerated() {
                let x: Double = 40 + Double(i % 2) * 165
                let y: Double = base + Double(i / 2) * 62
                let value: Double = Double(RetroType.fitted(fact.value, width: 150, maximum: 26))
                brush.write(fact.title, at: CGPoint(x: x, y: y + 9), size: 14, isStrong: false, isLeading: true, look.ink, 0.8, angle: 0)
                brush.write(fact.value, at: CGPoint(x: x, y: y + 34), size: value, isStrong: true, isLeading: true, look.ink, 1, angle: 0)
            }
        }
    }
}
