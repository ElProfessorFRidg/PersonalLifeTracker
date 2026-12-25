import SwiftUI

/// La pile de fiches. Touche la première, elle se retourne. Pousse-la à droite quand tu sais, à gauche quand c'est à revoir.
struct FlashStack: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let card: Flashcard
    /// Fiches derrière celle-ci.
    let behind: Int
    @Binding var isTurned: Bool
    let answer: (Bool) -> Void

    private struct Leaving {
        let card: Flashcard
        let wasTurned: Bool
        let knew: Bool
        let from: CGFloat
    }

    @State private var pull: CGFloat = 0
    @State private var leaving: Leaving? = nil
    @State private var answers: Int = 0

    private static let height: CGFloat = 230
    private static let threshold: CGFloat = 90

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        ZStack {
            ForEach((1...2).reversed(), id: \.self) { (level: Int) in
                if behind >= level {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(palette.surface)
                        .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(palette.edge) }
                        .padding(.horizontal, CGFloat(level) * 12)
                        .offset(y: CGFloat(level) * 11)
                }
            }
            FlashFace(angle: isTurned ? 180 : 0, card: card)
                .animation(isStill ? nil : .spring(duration: 0.5, bounce: 0.2), value: isTurned)
                .overlay { verdict }
                .rotationEffect(.degrees(Double(pull) / 22), anchor: .bottom)
                .offset(x: pull)
                .id(card.id)
                .transition(.identity)
            if let leaving = leaving {
                FlashLeaving(card: leaving.card, wasTurned: leaving.wasTurned, knew: leaving.knew, from: leaving.from).id(answers)
            }
        }
        .frame(height: FlashStack.height)
        .padding(.bottom, 24)
        .contentShape(Rectangle())
        .onTapGesture { isTurned.toggle() }
        .pltDrag { (distance: CGFloat, velocity: CGFloat?) in drag(distance, velocity) }
        .sensoryFeedback(.selection, trigger: isTurned) { (_: Bool, new: Bool) in new }
        .sensoryFeedback(.selection, trigger: abs(pull) > FlashStack.threshold)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isTurned ? "Réponse : \(card.back)" : "Question : \(card.front)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isTurned.toggle() }
        .accessibilityAction(named: "Je sais") { leave(knew: true) }
        .accessibilityAction(named: "À revoir") { leave(knew: false) }
    }

    /// Ce que le geste va dire, avant de lever le doigt.
    private var verdict: some View {
        let knew: Bool = pull > 0
        let share: Double = min(1, Double(abs(pull) / FlashStack.threshold))
        return RoundedRectangle(cornerRadius: 26, style: .continuous)
            .strokeBorder(knew ? palette.success : palette.warning, lineWidth: 4)
            .overlay(alignment: knew ? .topLeading : .topTrailing) {
                Image(systemName: knew ? "checkmark" : "arrow.counterclockwise")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(palette.background)
                    .frame(width: 44, height: 44)
                    .background(knew ? palette.success : palette.warning, in: Circle())
                    .scaleEffect(0.6 + 0.4 * share)
                    .padding(14)
            }
            .opacity(share)
            .allowsHitTesting(false)
    }

    private func drag(_ distance: CGFloat, _ velocity: CGFloat?) {
        guard let velocity = velocity else {
            pull = distance
            return
        }
        let isThrown: Bool = abs(velocity) > 700 && (velocity > 0) == (distance > 0) && abs(distance) > 30
        if abs(distance) > FlashStack.threshold || isThrown {
            leave(knew: distance > 0)
        } else {
            withAnimation(isStill ? nil : .spring(duration: 0.35, bounce: 0.3)) { pull = 0 }
        }
    }

    private func leave(knew: Bool) {
        if !isStill {
            leaving = Leaving(card: card, wasTurned: isTurned, knew: knew, from: pull)
            answers += 1
        }
        pull = 0
        isTurned = false
        answer(knew)
    }
}

/// Les deux faces. Passé le quart de tour, c'est la réponse qu'on voit.
struct FlashFace: View, Animatable {
    @Environment(\.palette) private var palette
    var angle: Double
    let card: Flashcard

