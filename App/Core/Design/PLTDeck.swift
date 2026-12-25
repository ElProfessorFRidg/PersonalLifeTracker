import SwiftUI

/// Un paquet de cartes à trier : à droite oui, à gauche non, ou les boutons dessous. Une question à la fois, en grand.
struct PLTDeck: View {
    struct Card: Identifiable, Equatable {
        let id: String
        let title: String
        var symbol: String? = nil
        var detail: String? = nil
    }

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Ce qui reste à trier, la carte du dessus en premier.
    let cards: [Card]
    let total: Int
    let yes: String
    let no: String
    let skip: String
    /// Vrai, faux, ou nil pour « je sais pas ».
    let onChoice: (String, Bool?) -> Void

    @State private var x: CGFloat = 0
    @State private var leaving: Bool = false
    @State private var choices: Int = 0

    private static let far: CGFloat = 90
    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        // En très grand texte, trois boutons ne tiennent pas côte à côte.
        let answers: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s)) : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        VStack(spacing: Theme.Spacing.m) {
            ZStack {
                ForEach(Array(cards.prefix(3).enumerated()).reversed(), id: \.element.id) { (index: Int, card: Card) in
                    face(card, depth: index)
                }
            }
            .padding(.bottom, 16)
            answers {
                button(no, "xmark", color: palette.danger, choice: false)
                Button(skip) { choose(nil) }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.pltText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                button(yes, "checkmark", color: palette.work, choice: true)
            }
            .disabled(leaving)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: choices)
        .sensoryFeedback(.selection, trigger: abs(x) >= PLTDeck.far && !leaving) { (_: Bool, new: Bool) in new }
    }

    private func face(_ card: Card, depth: Int) -> some View {
        let isTop: Bool = depth == 0
        // La suivante avance à mesure que celle du dessus s'en va.
        let pull: CGFloat = min(1, abs(x) / 200)
        let level: CGFloat = isTop ? 0 : CGFloat(depth) - pull
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(spacing: Theme.Spacing.s) {
            Text("\(total - cards.count + depth + 1) sur \(total)")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(palette.textSecondary)
            if let symbol = card.symbol {
                Image(systemName: symbol)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .frame(minHeight: 48)
                    .accessibilityHidden(true)
            }
            Text(card.title)
                .font(.system(.title, design: .rounded).weight(.bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(palette.textPrimary)
                .minimumScaleFactor(0.7)
            if let detail = card.detail {
                Text(detail)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, minHeight: 190)
        .background {
            shape.fill(palette.surface)
            if isTop && x != 0 { shape.fill((x > 0 ? palette.work : palette.danger).opacity(Double(min(0.45, abs(x) / 260)))) }
            shape.strokeBorder(palette.textPrimary.opacity(0.1))
        }
        .overlay(alignment: x > 0 ? .topLeading : .topTrailing) {
            if isTop && x != 0 {
                Text(x > 0 ? yes : no)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                    .padding(Theme.Spacing.m)
                    .opacity(Double(min(1, abs(x) / PLTDeck.far)))
                    .accessibilityHidden(true)
            }
        }
        .scaleEffect(1 - 0.05 * level)
        .offset(y: 14 * level)
        .rotationEffect(.degrees(isTop ? Double(x) / 22 : 0), anchor: .bottom)
        .offset(x: isTop ? x : 0)
        .pltDrag(isOn: isTop && !leaving, move: move)
        .accessibilityElement(children: .combine)
        .accessibilityHidden(!isTop)
        .accessibilityActions {
            Button(yes) { choose(true) }
            Button(no) { choose(false) }
        }
    }

    private func button(_ title: String, _ symbol: String, color: Color, choice: Bool) -> some View {
        Button { choose(choice) } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Theme.Spacing.s)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(color.opacity(0.28), in: Capsule())
        }
        .buttonStyle(.pltTap)
    }

    private func move(_ distance: CGFloat, _ velocity: CGFloat?) {
        guard let speed = velocity else {
            x = distance
            return
        }
        let isFlick: Bool = abs(speed) >= SwipeRules.flick && speed * distance > 0
        // Revenu en arrière avant de lever le doigt : il a changé d'avis.
        let isBack: Bool = abs(speed) >= SwipeRules.flick && speed * distance < 0
        if !isBack && (abs(distance) >= PLTDeck.far || (isFlick && abs(distance) >= 24)) {
            choose(distance > 0)
        } else {
            withAnimation(isStill ? nil : .spring(duration: 0.35, bounce: 0.3)) { x = 0 }
        }
    }

    private func choose(_ choice: Bool?) {
        guard let top = cards.first, !leaving else { return }
        choices += 1
        guard let choice = choice, !isStill else {
            x = 0
            onChoice(top.id, choice)
            return
        }
        leaving = true
        withAnimation(.easeIn(duration: 0.2)) { x = choice ? 520 : -520 } completion: {
            // La carte suivante est déjà en place : rien ne saute.
            var still: Transaction = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                x = 0
                leaving = false
                onChoice(top.id, choice)
            }
        }
    }
}
