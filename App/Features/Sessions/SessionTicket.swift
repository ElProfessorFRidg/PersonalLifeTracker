import SwiftUI

extension ShiftTicket {
    /// Le ticket d'une session, avec le net si la Paie est active et le taux connu.
    static func make(_ session: SessionFact, facts: AppFacts, isPayActive: Bool, now: Date, calendar: Calendar) -> ShiftTicket? {
        guard isPrintable(session, calendar: calendar), let end = session.end else { return nil }
        var cents: Int? = nil
        if isPayActive {
            let job: ArgentJob = ArgentJob.at(session.placeID, on: session.start, facts: facts, now: now, calendar: calendar)
            if job.hasRate {
                cents = SessionPayRules.netCents(sessionID: session.id, chosenStart: session.chosenStart, chosenEnd: session.chosenEnd, job: job,
                                                 config: ArgentConfig.load(facts: facts, job: job), base: facts.base, now: now, calendar: calendar)
            }
        }
        // La semaine telle qu'elle était en sortant du taf.
        var then: AppFacts = facts
        then.sessions = facts.sessions.filter { $0.start <= session.start }
        let week: AccueilWeek = AccueilRules.week(facts: then, confirmed: [], now: end, calendar: calendar)
        let next: Date? = facts.shifts
            .filter { $0.activity == .work && $0.start > end && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
            .map { $0.start }.min()
        return ShiftTicket(session: session, facts: facts, netCents: cents,
                           week: week.quotaMinutes.map { (done: week.doneMinutes, quota: $0) }, next: next, calendar: calendar)
    }
}

/// Le papier du ticket. Toujours clair, comme un vrai, dans tous les thèmes.
struct ShiftTicketPaper: View {
    static let ink: Color = Color(hex: 0x1B1B1F)
    static let faded: Color = Color(hex: 0x5C5A54)
    static let paper: Color = Color(hex: 0xFBF8EF)
    static let red: Color = Color(hex: 0xB3261E)

    @Environment(\.dynamicTypeSize) private var typeSize
    let ticket: ShiftTicket
    /// « ≈ 28,44 € », déjà masqué si tu caches tes montants.
    let money: String?
    /// De 0 à 1 : le tampon tombe.
    var stamped: Double = 1

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(ticket.place.uppercased()).font(.system(.headline, design: .monospaced).weight(.bold))
                Text(ticket.day).font(.system(.footnote, design: .monospaced)).foregroundStyle(ShiftTicketPaper.faded)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            rule
            // Le tampon tombe entre les libellés et les heures. En grand texte, il n'y a plus de place : il a sa ligne.
            if typeSize > .xLarge { stamp }
            VStack(spacing: 10) {
                ForEach(ticket.times, id: \.label) { (line: ShiftTicket.Line) in row(line.label, line.value) }
            }
            .overlay { if typeSize <= .xLarge { stamp } }
            rule
            row("Taf", ticket.worked, isStrong: true)
            if let money = money { row("Net estimé", money) }
            if let week = ticket.week { row("Semaine", week) }
            rule
            Barcode(text: ticket.code)
                .frame(height: 44)
                .padding(.horizontal, 6)
                .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(ticket.goodbye).font(.system(.subheadline, design: .monospaced).weight(.semibold))
                Text("N° \(ticket.number)").font(.system(.caption, design: .monospaced)).foregroundStyle(ShiftTicketPaper.faded)
            }
            .multilineTextAlignment(.center)
        }
        .foregroundStyle(ShiftTicketPaper.ink)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 26)
        .background { TicketEdge().fill(ShiftTicketPaper.paper) }
        .accessibilityElement(children: .combine)
    }

    private var rule: some View {
        PLTDashedLine()
            .stroke(ShiftTicketPaper.faded.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private func row(_ label: String, _ value: String, isStrong: Bool = false) -> some View {
        let font: Font = .system(isStrong ? .title3 : .subheadline, design: .monospaced).weight(isStrong ? .bold : .medium)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                Spacer(minLength: 8)
                Text(DonneesText.glued(value))
            }
            .lineLimit(1)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                Text(DonneesText.glued(value))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(font)
    }

    @ViewBuilder
    private var stamp: some View {
        if let word = ticket.stamp {
            Text(word.uppercased())
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .tracking(1.5)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(lineWidth: 2.5) }
                .foregroundStyle(ShiftTicketPaper.red)
                .rotationEffect(.degrees(-9))
                .scaleEffect(2.2 - 1.2 * stamped)
                .opacity(stamped * 0.85)
        }
    }

    /// Un vrai Code 39 : un téléphone le lit.
    private struct Barcode: View {
        let text: String

        var body: some View {
            Canvas { (context: inout GraphicsContext, size: CGSize) in
                let bars: [Double] = Code39.bars(text)
                let total: Double = bars.reduce(0, +)
                guard total > 0 else { return }
                let unit: Double = Double(size.width) / total
                var x: Double = 0
                for (index, width) in bars.enumerated() {
                    if index % 2 == 0 {
                        context.fill(Path(CGRect(x: x * unit, y: 0, width: width * unit, height: Double(size.height))), with: .color(ShiftTicketPaper.ink))
                    }
                    x += width
                }
            }
        }
    }
}

