import SwiftUI

/// Module job_perks : un coupon par droit, le message prêt, et un tampon une fois réglé.
struct JobPerksView: View {
    var body: some View {
        ArgentScreen(title: "T'as droit à quoi ?", needsRate: false, needsContract: true, hasAmounts: false) { (ctx: ArgentContext) in
            if let contract = ctx.job.contract { JobPerksBody(ctx: ctx, contract: contract) }
        }
    }
}

private struct JobPerksBody: View {
    @AppStorage("plt.age_rules.birth") private var birthStamp: Double = 0
    let ctx: ArgentContext
    let contract: ContractFact

    @State private var data: JobPerksData = JobPerksData.load()
    @State private var opened: JobPerkKind? = nil
    /// Trois mois de paie recalculés : gardés tant que rien ne change.
    @State private var keptNets: Memo<SlowKey, [Int]> = Memo()

    private var birth: Date? { return birthStamp == 0 ? nil : Date(timeIntervalSince1970: birthStamp) }

    private var nets: [Int] {
        if !ctx.job.hasRate { return [] }
        return keptNets(SlowKey(ctx.facts, now: ctx.now, every: 300, calendar: ctx.calendar)) {
            [-3, -2, -1].map { ctx.pay(FactPeriods.month(ctx.now, calendar: ctx.calendar, offset: $0)).netCents }
        }
    }

    var body: some View {
        let perks: [JobPerk] = JobPerks.list(contract: contract, facts: ctx.facts, birth: birth, nets: nets, now: ctx.now, calendar: ctx.calendar)
        let left: Int = perks.filter { $0.isOpen && !isDone($0) }.count
        // Ce qui se demande maintenant d'abord ; un coupon tamponné ne saute pas de place.
        let sorted: [JobPerk] = perks.filter { $0.isOpen } + perks.filter { !$0.isOpen }
        FonctionPage(title: "T'as droit à quoi ?", hero: {
            if perks.isEmpty {
                ToolHeadline("En stage, rien de tout ça")
            } else {
                ReponseHero(label: left > 0 ? "À voir maintenant" : "Pour l'instant", value: left > 0 ? DonneesText.plural(left, "coupon", "coupons") : "Tout est vu")
            }
        }, content: {
            ForEach(sorted) { (perk: JobPerk) in
                JobPerkCoupon(perk: perk, contract: contract, isDone: isDone(perk), isOpened: opened == perk.kind,
                              open: { opened = opened == perk.kind ? nil : perk.kind },
                              toggle: {
                                  data.toggle(perk.kind, contract: contract.id)
                                  opened = nil
                              })
            }
            if !perks.isEmpty { ArgentNote("Estimation, à vérifier") }
        })
        .pltAnimation(.snappy, value: opened)
        .sensoryFeedback(.impact(weight: .heavy), trigger: data.done.count) { (old: Int, new: Int) in new > old }
        .onChange(of: data) { (_: JobPerksData, value: JobPerksData) in value.save() }
    }

    private func isDone(_ perk: JobPerk) -> Bool { return data.isDone(perk.kind, contract: contract.id) }
}

