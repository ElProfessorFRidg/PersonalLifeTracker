import SwiftUI

/// Un bloc de la grille de semaine.
struct WeekBlock: Identifiable, Equatable {
    let id: UUID
    /// 0 = premier jour affiché.
    let day: Int
    let startHour: Double
    let endHour: Double
    let tone: PLTTone
    var isPlanned: Bool = false
    var isConflict: Bool = false
    /// Passé, rien de noté : contour en pointillé.
    var isMissed: Bool = false
    /// Écrits dans le bloc quand il est assez grand : « 14:00 », « 18:00 ».
    var startText: String = ""
    var endText: String = ""
    /// Lu par VoiceOver : « Taf, lundi, 14:00 à 17:00 ».
    let label: String
}

/// Une colonne de la grille.
struct WeekColumn: Identifiable, Equatable {
    let id: Int
    let letter: String
    let number: String
    var isToday: Bool = false
    let label: String
}

/// Placement des blocs, sans SwiftUI.
enum WeekGridMath {
    /// Heures affichées : de 8 h à 20 h au moins, élargies aux blocs, à l'heure ronde.
    static func hours(for blocks: [WeekBlock]) -> ClosedRange<Int> {
        let first: Double = blocks.map { $0.startHour }.min() ?? 8
        let last: Double = blocks.map { $0.endHour }.max() ?? 20
        return max(0, min(8, Int(first.rounded(.down))))...min(24, max(20, Int(last.rounded(.up))))
    }

    /// Heure ronde touchée, `position` en heures depuis le haut de la grille.
    static func hour(at position: Double, in hours: ClosedRange<Int>) -> Int {
        return min(max(hours.lowerBound, hours.lowerBound + Int(position.rounded(.down))), min(23, hours.upperBound - 1))
    }

    /// Colonne de chaque bloc quand plusieurs se chevauchent : (rang, nombre de rangs du groupe).
    static func lanes(_ blocks: [WeekBlock]) -> [UUID: (lane: Int, count: Int)] {
        var result: [UUID: (lane: Int, count: Int)] = [:]
        for (_, dayBlocks) in Dictionary(grouping: blocks, by: { $0.day }) {
            let sorted: [WeekBlock] = dayBlocks.sorted { ($0.startHour, $0.endHour) < ($1.startHour, $1.endHour) }
            var group: [(id: UUID, lane: Int)] = []
            var laneEnds: [Double] = []
            var groupEnd: Double = -1
            for block in sorted {
                if block.startHour >= groupEnd {
                    for item in group { result[item.id] = (item.lane, laneEnds.count) }
                    group = []
                    laneEnds = []
                }
                let lane: Int = laneEnds.firstIndex(where: { $0 <= block.startHour }) ?? laneEnds.count
                if lane == laneEnds.count { laneEnds.append(block.endHour) } else { laneEnds[lane] = block.endHour }
                group.append((id: block.id, lane: lane))
                groupEnd = max(groupEnd, block.endHour)
            }
            for item in group { result[item.id] = (item.lane, laneEnds.count) }
        }
        return result
    }
}

/// La semaine en grille : une colonne par jour, un bloc arrondi par créneau. Toucher un jour, sa colonne ou un bloc choisit ce jour.
/// Toucher un trou du jour choisi donne l'heure touchée.
struct PLTWeekGrid: View {
    @Environment(\.palette) private var palette
    let columns: [WeekColumn]
    let blocks: [WeekBlock]
    var selectedDay: Int?
    var hourHeight: CGFloat = 27
    let onSelectDay: (Int) -> Void
    /// Jour et heure ronde touchés dans un trou du jour déjà choisi.
    var onSelectHour: ((Int, Int) -> Void)? = nil

    private let gutter: CGFloat = 26

    var body: some View {
        let hours: ClosedRange<Int> = WeekGridMath.hours(for: blocks)
        let height: CGFloat = CGFloat(hours.upperBound - hours.lowerBound) * hourHeight
        return VStack(spacing: Theme.Spacing.s) {
            header
            ZStack(alignment: .topLeading) {
                lines(hours: hours)
                GeometryReader { proxy in
                    let width: CGFloat = max(1, (proxy.size.width - gutter) / CGFloat(max(columns.count, 1)))
                    let lanes: [UUID: (lane: Int, count: Int)] = WeekGridMath.lanes(blocks)
                    ForEach(columns) { (column: WeekColumn) in
                        columnView(column, width: width, height: height, hours: hours)
                    }
                    ForEach(blocks) { (block: WeekBlock) in
                        blockView(block, lane: lanes[block.id] ?? (0, 1), width: width, firstHour: hours.lowerBound)
                    }
                }
            }
            .frame(height: height)
            .padding(.vertical, Theme.Spacing.s)
        }
        .padding(.horizontal, Theme.Spacing.s + Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.s)
        .modifier(PLTGroupBackground(color: palette.surface))
    }

