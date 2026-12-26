import CoreImage.CIFilterBuiltins
import SwiftUI

/// Le code d'une carte sur du blanc, prêt pour la caisse. Blanc même en sombre : un lecteur ne lit pas l'inverse.
struct WalletCodePlate: View {
    let card: WalletCard

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            code
            Text(WalletCards.spaced(card.code))
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundStyle(Color.black)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
        }
        .padding(.vertical, Theme.Spacing.l)
        .padding(.horizontal, Theme.Spacing.s)
        .frame(maxWidth: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Code de la carte \(card.name), \(card.code)")
    }

    @ViewBuilder
    private var code: some View {
        if let widths = Barcodes.widths(card.code, kind: card.kind) {
            Stripes(widths: widths).frame(height: 130)
        } else if let image = WalletCodePlate.image(card.code, kind: card.kind) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: card.kind.isSquare ? 230 : 320, maxHeight: 230)
        }
    }

    /// Des traits d'un nombre entier de pixels : un bord flou se lit mal.
    private struct Stripes: View {
        @Environment(\.displayScale) private var scale
        let widths: [Int]

        var body: some View {
            Canvas { (context: inout GraphicsContext, size: CGSize) in
                let total: CGFloat = CGFloat(widths.reduce(0, +))
                // Dix largeurs de blanc de chaque côté, demandées par les lecteurs.
                let room: CGFloat = size.width * scale / (total + 20)
                let unit: CGFloat = max(1, room.rounded(.down)) / scale
                let start: CGFloat = (size.width - total * unit) / 2
                var x: CGFloat = (start * scale).rounded() / scale
                for (index, width) in widths.enumerated() {
                    let length: CGFloat = CGFloat(width) * unit
                    if index % 2 == 0 { context.fill(Path(CGRect(x: x, y: 0, width: length, height: size.height)), with: .color(.black)) }
                    x += length
                }
            }
        }
    }

    private static let drawer: CIContext = CIContext()

    static func image(_ code: String, kind: CardCodeKind) -> UIImage? {
        let message: Data = Data(code.utf8)
        let output: CIImage?
        switch kind {
        case .qr:
            let filter = CIFilter.qrCodeGenerator()
            filter.message = message
            filter.correctionLevel = "M"
            output = filter.outputImage
        case .aztec:
            let filter = CIFilter.aztecCodeGenerator()
            filter.message = message
            output = filter.outputImage
        case .pdf417:
            let filter = CIFilter.pdf417BarcodeGenerator()
            filter.message = message
            output = filter.outputImage
        default:
            output = nil
        }
        guard let drawn = output, let image = drawer.createCGImage(drawn, from: drawn.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
