import SwiftUI

/// Une minute pour souffler, en plein écran : le cercle s'ouvre, tu inspires. Il se referme, tu expires.
struct BreathView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var start: Date = Date()
    @State private var isDone: Bool = false

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            if isDone {
                VStack(spacing: Theme.Spacing.l) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(palette.study)
                    Text("Voilà").font(.system(.largeTitle, design: .rounded).weight(.bold)).foregroundStyle(palette.textPrimary)
                    HStack(spacing: Theme.Spacing.s) {
                        Button("Encore") { again() }.buttonStyle(.pltSecondary)
                        Button("Fermer") { dismiss() }.buttonStyle(.pltPrimary)
                    }
                    .padding(.horizontal, Theme.Spacing.l)
                }
                .transition(.opacity)
            } else {
                TimelineView(.animation(minimumInterval: reducesMotion || reducesAnimations ? 1 : nil)) { timeline in
                    flower(Breath.moment(timeline.date.timeIntervalSince(start)) ?? Breath.Moment(fill: 0, isIn: false, left: 1))
                }
                .transition(.opacity)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !isDone {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline).foregroundStyle(palette.textPrimary).frame(width: 44, height: 44).background(palette.fill, in: Circle())
                }
                .buttonStyle(.pltTap)
                .padding(Theme.Spacing.m)
                .accessibilityLabel("Fermer")
            }
        }
        .task(id: start) {
            try? await Task.sleep(for: .seconds(Breath.length))
            if Task.isCancelled { return }
            withAnimation(.smooth) { isDone = true }
        }
        .sensoryFeedback(.success, trigger: isDone) { (_: Bool, new: Bool) in new }
        .statusBarHidden()
    }

    private func again() {
        withAnimation(.smooth) { isDone = false }
        start = Date()
    }

    /// Huit pétales qui se rejoignent au centre quand les poumons sont vides.
    private func flower(_ moment: Breath.Moment) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        let fill: Double = isStill ? 0.6 : moment.fill
        return VStack(spacing: Theme.Spacing.xl) {
            ZStack {
                ForEach(0..<8, id: \.self) { (index: Int) in
                    Circle()
                        .fill(palette.study.opacity(0.26))
                        .frame(width: 130, height: 130)
                        .offset(y: -62 * fill)
                        .rotationEffect(.degrees(Double(index) * 45 + fill * 40))
                }
                Text("\(moment.left)")
                    .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
            }
            .scaleEffect(0.75 + 0.45 * fill)
            .frame(width: 320, height: 320)
            Text(moment.isIn ? "Inspire" : "Expire")
                .font(.system(.title, design: .rounded).weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .contentTransition(.opacity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(moment.isIn ? "Inspire" : "Expire")
        .accessibilityAddTraits(.updatesFrequently)
        // Un petit coup à chaque changement : ça se suit les yeux fermés.
        .sensoryFeedback(.impact(weight: .light), trigger: moment.isIn)
    }
}
