import SwiftUI
import UIKit

/// La police des rétros, une par univers, toujours prise dans l'iPhone. Une ligne ne se coupe jamais au milieu d'un mot, elle rapetisse.
enum RetroType {
    private static let hand: String = "ChalkboardSE-Bold"

    static func font(_ size: CGFloat, _ weight: UIFont.Weight, _ font: RetroFont) -> UIFont {
        let plain: UIFont = UIFont.systemFont(ofSize: size, weight: weight)
        func designed(_ design: UIFontDescriptor.SystemDesign) -> UIFont { return plain.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? plain }
        switch font {
        case .rounded: return designed(.rounded)
        case .plain: return plain
        case .serif: return designed(.serif)
        case .wide: return UIFont.systemFont(ofSize: size, weight: weight, width: .expanded)
        case .tight: return UIFont.systemFont(ofSize: size, weight: weight, width: .condensed)
        case .hand: return UIFont(name: hand, size: size) ?? plain
        }
    }

    /// La même pour SwiftUI, à une taille précise.
    static func sized(_ size: CGFloat, _ weight: Font.Weight, _ font: RetroFont) -> Font {
        switch font {
        case .rounded: return .system(size: size, weight: weight, design: .rounded)
        case .plain: return .system(size: size, weight: weight)
        case .serif: return .system(size: size, weight: weight, design: .serif)
        case .wide: return .system(size: size, weight: weight).width(.expanded)
        case .tight: return .system(size: size, weight: weight).width(.condensed)
        case .hand: return .custom(hand, fixedSize: size)
        }
    }

    /// Et à une taille de texte, qui suit le réglage de l'iPhone.
    static func styled(_ style: Font.TextStyle, _ weight: Font.Weight, _ font: RetroFont) -> Font {
        switch font {
        case .rounded: return .system(style, design: .rounded, weight: weight)
        case .plain: return .system(style, weight: weight)
        case .serif: return .system(style, design: .serif, weight: weight)
        case .wide: return .system(style, weight: weight).width(.expanded)
        case .tight: return .system(style, weight: weight).width(.condensed)
        case .hand: return .custom(hand, size: UIFont.preferredFont(forTextStyle: base(style), compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize, relativeTo: style)
        }
    }

    private static func base(_ style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .title3: return .title3
        case .subheadline: return .subheadline
        case .footnote: return .footnote
        default: return .body
        }
    }

    static func measure(_ text: String, _ font: UIFont) -> CGFloat {
        return (text as NSString).size(withAttributes: [.font: font]).width
    }

    /// Largeurs déjà mesurées : une liste de couvertures redemande les mêmes titres à chaque rendu.
    private static let widths: NSCache<NSString, NSNumber> = NSCache<NSString, NSNumber>()

    /// La plus grande taille qui tient dans la largeur : la ligne entière, ou seulement le mot le plus long pour un titre.
    static func fitted(_ text: String, width: CGFloat, maximum: CGFloat, font: RetroFont, byWord: Bool = false) -> CGFloat {
        let parts: [String] = byWord ? text.split(separator: " ").map { String($0) } : [text]
        let key: NSString = "\(font)|\(maximum)|\(byWord)|\(text)" as NSString
        let widest: CGFloat
        if let known = widths.object(forKey: key) {
            widest = CGFloat(known.doubleValue)
        } else {
            widest = parts.map { measure($0, RetroType.font(maximum, .black, font)) }.max() ?? 0
            widths.setObject(NSNumber(value: Double(widest)), forKey: key)
        }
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
        let stage: RetroStage = RetroStage.settled(RetroPlan.scene(.jar(jar.stacks), in: RetroZone(width: width, top: 34, bottom: base - 24, floor: height, screen: height), theme: jar.theme), theme: jar.theme)
        let look: RetroLook = jar.theme.jarLook
        let format: UIGraphicsImageRendererFormat = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { (renderer: UIGraphicsImageRendererContext) in
            let brush: RetroImageBrush = RetroImageBrush(context: renderer.cgContext, font: jar.theme.font)
            brush.fill(Path(CGRect(origin: .zero, size: size)), look.background, 1)
            renderer.cgContext.scaleBy(x: zoom, y: zoom)
            RetroPaint.draw(stage, look: look, jar: jar, top: 0, size: CGSize(width: width, height: height), with: brush)
            for (i, fact) in jar.facts.enumerated() {
                let x: Double = 40 + Double(i % 2) * 165
                let y: Double = base + Double(i / 2) * 62
                let value: Double = Double(RetroType.fitted(fact.value, width: 150, maximum: 26, font: jar.theme.font))
                brush.write(fact.title, at: CGPoint(x: x, y: y + 9), size: 14, isStrong: false, isLeading: true, look.ink, 0.8, angle: 0)
                brush.write(fact.value, at: CGPoint(x: x, y: y + 34), size: value, isStrong: true, isLeading: true, look.ink, 1, angle: 0)
            }
        }
    }
}