/// Le bas du ticket, coupé par les dents de l'imprimante.
private struct TicketEdge: Shape {
    func path(in rect: CGRect) -> Path {
        let tooth: CGFloat = 7
        let count: Int = max(1, Int((rect.width / (tooth * 2)).rounded()))
        let step: CGFloat = rect.width / CGFloat(count)
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - tooth))
        for index in 0..<count {
            let right: CGFloat = rect.maxX - CGFloat(index) * step
            path.addLine(to: CGPoint(x: right - step / 2, y: rect.maxY))
            path.addLine(to: CGPoint(x: right - step, y: rect.maxY - tooth))
        }
        path.closeSubpath()
        return path
    }
}

/// Le ticket sort de sa fente ligne par ligne, puis le tampon tombe.
struct ShiftTicketPrinter: View {
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.palette) private var palette
    let ticket: ShiftTicket
    let money: String?
    /// Déjà imprimé une fois : il est posé là, sans rejouer.
    var isPrinted: Bool = false
    var onPrinted: () -> Void = {}

    private static let steps: Int = 15
    @State private var step: Int = 0
    @State private var stamped: Double = 0

    var body: some View {
        let isStill: Bool = isPrinted || systemReducesMotion || reducesAnimations
        let shown: Double = isStill ? 1 : Double(step) / Double(ShiftTicketPrinter.steps)
        return VStack(spacing: -4) {
            Capsule()
                .fill(palette.fill)
                .frame(height: 8)
                .padding(.horizontal, -10)
                .accessibilityHidden(true)
            ShiftTicketPaper(ticket: ticket, money: money, stamped: isStill ? 1 : stamped)
                .visualEffect { (content: EmptyVisualEffect, proxy: GeometryProxy) in content.offset(y: -(1 - shown) * proxy.size.height) }
                // Le tampon et l'ombre débordent de côté ; en haut, la fente cache ce qui n'est pas sorti.
                .mask { Rectangle().padding(.horizontal, -40).padding(.bottom, -40) }
        }
        .frame(maxWidth: 300)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.5), trigger: step)
        .sensoryFeedback(.impact(weight: .heavy), trigger: stamped) { (_: Double, new: Double) in new == 1 && ticket.stamp != nil }
        .task(id: ticket.id) {
            if isStill {
                onPrinted()
                return
            }
            // L'écran finit d'arriver, puis l'imprimante part.
            try? await Task.sleep(for: .milliseconds(350))
            for next in 1...ShiftTicketPrinter.steps {
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: 0.07)) { step = next }
                try? await Task.sleep(for: .milliseconds(next % 5 == 0 ? 150 : 85))
            }
            if Task.isCancelled { return }
            withAnimation(.spring(duration: 0.28, bounce: 0.35)) { stamped = 1 }
            onPrinted()
        }
    }
}

extension ShiftTicket {
    @MainActor
    func image(money: String?) -> Image? {
        let renderer = ImageRenderer(content: ShiftTicketPaper(ticket: self, money: money).frame(width: 300).padding(28).background(Color(hex: 0x1E6B4C)))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// Sur l'Accueil, juste après le taf. « Détacher » le range pour de bon.
struct ShiftTicketCard: View {
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let ticket: ShiftTicket
    let money: String?
    let session: WorkSession?
    let onTear: () -> Void

    @AppStorage("plt.ticket.printed") private var printed: String = ""
    @State private var falls: Bool = false
    @State private var image: Image? = nil

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            Group {
                if let session = session {
                    NavigationLink { SessionDetailView(session: session) } label: { printer }
                        .buttonStyle(.pltTap)
                        .accessibilityHint("Voir la session")
                } else {
                    printer
                }
            }
            .rotationEffect(.degrees(falls ? 9 : 0), anchor: .topLeading)
            .offset(y: falls ? 420 : 0)
            .opacity(falls ? 0 : 1)
            HStack(spacing: Theme.Spacing.s) {
                if let image = image {
                    ShareLink(item: image, preview: SharePreview(ticket.goodbye, image: image)) { Text("Partager") }
                }
                Button("Détacher") { tear() }
            }
            .buttonStyle(.pltText)
            .opacity(falls ? 0 : 1)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: falls)
        .task(id: ticket) { image = ticket.image(money: money) }
    }

    private var printer: some View {
        ShiftTicketPrinter(ticket: ticket, money: money, isPrinted: printed == ticket.id.uuidString, onPrinted: { printed = ticket.id.uuidString })
    }

    private func tear() {
        if systemReducesMotion || reducesAnimations {
            onTear()
            return
        }
        withAnimation(.easeIn(duration: 0.45)) { falls = true } completion: {
            withAnimation(.smooth(duration: 0.3)) { onTear() }
        }
    }
}

/// Le ticket d'une session passée, depuis son détail.
struct ShiftTicketSheet: View {
    @Environment(\.dismiss) private var dismiss
    let ticket: ShiftTicket
    let money: String?
    @State private var image: Image? = nil

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Ticket") {
                ShiftTicketPrinter(ticket: ticket, money: money)
                    .padding(.vertical, Theme.Spacing.m)
                if let image = image {
                    ShareLink(item: image, preview: SharePreview(ticket.day, image: image)) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.pltPrimary)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
        }
        .task { image = ticket.image(money: money) }
    }
}
