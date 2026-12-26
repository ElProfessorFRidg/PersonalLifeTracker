import SwiftUI

/// La semaine de stage sur une page de cahier : une ligne par jour, et le tampon du tuteur à droite.
struct InternNotebook: View {
    struct Line: Identifiable, Equatable {
        let day: Date
        let minutes: Int
        let note: String
        /// Nil : rien d'écrit ce jour-là, donc rien à valider.
        let isValidated: Bool?
        var id: Date { return day }
    }

    let lines: [Line]
    let write: (Date) -> Void
    let stamp: (Date) -> Void
    let erase: (Date) -> Void

    fileprivate static let ink: Color = Color(hex: 0x27324A)
    fileprivate static let faint: Color = Color(hex: 0x7A8296)
    private static let paper: Color = Color(hex: 0xFBF8EE)
    private static let rule: Color = Color(hex: 0xBFD3EA)
    private static let margin: Color = Color(hex: 0xE79A97)

    var body: some View {
        VStack(spacing: 0) {
            ForEach(lines) { (line: Line) in
                row(line)
                if line.id != lines.last?.id { InternNotebook.rule.frame(height: 1) }
            }
        }
        .padding(.leading, 26)
        .background(alignment: .leading) { binding }
        .background(InternNotebook.paper)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 8, y: 5)
    }

    /// Les trous et la marge rouge.
    private var binding: some View {
        ZStack(alignment: .leading) {
            InternNotebook.margin.frame(width: 1.5).padding(.leading, 26)
            VStack(spacing: 0) {
                ForEach(0..<max(3, lines.count), id: \.self) { (_: Int) in
                    Circle().fill(Color.black.opacity(0.16)).frame(width: 10, height: 10).frame(maxHeight: .infinity)
                }
            }
            .padding(.leading, 8)
        }
        .accessibilityHidden(true)
    }

    private func row(_ line: Line) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Button { write(line.day) } label: { text(line) }
                .buttonStyle(.pltTap)
            if let isValidated = line.isValidated {
                InternStamp(isOn: isValidated) { stamp(line.day) }
                    .accessibilityLabel("Vu par le tuteur, \(title(line))")
            }
        }
        .padding(.leading, Theme.Spacing.m)
        .padding(.trailing, Theme.Spacing.s)
        .contextMenu {
            if line.isValidated != nil {
                Button("Effacer cette journée", systemImage: "trash", role: .destructive) { erase(line.day) }
            }
        }
    }

    private func title(_ line: Line) -> String {
        return DonneesText.capitalized(DonneesText.dayTitle(line.day, calendar: Calendar.current))
    }

    private func text(_ line: Line) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text(title(line)).font(.system(.subheadline, design: .rounded).weight(.bold))
                if line.minutes > 0 {
                    Text(Formatting.duration(minutes: line.minutes)).font(.footnote.monospacedDigit()).foregroundStyle(InternNotebook.faint)
                }
            }
            Text(line.note.isEmpty ? "À noter" : line.note)
                .font(.system(.subheadline, design: .serif).italic())
                .foregroundStyle(line.note.isEmpty ? InternNotebook.faint : InternNotebook.ink)
                .lineLimit(4)
        }
        .foregroundStyle(InternNotebook.ink)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .padding(.vertical, Theme.Spacing.xs)
        .contentShape(Rectangle())
    }
}

/// Le tampon « Vu » : il tombe, il écrase, il reste un peu de travers.
private struct InternStamp: View {
    let isOn: Bool
    let action: () -> Void
    private static let red: Color = Color(hex: 0xC2362F)

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(InternNotebook.faint.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .opacity(isOn ? 0 : 1)
                ZStack {
                    Circle().strokeBorder(InternStamp.red, lineWidth: 3)
                    Circle().strokeBorder(InternStamp.red, lineWidth: 1).padding(5)
                    Text("VU").font(.system(size: 19, weight: .black, design: .rounded)).foregroundStyle(InternStamp.red)
                }
                .rotationEffect(.degrees(-14))
                .scaleEffect(isOn ? 1 : 2.4)
                .opacity(isOn ? 0.88 : 0)
            }
            .frame(width: 54, height: 54)
            .pltAnimation(.spring(duration: 0.28, bounce: 0.25), value: isOn)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(trigger: isOn) { (_: Bool, new: Bool) -> SensoryFeedback? in
            new ? .impact(weight: .heavy, intensity: 0.9) : .selection
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
