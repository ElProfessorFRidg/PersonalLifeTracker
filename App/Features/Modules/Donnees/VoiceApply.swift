import SwiftData
import SwiftUI

/// Écrit une correction acceptée, avec son « Annuler ». Le même code pour « Corriger à la voix », « Demande-moi » et la recherche.
@MainActor
enum VoiceApply {
    struct Outcome: Equatable {
        let text: String
        let failed: Bool
    }

    static func run(_ change: VoiceChange, context ctx: ModelContext, undo undoCenter: UndoCenter?, onUndo: @escaping () -> Void = {}) -> Outcome {
        if case .create(let start, let end, let activity) = change.action {
            let session: WorkSession = WorkSession(activity: activity, start: start, end: end, source: .manual)
            ctx.insert(session)
            // Un seul lieu de ce type : c'est forcément là.
            let places: [Place] = ((try? ctx.fetch(FetchDescriptor<Place>())) ?? []).filter { $0.type.defaultActivity == activity }
            session.place = places.first { $0.uid == change.placeID } ?? (places.count == 1 ? places.first : nil)
            let pause: BreakRecord? = addPause(change.pauseMinutes, to: session)
            return finish("Session ajoutée", in: ctx, undo: undoCenter) {
                if let pause = pause { BreakStore.shared.delete(id: pause.id) }
                ctx.delete(session)
                ctx.saveOrReport()
                onUndo()
            }
        }
        if case .begin(let start, let activity) = change.action {
            var refusal: String? = nil
            let places: [Place] = ((try? ctx.fetch(FetchDescriptor<Place>())) ?? []).filter { $0.type.defaultActivity == activity }
            SessionControls.start(activity: activity, place: places.first { $0.uid == change.placeID } ?? (places.count == 1 ? places.first : nil), at: start, context: ctx, undo: undoCenter) { refusal = $0 }
            return Outcome(text: refusal ?? "C'est parti, depuis \(Formatting.clock(start, calendar: Calendar.current))", failed: refusal != nil)
        }
        let all: [WorkSession] = (try? ctx.fetch(FetchDescriptor<WorkSession>())) ?? []
        guard let session = all.first(where: { $0.uid == change.sessionID }) else {
            return Outcome(text: "Je ne retrouve plus cette session.", failed: true)
        }
        if change.action == .delete {
            SessionControls.delete(session, context: ctx, undo: undoCenter)
            return Outcome(text: "Session supprimée", failed: false)
        }
        let before: ExportedSession = UndoSnapshots.exportedSession(session)
        var pause: BreakRecord? = nil
        var dropped: [BreakRecord] = []
        switch change.action {
        case .setStart(let date):
            session.startDate = date
            session.chosenStart = nil
        case .setEnd(let date):
            session.endDate = date
            session.chosenEnd = nil
        case .setRange(let start, let end):
            session.startDate = start
            session.endDate = end
            session.chosenStart = nil
            session.chosenEnd = nil
            pause = addPause(change.pauseMinutes, to: session)
        case .pause(let start, let end):
            // Une pause déjà notée au même moment n'est pas comptée deux fois.
            if BreakStore.shared.breaks(for: session.uid).contains(where: { $0.start < end && ($0.end ?? Date()) > start }) {
                return Outcome(text: "Une pause est déjà notée à ce moment-là.", failed: true)
            }
            pause = try? BreakStore.shared.addManual(sessionUID: session.uid, start: start, end: end)
        case .noPause:
            dropped = BreakStore.shared.breaks(for: session.uid)
            if dropped.isEmpty { return Outcome(text: "Aucune pause notée ce jour-là.", failed: true) }
            dropped.forEach { BreakStore.shared.delete(id: $0.id) }
        case .note(let text):
            session.note = session.note.isEmpty ? text : session.note + "\n" + text
        case .activity(let kind):
            session.activity = kind
        case .create, .begin, .delete:
            break
        }
        return finish("Correction faite", in: ctx, undo: undoCenter) {
            if let pause = pause { BreakStore.shared.delete(id: pause.id) }
            dropped.forEach { BreakStore.shared.restore($0) }
            session.startDate = before.start
            session.endDate = before.end
            session.chosenStart = before.chosenStart
            session.chosenEnd = before.chosenEnd
            session.note = before.note
            session.activityRaw = before.activity
            ctx.saveOrReport()
            onUndo()
        }
    }

    /// La durée est dite, pas l'heure : la pause se met au milieu, modifiable dans la session. Une pause déjà notée reste seule.
    private static func addPause(_ minutes: Int?, to session: WorkSession) -> BreakRecord? {
        guard let minutes = minutes, minutes > 0, let end = session.endDate, BreakStore.shared.breaks(for: session.uid).isEmpty else { return nil }
        let middle: Date = session.startDate.addingTimeInterval(end.timeIntervalSince(session.startDate) / 2)
        let half: TimeInterval = TimeInterval(minutes * 30)
        return try? BreakStore.shared.addManual(sessionUID: session.uid, start: middle.addingTimeInterval(-half), end: middle.addingTimeInterval(half))
    }

    private static func finish(_ text: String, in context: ModelContext, undo undoCenter: UndoCenter?, undo: @escaping () -> Void) -> Outcome {
        do {
            try context.save()
        } catch {
            context.rollback()
            return Outcome(text: "L'enregistrement a échoué, rien n'a changé.", failed: true)
        }
        undoCenter?.register(message: text, undo: undo)
        return Outcome(text: text, failed: false)
    }
}

/// Une correction lue dans une phrase : elle attend un oui avant d'écrire quoi que ce soit.
struct VoiceChangeCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let result: VoiceResult
    @State private var outcome: VoiceApply.Outcome? = nil

    var body: some View {
        PLTCard(raised: true) {
            if let outcome = outcome {
                Label(outcome.text, systemImage: outcome.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(outcome.failed ? palette.warning : palette.success)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                question
            }
        }
        .sensoryFeedback(.success, trigger: outcome) { (_: VoiceApply.Outcome?, new: VoiceApply.Outcome?) in new?.failed == false }
        .sensoryFeedback(.error, trigger: outcome) { (_: VoiceApply.Outcome?, new: VoiceApply.Outcome?) in new?.failed == true }
        .pltAnimation(.snappy, value: outcome)
    }

    @ViewBuilder
    private var question: some View {
        switch result {
        case .change(let change):
            title(change.summary)
            Button("Oui, c'est ça") { apply(change) }
                .buttonStyle(.pltPrimary)
        case .choose(let text, let changes):
            title(text)
            ForEach(changes) { (change: VoiceChange) in
                Button(change.summary) { apply(change) }
                    .buttonStyle(.pltSecondary)
            }
        case .failure(let text):
            title(text)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(.title3, design: .rounded).weight(.bold))
            .foregroundStyle(palette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func apply(_ change: VoiceChange) {
        outcome = VoiceApply.run(change, context: context, undo: undoCenter, onUndo: { outcome = nil })
    }
}
