import SwiftUI
import UIKit

/// La police des rétros : celle de l'iPhone, large et épaisse. Une ligne ne se coupe jamais au milieu d'un mot, elle rapetisse.
enum RetroType {
    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .heavy, width: UIFont.Width = .expanded) -> UIFont {
        return UIFont.systemFont(ofSize: size, weight: weight, width: width)
    }

    static func measure(_ text: String, _ font: UIFont, kern: CGFloat = 0) -> CGFloat {
        return (text as NSString).size(withAttributes: [.font: font, .kern: kern]).width
    }

    /// La plus grande taille qui tient dans la largeur : la ligne entière, ou seulement le mot le plus long pour un titre.
    static func fitted(_ text: String, width: CGFloat, maximum: CGFloat, byWord: Bool = false) -> CGFloat {
        let parts: [String] = byWord ? text.split(separator: " ").map { String($0) } : [text]
        let widest: CGFloat = parts.map { measure($0, font(maximum)) }.max() ?? 0
        return widest > width && widest > 0 ? maximum * width / widest : maximum
    }
}

/// Le ticket à garder et l'image à partager. Se dessine hors de l'écran.
struct RetroTicketImages: Sendable {
    let ticket: UIImage
    let poster: UIImage

    init(_ ticket: RetroTicket) {
        let drawn: UIImage = RetroTicketArt.ticket(ticket)
        self.ticket = drawn
        poster = RetroTicketArt.poster(drawn, pulse: ticket.pulse)
    }
}

private enum RetroTicketArt {
    static let size: CGSize = CGSize(width: 1000, height: 1900)
    private static let ink: UInt32 = 0x0C4A35
    private static let paper: UInt32 = 0xECF8E2
    /// La ligne à détacher, avec une encoche de chaque côté.
    private static let cut: CGFloat = 1378

    private static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> UIColor { return tint(RetroLook.rgb(hex), alpha) }