/// Le talon à gauche, le droit à droite. Un toucher le déplie.
struct JobPerkCoupon: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("plt.work_messages.formal") private var isFormal: Bool = true
    @AppStorage(FirstName.key) private var firstName: String = ""
    @AppStorage(FirstName.planningKey) private var planningNames: String = ""
    let perk: JobPerk
    let contract: ContractFact
    let isDone: Bool
    let isOpened: Bool
    let open: () -> Void
    let toggle: () -> Void

    private static let stub: CGFloat = 60
    private var isLive: Bool { return perk.isOpen && !isDone }

    var body: some View {
        let shape: CouponShape = CouponShape(stub: JobPerkCoupon.stub)
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Button(action: open) { head }.buttonStyle(.pltTap)
            if isOpened { details }
        }
        .padding(.leading, JobPerkCoupon.stub + Theme.Spacing.m)
        .padding(.trailing, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) { talon }
        .background(palette.surfaceRaised)
        .clipShape(shape)
        .overlay(shape.stroke(palette.edge, lineWidth: 1))
    }

    private var talon: some View {
        ZStack(alignment: .trailing) {
            Rectangle().fill(isLive ? palette.workSoft : palette.fill)
            CouponPerforation()
                .stroke(palette.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .frame(width: 1.5)
                .padding(.vertical, 12)
        }
        .frame(width: JobPerkCoupon.stub)
        .overlay(alignment: .top) {
            Image(systemName: perk.kind.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(isLive ? palette.work : palette.textSecondary)
                .frame(height: 44)
                .padding(.top, Theme.Spacing.m)
        }
        .accessibilityHidden(true)
    }

    private var head: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.s))
        return layout {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(perk.kind.title).font(.subheadline).foregroundStyle(palette.textSecondary)
                Text(perk.value)
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .foregroundStyle(isLive ? palette.textPrimary : palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isDone {
                CouponStamp(word: perk.kind.stamp).transition(.couponStamp)
            } else {
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .rotationEffect(.degrees(isOpened ? 180 : 0))
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .pltAnimation(.spring(response: 0.3, dampingFraction: 0.55), value: isDone)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOpened ? "Déplié" : "Replié")
    }

    @ViewBuilder
    private var details: some View {
        Text(perk.detail)
            .font(.callout)
            .foregroundStyle(palette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
        if let progress = perk.progress, !isDone {
            PLTGauge(done: progress, target: 1, tone: .work, summary: "\(Int((progress * 100).rounded())) % du chemin")
        }
        if !isDone, let text = JobPerks.message(perk.kind, contract: contract, formal: isFormal, name: FirstName.shown(typed: firstName, planning: planningNames) ?? "", calendar: Calendar.current) {
            Text(text)
                .font(.callout)
                .foregroundStyle(palette.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Theme.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            ShareLink("Envoyer", item: text).buttonStyle(.pltSecondary)
        }
        if !isDone, let site = perk.kind.site, let url = URL(string: site.url) {
            Link(site.title, destination: url).buttonStyle(.pltSecondary)
        }
        Button(isDone ? "Finalement non" : "C'est fait", action: toggle).buttonStyle(.pltText)
            .frame(maxWidth: .infinity, alignment: .leading)
        CTSourceLink(source: perk.source)
    }
}

/// Un bord rond, et deux encoches là où le talon se détache.
struct CouponShape: Shape {
    let stub: CGFloat
    var notch: CGFloat = 8
    var radius: CGFloat = 18

    func path(in rect: CGRect) -> Path {
        let x: CGFloat = rect.minX + stub
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: x - notch, y: rect.minY))
        path.addArc(center: CGPoint(x: x, y: rect.minY), radius: notch, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.minY + radius), radius: radius, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius), radius: radius, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: x + notch, y: rect.maxY))
        path.addArc(center: CGPoint(x: x, y: rect.maxY), radius: notch, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.maxY - radius), radius: radius, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.minY + radius), radius: radius, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

private struct CouponPerforation: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

/// Le tampon, posé un peu de travers.
struct CouponStamp: View {
    @Environment(\.palette) private var palette
    let word: String

    var body: some View {
        Text(word.uppercased())
            .font(.system(.footnote, design: .rounded).weight(.heavy))
            .kerning(1)
            .fixedSize()
            .foregroundStyle(palette.success)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.xs)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(palette.success, lineWidth: 2))
            .rotationEffect(.degrees(-9))
            .accessibilityLabel(word)
    }
}

private extension AnyTransition {
    /// Il tombe d'en haut, en grand.
    static var couponStamp: AnyTransition {
        return .asymmetric(insertion: .scale(scale: 2.2).combined(with: .opacity), removal: .opacity)
    }
}
