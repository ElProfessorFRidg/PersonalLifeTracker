import SwiftUI

/// Ta ville du mois sur l'écran d'accueil.
struct WidgetCityFace: View {
    enum Size {
        case small
        case medium
        case large
    }

    let title: String
    let blocks: [CityBlock]
    let size: Size

    /// « Décembre ».
    static func title(_ date: Date, calendar: Calendar) -> String {
        let name: String = Formatting.formatter("LLLL", calendar: calendar).string(from: date)
        return name.prefix(1).uppercased() + String(name.dropFirst())
    }

    private static let ink: Color = Color(hex: 0xFFF6E3)

    var body: some View {
        Group {
            switch size {
            case .small:
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                    // La ville a ses propres bords vides : elle peut mordre sur la marge.
                    town.padding(.horizontal, -10)
                }
            case .medium:
                HStack(spacing: Theme.Spacing.s) {
                    legend.frame(width: 104, alignment: .leading)
                    town
                }
            case .large:
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    legend
                    town
                }
            }
        }
        .fontDesign(.rounded)
        .foregroundStyle(WidgetCityFace.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ta ville, \(title), \(hours.joined(separator: ", "))")
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(size == .large ? .title2.weight(.heavy) : .headline.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.7)
            if size == .large {
                Text(hours.joined(separator: ", ")).font(.subheadline.weight(.semibold)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
            } else {
                ForEach(hours, id: \.self) { (line: String) in
                    Text(line).font(.caption.weight(.semibold)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
    }

    private var hours: [String] {
        let work: Int = blocks.reduce(0) { $0 + $1.work }
        let study: Int = blocks.reduce(0) { $0 + $1.study }
        let lines: [String?] = [work > 0 ? "\(Formatting.duration(minutes: work)) de taf" : nil, study > 0 ? "\(Formatting.duration(minutes: study)) de cours" : nil]
        return lines.compactMap { $0 }
    }

    /// La plus grande ville qui tient, posée en bas.
    private var town: some View {
        GeometryReader { (proxy: GeometryProxy) in
            let width: Double = min(Double(proxy.size.width), Double(proxy.size.height) / CityMap.aspect)
            let map: CityMap = CityMap(width: max(1, width), blocks: blocks)
            ZStack {
                CityDrawing(palette: Theme.dark, plot: Color.white.opacity(0.16), growth: 1, blocks: blocks, map: map, selected: nil)
                if let site = blocks.first(where: { $0.isRunning }) { CityCrane(palette: Theme.dark, site: site, map: map, turn: 0.6) }
            }
            .frame(width: CGFloat(map.width), height: CGFloat(map.width * CityMap.aspect))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}
