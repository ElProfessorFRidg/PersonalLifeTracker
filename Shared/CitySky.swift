import SwiftUI

/// Le ciel de la ville : bleu le jour, orangé au lever et au coucher, étoilé la nuit.
struct CitySky: View {
    /// Des étoiles toujours au même endroit.
    private static let stars: [(x: Double, y: Double)] = [(0.1, 0.09), (0.24, 0.3), (0.42, 0.06), (0.57, 0.33), (0.71, 0.11), (0.84, 0.27), (0.93, 0.07), (0.05, 0.36)]

    let hour: Int

    /// Les heures où le ciel change.
    static let turns: [Int] = [6, 9, 18, 21]

    private var isNight: Bool { return hour < 6 || hour >= 21 }
    private var isDay: Bool { return hour >= 9 && hour < 18 }

    private var colors: [Color] {
        if isNight { return [Color(hex: 0x0D1030), Color(hex: 0x2B2560), Color(hex: 0x4A3A78)] }
        if isDay { return [Color(hex: 0x245C97), Color(hex: 0x3B7FB8), Color(hex: 0x6FAFCF)] }
        return [Color(hex: 0x241B4B), Color(hex: 0x5B3A78), Color(hex: 0xC46A6E)]
    }

    var body: some View {
        LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            .overlay {
                if !isDay {
                    Canvas { (context: inout GraphicsContext, size: CGSize) in
                        for star in CitySky.stars {
                            let spot: CGRect = CGRect(x: Double(size.width) * star.x, y: Double(size.height) * star.y, width: 2.5, height: 2.5)
                            context.fill(Path(ellipseIn: spot), with: .color(Color.white.opacity(0.8)))
                        }
                    }
                }
            }
    }
}
