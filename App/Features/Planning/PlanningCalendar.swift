import SwiftUI

/// Une case : le numéro, puis les heures dans un bloc. Plein = fait, contour = prévu, pointillé = à confirmer, barré = absent.
struct PlanningCellView: View {
    @Environment(\.palette) private var palette
    let cell: PlanningDayCell
    /// Horaire habituel, proposé en gris sur un jour libre.
    var ghost: [String] = []
    /// Heures choisies dans l'ajout.
    var picked: [String]? = nil

    private var calendar: Calendar { return PlanningSupport.calendar }

    var body: some View {
        VStack(spacing: 2) {
            number
            mark
            Spacer(minLength: 0)
        }
        .padding(.top, 3)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, minHeight: 58)
        .overlay(alignment: .bottom) {
            if cell.isBreak { Rectangle().fill(palette.chartStudy).frame(height: 2) }
        }
        .contentShape(Rectangle())
    }

    private var number: some View {
        let isFaint: Bool = cell.isOutside || (cell.isPast && cell.state == .empty)
        return HStack(spacing: 2) {
            Text("\(calendar.component(.day, from: cell.day))")
                .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(cell.isToday ? palette.accentOn : (isFaint ? palette.textSecondary : palette.textPrimary))
                .frame(minWidth: 24, minHeight: 20)
                .background { if cell.isToday { Capsule().fill(palette.accent) } }
            if cell.isConflict {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(palette.warning)
            } else if cell.hasClass && !cell.isOutside {
                Circle().fill(palette.chartStudy).frame(width: 5, height: 5)
            }
        }
    }

    @ViewBuilder
    private var mark: some View {
        if let picked = picked {
            block(picked, text: palette.accentOn, fill: palette.accent)
        } else if cell.state != .empty {
            stateBlock(PlanningRows.cellLines(cell.hours, calendar: calendar))
        } else if !ghost.isEmpty {
            block(ghost, text: palette.textSecondary, fill: Color.clear)
        } else if cell.isHoliday {
            Text("férié")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder
    private func stateBlock(_ lines: [String]) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 8, style: .continuous)
        switch cell.state {
        case .empty:
            EmptyView()
        case .done:
            block(lines, text: palette.accentOn, fill: palette.chartWork)
        case .planned:
            block(lines, text: palette.work, fill: Color.clear)
                .overlay { shape.strokeBorder(cell.isConflict ? palette.warning : palette.work, lineWidth: 1.5) }
        case .waiting:
            block(lines, text: palette.warning, fill: Color.clear)
                .overlay { shape.strokeBorder(palette.warning, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
        case .away:
            block(lines, text: palette.textSecondary, fill: palette.fill, isStruck: true)
        }
    }

    private func block(_ lines: [String], text: Color, fill: Color, isStruck: Bool = false) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { (item: (offset: Int, element: String)) in
                Text(item.element).strikethrough(isStruck)
            }
        }
        .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(text)
        .padding(.vertical, 2)
        .padding(.horizontal, 2)
        .frame(maxWidth: 46)
        .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Les lettres des jours, du lundi au dimanche.
struct PlanningWeekdayHeader: View {
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(["L", "M", "M", "J", "V", "S", "D"].enumerated()), id: \.offset) { (item: (offset: Int, element: String)) in
                Text(item.element)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Le mois entier. Toucher un jour l'ouvre, glisser change de mois comme les flèches, un appui long attrape un jour prévu pour le poser ailleurs.
struct PlanningMonthView: View {
    @Environment(\.palette) private var palette
    let weeks: [[PlanningDayCell]]
    let open: (Date) -> Void
    let step: (Int) -> Void
    /// Pose le taf du premier jour sur le second. Faux : rien n'a bougé.
    var move: (Date, Date) -> Bool = { (_: Date, _: Date) in false }
    /// L'espace où la case touchée grandit jusqu'à devenir le jour.
    let zoom: Namespace.ID
    /// Jour survolé en portant un créneau, puis jour où il vient de se poser.
    @State private var hovered: Date? = nil
    @State private var landed: Int = 0

    var body: some View {
        let cells: [PlanningDayCell] = weeks.flatMap { $0 }
        let hasCarried: Bool = cells.contains(where: { $0.isCarried })
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            PlanningWeekdayHeader()
            ForEach(Array(weeks.enumerated()), id: \.offset) { (row: (offset: Int, element: [PlanningDayCell])) in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(row.element) { (cell: PlanningDayCell) in
                        Button(action: { open(cell.day) }) { PlanningCellView(cell: cell) }
                            .buttonStyle(.pltTap)
                            .pltZoomSource(PlanningMonthView.zoomID(cell.day), in: zoom)
                            .background {
                                if hovered == cell.day {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.workSoft)
                                }
                            }
                            .modifier(PlanningCarry(cell: cell, text: name(cell)))
                            .modifier(PlanningLanding(isOn: hasCarried && !cell.isPast, drop: { (item: String) -> Bool in
                                hovered = nil
                                guard let from = cells.first(where: { $0.isCarried && item == name($0) }), move(from.day, cell.day) else { return false }
                                landed += 1
                                return true
                            }, hover: { (isOver: Bool) in
                                if isOver { hovered = cell.day } else if hovered == cell.day { hovered = nil }
                            }))
                            .accessibilityLabel(PlanningRows.spoken(cell, calendar: PlanningSupport.calendar))
                    }
                }
            }
            legend(hasClass: cells.contains(where: { $0.hasClass && !$0.isOutside }), hasBreak: cells.contains(where: { $0.isBreak }))
        }
        .pltPeriodSwipe(move: step)
        .sensoryFeedback(.selection, trigger: hovered) { (_: Date?, new: Date?) in new != nil }
        .sensoryFeedback(.success, trigger: landed)
    }

    static func zoomID(_ day: Date) -> String {
        return "jour-\(Int(PlanningSupport.calendar.startOfDay(for: day).timeIntervalSince1970))"
    }

    /// Ce qui voyage avec le doigt : le jour et ses heures, lisible aussi dans une autre app.
    private func name(_ cell: PlanningDayCell) -> String {
        return PlanningRows.spoken(cell, calendar: PlanningSupport.calendar)
    }

    @ViewBuilder
    private func legend(hasClass: Bool, hasBreak: Bool) -> some View {
        if hasClass || hasBreak {
            HStack(spacing: Theme.Spacing.m) {
                if hasClass {
                    HStack(spacing: Theme.Spacing.xs) {
                        Circle().fill(palette.chartStudy).frame(width: 5, height: 5)
                        Text("Cours")
                    }
                }
                if hasBreak {
                    HStack(spacing: Theme.Spacing.xs) {
                        Rectangle().fill(palette.chartStudy).frame(width: 14, height: 2)
                        Text("Vacances")
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(palette.textSecondary)
            .accessibilityHidden(true)
        }
    }
}

extension PlanningDayCell {
    /// Un jour de taf à venir se déplace ; ce qui est fait ou en attente reste à sa place.
    var isCarried: Bool { return state == .planned && !isPast }
}

private struct PlanningCarry: ViewModifier {
    let cell: PlanningDayCell
    let text: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if cell.isCarried {
            content.draggable(text) { PlanningCellView(cell: cell).frame(width: 56, height: 62) }
        } else {
            content
        }
    }
}

/// Un jour passé ne reçoit rien : il n'écoute pas, et le mois s'ouvre plus vite.
private struct PlanningLanding: ViewModifier {
    let isOn: Bool
    let drop: (String) -> Bool
    let hover: (Bool) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn {
            content.dropDestination(for: String.self) { (items: [String], _: CGPoint) -> Bool in
                return items.first.map(drop) ?? false
            } isTargeted: { (isOver: Bool) in hover(isOver) }
        } else {
            content
        }
    }
}