    private var header: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter, height: 1)
            ForEach(columns) { (column: WeekColumn) in
                Button(action: { onSelectDay(column.id) }) {
                    VStack(spacing: 2) {
                        Text(column.letter)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                        Text(column.number)
                            .font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
                            .foregroundStyle(column.isToday ? palette.accentOn : palette.textPrimary)
                            .frame(width: 32, height: 32)
                            .background(column.isToday ? palette.accent : (selectedDay == column.id ? palette.accentSoft : Color.clear), in: Circle())
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(column.label)
                .accessibilityAddTraits(selectedDay == column.id ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    private func lines(hours: ClosedRange<Int>) -> some View {
        let marks: [Int] = hours.filter { $0 % 2 == 0 }
        return ForEach(marks, id: \.self) { (hour: Int) in
            HStack(spacing: Theme.Spacing.xs) {
                Text("\(hour)")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .frame(width: gutter - Theme.Spacing.xs, alignment: .leading)
                Rectangle().fill(palette.separator).frame(height: 1)
            }
            .frame(height: 14)
            .offset(y: CGFloat(hour - hours.lowerBound) * hourHeight - 7)
        }
        .accessibilityHidden(true)
    }

    /// Le vide d'un jour. VoiceOver passe par le numéro du jour et le bouton Créneau.
    private func columnView(_ column: WeekColumn, width: CGFloat, height: CGFloat, hours: ClosedRange<Int>) -> some View {
        let isSelected: Bool = selectedDay == column.id
        return RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(isSelected ? palette.fill.opacity(0.5) : Color.clear)
            .contentShape(Rectangle())
            .onTapGesture { (point: CGPoint) in
                if isSelected, let onSelectHour = onSelectHour {
                    onSelectHour(column.id, WeekGridMath.hour(at: Double(point.y / hourHeight), in: hours))
                } else {
                    onSelectDay(column.id)
                }
            }
            .frame(width: width, height: height)
            .offset(x: gutter + CGFloat(column.id) * width)
            .accessibilityHidden(true)
    }

    /// Début en haut, fin en bas. Un bloc fait porte sa coche.
    private func hours(_ block: WeekBlock, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            if height >= 22 { Text(block.startText) }
            Spacer(minLength: 0)
            if height >= 62 && !block.isPlanned { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
            Spacer(minLength: 0)
            if height >= 44 { Text(block.endText) }
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(block.isPlanned ? palette.textPrimary : palette.accentOn)
        .padding(.vertical, 4)
        .padding(.horizontal, 2)
        .accessibilityHidden(true)
    }

    private func blockView(_ block: WeekBlock, lane: (lane: Int, count: Int), width: CGFloat, firstHour: Int) -> some View {
        let count: CGFloat = CGFloat(max(lane.count, 1))
        let slot: CGFloat = (width - 4) / count
        let x: CGFloat = gutter + CGFloat(block.day) * width + 2 + CGFloat(lane.lane) * slot
        let y: CGFloat = CGFloat(block.startHour - Double(firstHour)) * hourHeight + 1
        let height: CGFloat = max(10, CGFloat(block.endHour - block.startHour) * hourHeight - 2)
        let radius: CGFloat = min(12, height / 2, slot / 2)
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let color: Color = block.tone.chart(palette)
        let stroke: StrokeStyle = StrokeStyle(lineWidth: block.isConflict ? 2.5 : (block.isPlanned ? 1.5 : 0), dash: block.isMissed ? [4, 3] : [])
        return Button(action: { onSelectDay(block.day) }) {
            shape
                .fill(color.opacity(block.isMissed ? 0.12 : (block.isPlanned ? 0.38 : 1)))
                .overlay { shape.strokeBorder(block.isConflict ? palette.warning : color, style: stroke) }
                .overlay { if lane.count == 1 { hours(block, height: height) } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .frame(width: max(6, slot - 1), height: height)
        .offset(x: x, y: y)
        .accessibilityLabel(block.label)
    }
}
