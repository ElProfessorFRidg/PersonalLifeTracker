import SwiftUI

private struct TropheesKey: Equatable {
    let facts: AppFacts
    let day: Date
}

struct BLTropheesView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Trophees.key) private var stored: String = ""
    @State private var memo: Memo<TropheesKey, [Trophee]> = Memo()
    /// Gagnés depuis la dernière visite : ils se posent un par un.
    @State private var fresh: [String] = []
    @State private var shown: Trophee?

    var body: some View {
        FactsReader { (facts: AppFacts) in
            let now: Date = Date()
            page(memo(TropheesKey(facts: facts, day: Calendar.current.startOfDay(for: now))) {
                Trophees.all(facts: facts, now: now, calendar: Calendar.current)
            })
        }
        .sheet(item: $shown) { (trophee: Trophee) in TropheeDetailView(trophee: trophee) }
    }

    private func page(_ all: [Trophee]) -> some View {
        let won: [Trophee] = all.filter { $0.isUnlocked }
        let ordered: [Trophee] = won.filter { fresh.contains($0.id) } + won.filter { !fresh.contains($0.id) } + all.filter { !$0.isUnlocked }
        return FonctionPage(title: "Trophées", hero: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                PLTHeroFigure("\(won.count)", suffix: "sur \(all.count)")
                if let near = Trophees.closest(all), let next = near.next {
                    PLTHeroCaption("\(near.kind.text(next)) : \(near.kind.missing(next - near.count))")
                }
            }
        }, content: {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.s, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3),
                      spacing: Theme.Spacing.l) {
                ForEach(ordered) { (trophee: Trophee) in
                    TropheeTile(trophee: trophee, order: fresh.firstIndex(of: trophee.id)) { shown = trophee }
                }
            }
            .padding(.top, Theme.Spacing.s)
        })
        .onAppear { read(all) }
        .onChange(of: all) { (_: [Trophee], new: [Trophee]) in read(new) }
    }

    private func read(_ all: [Trophee]) {
        let new: [String] = Trophees.fresh(all, stored: stored).map { $0.id }
        if !new.isEmpty { fresh = new }
        let next: String = Trophees.stored(all)
        if next != stored { stored = next }
    }
}

/// Un pin's et l'anneau qui mène au palier suivant.
private struct TropheeTile: View {
    let trophee: Trophee
    /// Sa place parmi les nouveaux, nil s'il était déjà là.
    let order: Int?
    let action: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isPosed: Bool = false

    private var isLanding: Bool { return order != nil && !isPosed && !reducesMotion && !reducesAnimations }

    var body: some View {
        Button(action: action) {
            VStack(spacing: Theme.Spacing.s) {
                ZStack {
                    PLTGrow { (grown: Double) in ring(grown) }
                    TropheePin(kind: trophee.kind, level: trophee.level, size: 76)
                        .rotation3DEffect(.degrees(isLanding ? 200 : 0), axis: (x: 0.2, y: 1, z: 0))
                        .scaleEffect(isLanding ? 1.9 : 1)
                        .opacity(isLanding ? 0 : 1)
                }
                .frame(width: 98, height: 98)
                VStack(spacing: 2) {
                    Text(trophee.kind.title)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text(DonneesText.kept(trophee.headline))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .sensoryFeedback(.impact(weight: .heavy), trigger: isPosed) { (_: Bool, new: Bool) in new && order != nil }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(spoken)
        .accessibilityAction(.default, action)
        .onAppear { land() }
        .onChange(of: order) { land() }
    }

    private func ring(_ grown: Double) -> some View {
        ZStack {
            Circle().stroke(palette.separator, lineWidth: 4)
            if trophee.next != nil && trophee.progress > 0 {
                Circle().trim(from: 0, to: trophee.progress * grown)
                    .stroke(palette.textPrimary, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .padding(2)
    }

    private var spoken: String {
        var parts: [String] = [trophee.kind.title, trophee.headline, trophee.metal.map { "pin's \($0.lowercased())" } ?? "pas encore gagné"]
        if order != nil { parts.insert("nouveau", at: 0) }
        if let next = trophee.next { parts.append(trophee.kind.missing(next - trophee.count)) }
        return parts.joined(separator: ", ")
    }

    private func land() {
        guard let order = order, !isPosed else { return }
        withAnimation(.spring(duration: 0.7, bounce: 0.35).delay(0.35 + Double(min(order, 6)) * 0.22)) { isPosed = true }
    }
}

/// Un pin's en grand, à retourner, et ses paliers.
struct TropheeDetailView: View {
    let trophee: Trophee

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var image: Image?

    var body: some View {
        NavigationStack {
            PLTScreen(title: trophee.kind.title) {
                TropheeTurnable(trophee: trophee, engraved: engraved, size: 208)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.m)
                PLTListGroup {
                    ForEach(Array(trophee.kind.levels.enumerated()), id: \.offset) { (index: Int, level: Int) in
                        PLTRow(title: trophee.kind.text(level), value: value(index), showsSeparator: index < trophee.kind.levels.count - 1)
                            .opacity(index <= trophee.level ? 1 : 0.55)
                    }
                }
                if let image = image {
                    ShareLink(item: image, preview: SharePreview(trophee.headline, image: image)) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.pltSecondary)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
        }
        .task { prepare() }
    }

    private func day(_ date: Date, _ pattern: String) -> String {
        return Formatting.formatter(pattern, calendar: Calendar.current).string(from: date)
    }

    /// La date du dernier palier, gravée au dos.
    private var engraved: [String] {
        guard let last = trophee.dates.last else { return [] }
        return [day(last, "d MMMM"), day(last, "yyyy")]
    }

    private func value(_ index: Int) -> String? {
        if index < trophee.dates.count { return day(trophee.dates[index], "d MMM yyyy") }
        return index == trophee.level ? trophee.kind.missing(trophee.kind.levels[index] - trophee.count) : nil
    }

    @MainActor
    private func prepare() {
        guard trophee.isUnlocked, image == nil else { return }
        let renderer: ImageRenderer<TropheeCard> = ImageRenderer(content: TropheeCard(trophee: trophee, date: engraved.joined(separator: " ")))
        renderer.scale = 3
        image = renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// L'image envoyée : le pin's sur le tissu de sa couleur.
struct TropheeCard: View {
    let trophee: Trophee
    let date: String

    var body: some View {
        VStack(spacing: 22) {
            TropheePin(kind: trophee.kind, level: trophee.level, size: 220)
            VStack(spacing: 6) {
                Text(trophee.headline).font(.system(size: 30, weight: .bold, design: .rounded))
                Text(date).font(.system(size: 17, weight: .medium, design: .rounded)).opacity(0.8)
            }
            .multilineTextAlignment(.center)
        }
        .foregroundStyle(Color(hex: 0xFFF6E3))
        .padding(30)
        .frame(width: 360, height: 450)
        .background { Color(hex: trophee.kind.enamel).overlay(Color.black.opacity(0.45)) }
    }
}
