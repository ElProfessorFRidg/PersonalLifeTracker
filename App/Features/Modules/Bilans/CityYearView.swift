import SwiftUI

/// L'année en douze quartiers. Un toucher ouvre le mois.
struct CityYearView: View {
    @Environment(\.palette) private var palette
    let districts: [CityDistrict]
    let open: (Date) -> Void

    var body: some View {
        PLTGrow { (growth: Double) in
            CityYearGrid(districts: districts, palette: palette, ink: palette.textPrimary, faded: palette.textSecondary, growth: growth, open: open)
        }
        // Trois quartiers par ligne : plus gros, les noms seraient coupés.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// La même grille à l'écran et sur l'image envoyée.
struct CityYearGrid: View, Animatable {
    let districts: [CityDistrict]
    let palette: Palette
    let ink: Color
    let faded: Color
    var plot: Color? = nil
    var columns: Int = 3
    var showsHours: Bool = true
    var growth: Double
    var open: ((Date) -> Void)? = nil

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    var body: some View {
        Grid(horizontalSpacing: Theme.Spacing.s, verticalSpacing: Theme.Spacing.m) {
            ForEach(0..<(12 / columns), id: \.self) { (row: Int) in
                GridRow {
                    ForEach(districts.dropFirst(row * columns).prefix(columns)) { (one: CityDistrict) in
                        if let open {
                            Button { open(one.month) } label: { district(one).contentShape(Rectangle()) }.buttonStyle(.pltTap)
                        } else {
                            district(one)
                        }
                    }
                }
            }
        }
    }

    /// Janvier se bâtit d'abord, décembre en dernier.
    private func share(_ one: CityDistrict) -> Double {
        let index: Double = Double(districts.firstIndex(of: one) ?? 0)
        return min(1, max(0, growth * 1.8 - index / 11 * 0.8))
    }

    private func district(_ one: CityDistrict) -> some View {
        let total: Int = one.work + one.study
        return VStack(spacing: 0) {
            GeometryReader { (proxy: GeometryProxy) in
                CityDrawing(palette: palette, plot: plot, growth: share(one), blocks: one.blocks, map: CityMap(width: Double(proxy.size.width), blocks: one.blocks), selected: nil)
            }
            .aspectRatio(CGFloat(1 / CityMap.aspect), contentMode: .fit)
            Text(DonneesText.capitalized(DonneesText.months[Calendar.current.component(.month, from: one.month) - 1]))
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundStyle(total > 0 ? ink : faded)
            if showsHours {
                Text(total > 0 ? Formatting.duration(minutes: total) : " ")
                    .font(.system(.caption2, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(faded)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DonneesText.months[Calendar.current.component(.month, from: one.month) - 1]), \(total > 0 ? Formatting.duration(minutes: total) : "rien")")
    }
}

/// L'année à envoyer, sous un ciel de nuit.
struct CityYearPoster: View {
    static let size: CGSize = CGSize(width: 360, height: 560)
    private static let ink: Color = Color(hex: 0xFFF6E3)

    let title: String
    let districts: [CityDistrict]

    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.system(size: 44, weight: .heavy, design: .rounded))
            Text(CityPoster.hours(work: districts.reduce(0) { $0 + $1.work }, study: districts.reduce(0) { $0 + $1.study }))
                .font(.system(size: 17, weight: .semibold, design: .rounded)).opacity(0.85)
            Spacer(minLength: 0)
            CityYearGrid(districts: districts, palette: Theme.dark, ink: CityYearPoster.ink, faded: CityYearPoster.ink.opacity(0.75), plot: Color.white.opacity(0.14), growth: 1)
        }
        .foregroundStyle(CityYearPoster.ink)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .frame(width: CityYearPoster.size.width, height: CityYearPoster.size.height)
        .background { CitySky(hour: 23) }
        .environment(\.dynamicTypeSize, .large)
    }
}