    private static func tint(_ c: SIMD3<Float>, _ alpha: CGFloat) -> UIColor {
        return UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: alpha)
    }

    private static func render(_ size: CGSize, isOpaque: Bool, _ draw: (CGContext) -> Void) -> UIImage {
        let format: UIGraphicsImageRendererFormat = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = isOpaque
        return UIGraphicsImageRenderer(size: size, format: format).image { (context: UIGraphicsImageRendererContext) in draw(context.cgContext) }
    }

    /// `y` : la ligne de base, comme sur une feuille.
    private static func write(_ text: String, x: CGFloat, y: CGFloat, font: UIFont, kern: CGFloat, color: UIColor) {
        (text as NSString).draw(at: CGPoint(x: x, y: y - font.ascender), withAttributes: [.font: font, .kern: kern, .foregroundColor: color])
    }

    private static func fitted(_ text: String, _ maximum: CGFloat, _ weight: UIFont.Weight, _ width: UIFont.Width, _ room: CGFloat, kern: CGFloat) -> UIFont {
        let font: UIFont = RetroType.font(maximum, weight, width: width)
        let measured: CGFloat = RetroType.measure(text, font, kern: kern)
        return measured > room ? RetroType.font(maximum * room / measured, weight, width: width) : font
    }

    private static func strokes(_ plate: RetroPlate, in c: CGContext, width: CGFloat, steps: Int, alpha: CGFloat) {
        c.setLineWidth(CGFloat(plate.lineWidth))
        c.setLineJoin(.round)
        for group in 0..<RetroArtMath.groups where !plate.shapes[group].isHidden {
            c.setStrokeColor(tint(plate.colors[group], alpha).cgColor)
            c.addPath(RetroStillCanvas.path(plate, group: group, width: width, steps: steps))
            c.strokePath()
        }
    }

    static func ticket(_ ticket: RetroTicket) -> UIImage {
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let pulse: [Float] = RetroArtMath.scaled(ticket.pulse)
        return render(size, isOpaque: false) { (c: CGContext) in
            let edge: UIBezierPath = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: 34)
            c.addPath(edge.cgPath)
            c.clip()
            c.setFillColor(color(paper).cgColor)
            c.fill(CGRect(x: 0, y: 0, width: w, height: h))

            // Fond de sécurité : des lignes ondulées, plus fort quand la période a été chargée.
            c.setStrokeColor(color(0x0C6E48, 0.34).cgColor)
            c.setLineWidth(1.5)
            for i in 0..<104 {
                let u: CGFloat = CGFloat(i) / 103
                for y in stride(from: CGFloat(0), through: h, by: 10) {
                    let m: CGFloat = y / h * 11
                    let slot: Int = min(10, Int(m))
                    let q: CGFloat = m - CGFloat(slot)
                    let level: CGFloat = CGFloat(pulse[slot]) + CGFloat(pulse[slot + 1] - pulse[slot]) * q * q * (3 - 2 * q)
                    let x: CGFloat = u * w * 1.16 - 80 + (20 + 46 * level) * sin(y * 0.0062 + u * 7) + 20 * sin(y * 0.0137 - u * 5)
                    if y == 0 { c.move(to: CGPoint(x: x, y: y)) } else { c.addLine(to: CGPoint(x: x, y: y)) }
                }
                c.strokePath()
            }

            // Rosace : les jours travaillés, puis les sessions.
            let center: CGPoint = CGPoint(x: 584, y: 878)
            let radius: Float = 420
            let days: Float = Float(max(12, min(34, 10 + ticket.days / 7)))
            let sessions: Float = Float(max(9, min(26, Int((Double(ticket.sessions).squareRoot() * 1.7).rounded()))))
            c.setFillColor(color(paper).cgColor)
            c.fillEllipse(in: CGRect(x: center.x - 414, y: center.y - 414, width: 828, height: 828))
            let x: Float = Float(center.x)
            let y: Float = Float(center.y)
            let rings: [RetroShape] = [RetroShape(x, y, radius * 0.62, radius, days, -2, 0, 0), RetroShape(x, y, radius * 0.3, radius * 0.7, sessions, 1, 0, 0),
                                       RetroShape(x, y, radius * 0.05, radius * 0.34, 9, 1, 0, 0), RetroShape.hidden, RetroShape.hidden]
            let tints: [UInt32] = [0xFF4F2E, 0x1B36F5, 0xD6126C, ink, ink]
            strokes(RetroPlate(shapes: rings, data: pulse, zone: SIMD4<Float>(repeating: 0), lineWidth: 1.55, colors: tints.map { RetroLook.rgb($0) },
                               background: RetroLook.rgb(paper)), in: c, width: w, steps: 1100, alpha: 0.92)

            // Bande : la période et les heures, répétées.
            c.setFillColor(color(ink).cgColor)
            c.fill(CGRect(x: 96, y: 0, width: 50, height: h))
            c.saveGState()
            c.clip(to: CGRect(x: 96, y: 0, width: 50, height: h))
            c.translateBy(x: 112, y: 24)
            c.rotate(by: .pi / 2)
            let small: UIFont = RetroType.font(24, .bold, width: .standard)
            let motto: String = "\(ticket.edge)   \(ticket.value)"
            let step: CGFloat = max(200, RetroType.measure(motto, small, kern: 1) + 44)
            for place in stride(from: CGFloat(0), to: h, by: step) { write(motto, x: place, y: 0, font: small, kern: 1, color: color(0xB8F09A)) }
            c.restoreGState()

            // Les heures, en grand.
            let main: UIFont = fitted(ticket.value, 230, .black, .expanded, 750, kern: -6)
            let base: CGFloat = 116 + main.capHeight
            write(ticket.value, x: 192, y: base, font: main, kern: -6, color: color(ink))
            write(ticket.caption, x: 200, y: base + 74, font: fitted(ticket.caption, 46, .semibold, .standard, 740, kern: -0.5), kern: -0.5, color: color(ink))

            for (i, fact) in ticket.facts.enumerated() {
                let top: CGFloat = 1450 + CGFloat(i) * 100
                write(fact.title, x: 200, y: top, font: RetroType.font(32, .medium, width: .standard), kern: 0, color: color(ink, 0.8))
                write(fact.value, x: 200, y: top + 50, font: fitted(fact.value, 52, .bold, .standard, 500, kern: -1), kern: -1, color: color(ink))
            }

            // La période, en grand sur la tranche.
            c.saveGState()
            let side: UIFont = fitted(ticket.edge, 190, .black, .expanded, 400, kern: -5)
            c.translateBy(x: w - 52, y: h - 66)
            c.rotate(by: -.pi / 2)
            write(ticket.edge, x: 0, y: 0, font: side, kern: -5, color: color(ink))
            c.restoreGState()
            write(ticket.serial, x: 200, y: h - 34, font: RetroType.font(24, .semibold, width: .standard), kern: 1.5, color: color(ink))

            // À détacher.
            c.setStrokeColor(color(ink, 0.7).cgColor)
            c.setLineWidth(4)
            c.setLineDash(phase: 0, lengths: [6, 16])
            c.setLineCap(.round)
            c.move(to: CGPoint(x: 178, y: cut))
            c.addLine(to: CGPoint(x: w - 48, y: cut))
            c.strokePath()
            c.setBlendMode(.clear)
            for x in [CGFloat(0), w] { c.fillEllipse(in: CGRect(x: x - 34, y: cut - 34, width: 68, height: 68)) }
        }
    }

    /// 1080 par 1920, le format d'une story.
    static func poster(_ ticket: UIImage, pulse: [Double]) -> UIImage {
        let page: CGSize = CGSize(width: 1080, height: 1920)
        let zoom: CGFloat = 2.6
        let look: RetroLook = .ticket
        return render(page, isOpaque: true) { (c: CGContext) in
            c.setFillColor(color(look.background).cgColor)
            c.fill(CGRect(origin: .zero, size: page))
            let small: CGSize = CGSize(width: page.width / zoom, height: page.height / zoom)
            c.saveGState()
            c.scaleBy(x: zoom, y: zoom)
            strokes(RetroArtMath.plate(.ticket, look: look, width: small.width, height: small.height, top: 0, bottom: small.height, pulse: pulse),
                    in: c, width: small.width, steps: 640, alpha: 1)
            c.restoreGState()
            c.setShadow(offset: CGSize(width: 0, height: 24), blur: 60, color: UIColor.black.withAlphaComponent(0.35).cgColor)
            let width: CGFloat = 850
            let height: CGFloat = width * size.height / size.width
            ticket.draw(in: CGRect(x: (page.width - width) / 2, y: (page.height - height) / 2, width: width, height: height))
        }
    }
}