/// La semaine qui se remplit : fait en plein, à confirmer et prévu en hachures, le vide est ce qui reste à placer.
struct PlanningWeekBar: View {
    @Environment(\.palette) private var palette
    let summary: PlanningWeekSummary
    let contract: Int

    var body: some View {
        // Au-delà du contrat, la barre entière vaut les heures de la semaine : le trait marque le contrat.
        let total: Double = Double(max(contract, summary.workMinutes, 1))
        return GeometryReader { proxy in
            let width: CGFloat = proxy.size.width
            HStack(spacing: 0) {
                palette.chartWork.frame(width: width * CGFloat(Double(summary.doneMinutes) / total))
                stripes(palette.warning).frame(width: width * CGFloat(Double(summary.waitingMinutes) / total))
                stripes(palette.chartWork).frame(width: width * CGFloat(Double(summary.upcomingMinutes) / total))
                Spacer(minLength: 0)
            }
            .overlay(alignment: .leading) {
                if summary.workMinutes > contract {
                    palette.textPrimary.frame(width: 2).offset(x: width * CGFloat(Double(contract) / total) - 1)
                }
            }
        }
        .frame(height: 8)
        .background(palette.fill)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    private func stripes(_ color: Color) -> some View {
        color.opacity(0.28).overlay {
            Canvas { (context: inout GraphicsContext, size: CGSize) in
                var path: Path = Path()
                var x: CGFloat = -size.height
                while x < size.width {
                    path.move(to: CGPoint(x: x, y: size.height))
                    path.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += 6
                }
                context.stroke(path, with: .color(color), lineWidth: 2)
            }
        }
        .clipped()
    }
}
