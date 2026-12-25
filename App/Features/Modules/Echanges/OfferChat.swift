import SwiftUI

/// Une bulle de conversation, reçue à gauche, envoyée à droite, avec sa petite queue.
struct ChatBubble: Shape {
    let isMine: Bool

    func path(in rect: CGRect) -> Path {
        let tail: CGFloat = 7
        let body: CGRect = CGRect(x: isMine ? rect.minX : rect.minX + tail, y: rect.minY, width: rect.width - tail, height: rect.height)
        var path: Path = Path(roundedRect: body, cornerRadius: min(20, rect.height / 2), style: .continuous)
        let edge: CGFloat = isMine ? body.maxX : body.minX
        let away: CGFloat = isMine ? 1 : -1
        var hook: Path = Path()
        hook.move(to: CGPoint(x: edge - 14 * away, y: rect.maxY - 1))
        hook.addQuadCurve(to: CGPoint(x: edge + tail * away, y: rect.maxY), control: CGPoint(x: edge, y: rect.maxY))
        hook.addQuadCurve(to: CGPoint(x: edge, y: rect.maxY - 16), control: CGPoint(x: edge, y: rect.maxY - 6))
        hook.addLine(to: CGPoint(x: edge - 14 * away, y: rect.maxY - 16))
        hook.closeSubpath()
        path = path.union(hook)
        return path
    }
}

/// Le message reçu, et les réponses telles qu'elles partiront. Toucher une réponse l'envoie.
struct OfferChat: View {
    struct Reply: Identifiable, Equatable {
        let title: String
        let symbol: String
        let text: String
        var id: String { return title }
    }

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let received: String
    let replies: [Reply]

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            if !received.isEmpty {
                HStack(spacing: 0) {
                    Text(received)
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(8)
                        .padding(.vertical, 12)
                        .padding(.leading, 23)
                        .padding(.trailing, 16)
                        .background(palette.surfaceRaised, in: ChatBubble(isMine: false))
                    Spacer(minLength: 48)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Reçu : \(received)")
            }
            ForEach(Array(replies.enumerated()), id: \.element.id) { (index: Int, reply: Reply) in
                OfferReply(reply: reply, delay: reducesMotion ? 0 : 0.12 * Double(index))
            }
        }
    }
}

private struct OfferReply: View {
    @Environment(\.palette) private var palette
    let reply: OfferChat.Reply
    let delay: Double
    @State private var isHere: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 48)
            ShareLink(item: reply.text) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Label(reply.title, systemImage: reply.symbol).font(.footnote.weight(.bold))
                    Text(reply.text).font(.body).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(palette.accentOn)
                .padding(.vertical, 12)
                .padding(.leading, 16)
                .padding(.trailing, 23)
                .background(palette.accent, in: ChatBubble(isMine: true))
                .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Envoyer")
        }
        .scaleEffect(isHere ? 1 : 0.7, anchor: .bottomTrailing)
        .opacity(isHere ? 1 : 0)
        .pltAnimation(.spring(duration: 0.35, bounce: 0.25).delay(delay), value: isHere)
        .onAppear { isHere = true }
    }
}

/// Ton message prêt à partir, dans sa bulle. Il se corrige directement dedans.
struct MessageBubbleField: View {
    @Environment(\.palette) private var palette
    @Binding var text: String

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 32)
            TextField("Ton message", text: $text, axis: .vertical)
                .font(.body)
                .foregroundStyle(palette.accentOn)
                .tint(palette.accentOn)
                .padding(.vertical, 14)
                .padding(.leading, 18)
                .padding(.trailing, 25)
                .background(palette.accent, in: ChatBubble(isMine: true))
        }
    }
}
