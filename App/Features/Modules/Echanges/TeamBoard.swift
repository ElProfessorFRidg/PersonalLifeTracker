import SwiftUI

/// Le tableau d'une journée : une ligne d'heures par personne, la tienne en vert.
struct TeamBoard: View {
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .subheadline) private var side: CGFloat = 36
    @ScaledMetric(relativeTo: .caption) private var letter: CGFloat = 7.4
    let day: TeamDay
    let now: Date

    private static let calendar: Calendar = Calendar.current

    var body: some View {
        PLTGrow { (growth: Double) in
            VStack(spacing: Theme.Spacing.s) {
                ForEach(day.rows) { (row: TeamDay.Row) in line(row, growth: growth) }
                axis
            }
        }
    }

    private func line(_ row: TeamDay.Row, growth: Double) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            TeamFace(name: row.name, isMe: row.isMe, side: min(side, 52))
            GeometryReader { (proxy: GeometryProxy) in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.fill).frame(height: 6)
                    ForEach(Array(row.slots.enumerated()), id: \.offset) { (_: Int, slot: EchTeamSlot) in
                        if isTight(slot, width: proxy.size.width) { sideLabel(slot, width: proxy.size.width) }
                        bar(slot, row: row, width: proxy.size.width, growth: growth)
                    }
                    if let mark = nowShare {
                        Rectangle().fill(palette.danger).frame(width: 2).offset(x: proxy.size.width * CGFloat(mark))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: min(side, 52))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.slots.map { HorText.span($0.start, $0.end) }.joined(separator: ", "))")
    }

    private func bar(_ slot: EchTeamSlot, row: TeamDay.Row, width: CGFloat, growth: Double) -> some View {
        let from: CGFloat = width * CGFloat(day.share(slot.start))
        let length: CGFloat = width * CGFloat(day.share(slot.end)) - from
        let color: Color = row.isMe ? palette.chartWork : TeamFace.color(row.name)
        return RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(color)
            .overlay(alignment: .leading) {
                // Mesuré sur la barre finie : le texte ne change pas pendant qu'elle pousse.
                ViewThatFits(in: .horizontal) {
                    Text(HorText.span(slot.start, slot.end))
                    if !isTight(slot, width: width) { Text(TeamDay.shortSpan(slot.start, slot.end, calendar: TeamBoard.calendar)) }
                    Color.clear
                }
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(row.isMe ? palette.accentOn : TeamFace.ink)
                .lineLimit(1)
                .frame(width: max(8, length - 8))
                .padding(.horizontal, 4)
            }
            .frame(width: max(8, length * CGFloat(growth)), height: min(side, 52) - 8)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .offset(x: from)
    }

    /// Une barre trop courte pour ses heures : elles se lisent juste à côté.
    private func isTight(_ slot: EchTeamSlot, width: CGFloat) -> Bool {
        let length: CGFloat = width * CGFloat(day.share(slot.end) - day.share(slot.start))
        return CGFloat(TeamDay.shortSpan(slot.start, slot.end, calendar: TeamBoard.calendar).count) * letter + 8 > length
    }

    private func sideLabel(_ slot: EchTeamSlot, width: CGFloat) -> some View {
        let from: CGFloat = width * CGFloat(day.share(slot.start))
        let to: CGFloat = width * CGFloat(day.share(slot.end))
        let isBefore: Bool = from > width - to
        return Text(TeamDay.shortSpan(slot.start, slot.end, calendar: TeamBoard.calendar))
            .font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(palette.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .background(palette.surface)
            .frame(width: max(0, isBefore ? from : width - to), alignment: isBefore ? .trailing : .leading)
            .offset(x: isBefore ? 0 : to)
    }

    private var nowShare: Double? {
        return now > day.from && now < day.to ? day.share(now) : nil
    }

    private var axis: some View {
        HStack {
            Text(Formatting.clock(day.from, calendar: TeamBoard.calendar))
            Spacer(minLength: 0)
            Text(Formatting.clock(day.to, calendar: TeamBoard.calendar))
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(palette.textSecondary)
        .padding(.leading, min(side, 52) + Theme.Spacing.s)
        .accessibilityHidden(true)
    }
}

/// Les initiales sur une pastille, toujours de la même couleur pour la même personne.
struct TeamFace: View {
    @Environment(\.palette) private var palette
    let name: String
    let isMe: Bool
    let side: CGFloat

    static let ink: Color = Color(hex: 0x1D2230)
    private static let tones: [UInt32] = [0xF59A8B, 0x7CC4EE, 0xC7A8F0, 0xF1C27B, 0x74D3C0, 0xE9A6CF]

    var body: some View {
        Circle()
            .fill(isMe ? palette.chartWork : TeamFace.color(name))
            .overlay {
                Text(TeamFace.initials(name))
                    .font(.system(size: side * 0.38, weight: .heavy, design: .rounded))
                    .foregroundStyle(isMe ? palette.accentOn : TeamFace.ink)
            }
            .frame(width: side, height: side)
    }

    static func color(_ name: String) -> Color {
        let sum: Int = name.lowercased().unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 9973 }
        return Color(hex: tones[sum % tones.count])
    }

    /// « Karim B. » donne KB, « Zoé » donne Z.
    static func initials(_ name: String) -> String {
        return name.split(separator: " ").prefix(2).compactMap { $0.first.map { String($0).uppercased() } }.joined()
    }
}

/// Les jours où l'équipe est connue, puis le tableau du jour choisi.
struct TeamDays: View {
    @Environment(\.palette) private var palette
    let team: [EchMember]
    let mine: [ShiftFact]
    @State private var chosen: Date? = nil

    var body: some View {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        let days: [Date] = TeamDay.days(team: team, from: now, calendar: calendar)
        let first: Date? = days.first { (day: Date) -> Bool in mine.contains { calendar.isDate($0.start, inSameDayAs: day) } } ?? days.first
        let picked: Date? = chosen.flatMap { days.contains($0) ? $0 : nil } ?? first
        if let picked = picked, let day = TeamDay(team: team, mine: mine, on: picked, calendar: calendar) {
            PLTCard {
                if days.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Theme.Spacing.s) {
                            ForEach(days, id: \.self) { (one: Date) in
                                DOPill(title: Homeworks.dueText(one, now: now, calendar: calendar), isOn: one == picked) { chosen = one }
                            }
                        }
                    }
                    .scrollClipDisabled()
                    .pltKeepsSwipe()
                }
                TeamBoard(day: day, now: now).id(picked)
                ForEach(day.relay(calendar: calendar), id: \.self) { (line: String) in
                    Text(line).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textPrimary)
                }
            }
        }
    }
}