    var animatableData: Double {
        get { return angle }
        set { angle = newValue }
    }

    var body: some View {
        let showsBack: Bool = angle > 90
        ZStack {
            face(card.front, isBack: false).opacity(showsBack ? 0 : 1)
            face(card.back, isBack: true).rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0)).opacity(showsBack ? 1 : 0)
        }
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
    }

    private func face(_ text: String, isBack: Bool) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Text(text)
            .font(.system(isBack ? .title2 : .title, design: .rounded).weight(.bold))
            .foregroundStyle(isBack ? palette.background : palette.textPrimary)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.4)
            .padding(.horizontal, 22)
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isBack ? palette.study : palette.surfaceRaised, in: shape)
            .overlay { shape.strokeBorder(isBack ? Color.clear : palette.edge) }
            .overlay(alignment: .top) {
                if !card.subject.isEmpty {
                    Text(card.subject)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isBack ? palette.background.opacity(0.75) : palette.study)
                        .lineLimit(1)
                        .padding(.top, 16)
                        .padding(.horizontal, 60)
                }
            }
    }
}

/// La fiche répondue s'envole, une seule fois.
private struct FlashLeaving: View {
    let card: Flashcard
    let wasTurned: Bool
    let knew: Bool
    let from: CGFloat
    @State private var isGone: Bool = false

    var body: some View {
        let side: CGFloat = knew ? 1 : -1
        FlashFace(angle: wasTurned ? 180 : 0, card: card)
            .rotationEffect(.degrees(isGone ? Double(side) * 24 : Double(from) / 22), anchor: .bottom)
            .offset(x: isGone ? side * 520 : from, y: isGone ? 40 : 0)
            .opacity(isGone ? 0 : 1)
            .animation(.easeIn(duration: 0.32), value: isGone)
            .onAppear { isGone = true }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Les cinq piles, des neuves aux sues. Une fiche sue monte d'une pile, sous tes yeux.
struct FlashPiles: View {
    @Environment(\.palette) private var palette
    let piles: [Int]

    /// Au-delà, la pile ne grandit plus : le chiffre suffit.
    private static let tallest: Int = 9

    var body: some View {
        let top: Int = max(1, piles.max() ?? 1)
        PLTGrow { (growth: Double) in
            HStack(alignment: .bottom, spacing: Theme.Spacing.s) {
                ForEach(Array(piles.enumerated()), id: \.offset) { (index: Int, count: Int) in
                    VStack(spacing: Theme.Spacing.xs) {
                        Text("\(count)")
                            .font(.system(.headline, design: .rounded).monospacedDigit())
                            .foregroundStyle(count == 0 ? palette.textTertiary : palette.textPrimary)
                            .contentTransition(.numericText())
                        pile(sheets(count, top: top), color: color(index))
                            .scaleEffect(y: growth, anchor: .bottom)
                        Text(Flashcards.titles[min(index, Flashcards.titles.count - 1)])
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .pltAnimation(.spring(duration: 0.45, bounce: 0.35), value: piles)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(piles.enumerated().map { "\(Flashcards.titles[min($0.offset, Flashcards.titles.count - 1)]) \($0.element)" }.joined(separator: ", "))
    }

    /// Une feuille par fiche tant qu'il y en a peu, sinon en proportion.
    private func sheets(_ count: Int, top: Int) -> Int {
        if count == 0 { return 0 }
        return top <= FlashPiles.tallest ? count : max(1, Int((Double(count) / Double(top) * Double(FlashPiles.tallest)).rounded()))
    }

    private func pile(_ sheets: Int, color: Color) -> some View {
        VStack(spacing: 2) {
            ForEach(0..<max(1, sheets), id: \.self) { (index: Int) in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(sheets == 0 ? palette.fill : color)
                    .frame(height: 7)
                    // Une vraie pile n'est jamais droite.
                    .offset(x: sheets == 0 ? 0 : CGFloat((index * 7) % 5) - 2)
            }
        }
        .padding(.horizontal, 3)
    }

    private func color(_ index: Int) -> Color {
        if index == Flashcards.top { return palette.success }
        return palette.study.opacity(0.4 + 0.2 * Double(index))
    }
}
