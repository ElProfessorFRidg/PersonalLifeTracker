import SwiftUI

/// Le tableau d'une journée : chacun avec son nom, ses heures et sa barre, la tienne en vert.
struct TeamBoard: View {
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .subheadline) private var side: CGFloat = 36
    let day: TeamDay
    /// Nil : toutes les personnes du jour.
    var rows: [TeamDay.Row]? = nil
    let now: Date

    private static let calendar: Calendar = Calendar.current

    var body: some View {
        PLTGrow { (growth: Double) in
            VStack(spacing: Theme.Spacing.m) {
                ForEach(rows ?? day.rows) { (row: TeamDay.Row) in line(row, growth: growth) }
                axis
            }
        }
    }

    private func line(_ row: TeamDay.Row, growth: Double) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            TeamFace(name: row.name, isMe: row.isMe, side: min(side, 52))
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                // Côte à côte si tout tient, sinon les heures sous le nom : jamais un nom coupé.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                        name(row).lineLimit(1)
                        Spacer(minLength: Theme.Spacing.s)
                        hours(row).lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        name(row)
                        hours(row)
                    }
                }
                GeometryReader { (proxy: GeometryProxy) in
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.fill)
                        ForEach(Array(row.slots.enumerated()), id: \.offset) { (_: Int, slot: EchTeamSlot) in
                            bar(slot, row: row, width: proxy.size.width, growth: growth)
                        }
                        if let mark = nowShare {
                            Rectangle().fill(palette.danger).frame(width: 2).offset(x: proxy.size.width * CGFloat(mark))
                        }
                    }
                }
                .frame(height: 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(TeamBoard.hoursText(row))")
    }

    private func name(_ row: TeamDay.Row) -> some View {
        Text(row.name).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textPrimary)
    }

    private func hours(_ row: TeamDay.Row) -> some View {
        Text(TeamBoard.hoursText(row)).font(.subheadline.monospacedDigit()).foregroundStyle(palette.textSecondary)
    }

    private static func hoursText(_ row: TeamDay.Row) -> String {
        return row.slots.map { HorText.span($0.start, $0.end) }.joined(separator: ", ")
    }

    /// Pleine si vous vous croisez, pâle sinon.
    private func bar(_ slot: EchTeamSlot, row: TeamDay.Row, width: CGFloat, growth: Double) -> some View {
        let from: CGFloat = width * CGFloat(day.share(slot.start))
        let length: CGFloat = width * CGFloat(day.share(slot.end)) - from
        let isNear: Bool = row.isMe || day.isWithYou(row) || !day.rows.contains { $0.isMe }
        return Capsule()
            .fill(row.isMe ? palette.chartWork : TeamFace.color(row.name))
            .opacity(isNear ? 1 : 0.4)
            .frame(width: max(8, length * CGFloat(growth)))
            .offset(x: from)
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
                TeamDayNotes(team: team, date: picked, day: day)
            }
        }
    }
}

/// Sous le tableau : la relève, puis qui n'est pas prévu et qui n'a pas pu être lu.
private struct TeamDayNotes: View {
    @Environment(\.palette) private var palette
    let team: [EchMember]
    let date: Date
    let day: TeamDay?

    var body: some View {
        let calendar: Calendar = Calendar.current
        let unread: [String] = EchTeamRules.unread(team, on: date, calendar: calendar)
        let off: [String] = EchTeamRules.free(team, on: date, calendar: calendar)
        ForEach(day?.relay(isSure: unread.isEmpty, calendar: calendar) ?? [], id: \.self) { (line: String) in
            Text(line).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textPrimary)
        }
        if !off.isEmpty { note("Pas prévus : \(off.joined(separator: ", "))") }
        if !unread.isEmpty { note("Horaire pas lu : \(unread.joined(separator: ", "))") }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(palette.textSecondary)
    }
}

/// L'équipe d'un jour, là où ce jour s'ouvre : le jour, un créneau, une session.
struct TeamDayCard: View {
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let team: [EchMember]
    let date: Date
    /// Tes heures de taf ce jour-là.
    let mine: [ShiftFact]
    /// Faux : ceux qui croisent tes heures d'abord, les autres d'un toucher.
    var showsEveryone: Bool = false
    /// Vrai : un jour à venir sans aucun horaire d'équipe propose de lire le planning.
    var offersImport: Bool = false
    @State private var isOpen: Bool = false

    var body: some View {
        let calendar: Calendar = Calendar.current
        let day: TeamDay? = TeamDay(team: team, mine: mine, on: date, calendar: calendar)
        let hasNames: Bool = !EchTeamRules.free(team, on: date, calendar: calendar).isEmpty || !EchTeamRules.unread(team, on: date, calendar: calendar).isEmpty
        if let day = day, day.hasMates {
            card { board(day) }
        } else if hasNames {
            card { TeamDayNotes(team: team, date: date, day: nil) }
        } else if offersImport, !team.isEmpty, mine.contains(where: { $0.end > Date() }) {
            PLTListGroup {
                NavigationLink { PlanningImportView(week: date) } label: {
                    PLTRow(symbol: "person.3.fill", tone: .neutral, title: "Horaires de l'équipe", value: "Ajouter", showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.pltRow)
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let inside: Content = content()
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Ton équipe")
            PLTCard { inside }
        }
    }

    @ViewBuilder
    private func board(_ day: TeamDay) -> some View {
        let shown: [TeamDay.Row] = showsEveryone || isOpen ? day.rows : day.together
        let hidden: Int = day.rows.count - shown.count
        TeamBoard(day: day, rows: shown, now: Date())
        if hidden > 0 {
            Button(hidden == 1 ? "Voir 1 autre personne" : "Voir les \(hidden) autres") {
                withAnimation(reducesAnimations || reducesMotion ? nil : Animation.spring(duration: 0.3)) { isOpen = true }
            }
            .buttonStyle(.pltText)
        }
        TeamDayNotes(team: team, date: date, day: day)
    }
}
