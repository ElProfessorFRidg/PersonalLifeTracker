import Foundation

/// Planning ajouté après coup : le créneau est déjà passé, il compte comme fait. Pur.
/// Un créneau prévu d'avance n'est jamais compté tout seul : la détection ou « Tu y étais ? » s'en chargent.
enum PastPlanningRules {
    /// Session déjà notée. `isUntouched` : confirmée, venue du planning, jamais annotée.
    struct Known: Equatable {
        let id: UUID
        let start: Date
        let end: Date?
        let isUntouched: Bool
    }

    /// Ce que l'app a déjà fait d'un créneau. `session` nil : une autre session était là, ou tu l'as reprise en main.
    struct Record: Codable, Equatable {
        let session: UUID?
        let start: Date
        let end: Date
        let place: UUID?
    }

    struct Update: Equatable {
        let shift: UUID
        let session: UUID
        let activity: ActivityType
        let start: Date
        let end: Date
        let place: UUID?
    }

    struct Change: Equatable {
        var added: [Update] = []
        var moved: [Update] = []
        var removed: [UUID] = []
        var records: [UUID: Record] = [:]
    }

    /// Ajouté une fois terminé, hors congé. Les cours seulement saisis à la main : un emploi du temps importé n'est pas une présence.
    static func counts(_ shift: ShiftFact, leaves: [LeaveFact], refused: Set<String>, now: Date, calendar: Calendar) -> Bool {
        let isDeclared: Bool = shift.activity == .work || (shift.activity == .education && shift.source == "manual")
        guard isDeclared, shift.end > shift.start, shift.end <= now, shift.createdAt >= shift.end else { return false }
        if refused.contains(PlannedWorkDismissals.id(shift: shift.id, start: shift.start, end: shift.end)) { return false }
        return !PlanningWeekRules.isOnLeave(shift, leaves: leaves, calendar: calendar)
    }

    /// `dropsOrphans` : le créneau vient d'être supprimé par toi, sa session intacte part avec. Sinon elle reste.
    /// `refused` : créneaux pour lesquels tu as déjà répondu « Non ».
    static func change(shifts: [ShiftFact], sessions: [Known], records: [UUID: Record], leaves: [LeaveFact], refused: Set<String> = [],
                       dropsOrphans: Bool, now: Date, calendar: Calendar) -> Change {
        var result: Change = Change(records: records)
        var busy: [UUID: DateInterval] = [:]
        var known: [UUID: Known] = [:]
        for s in sessions {
            busy[s.id] = DateInterval(start: s.start, end: max(s.start, s.end ?? now))
            if s.isUntouched { known[s.id] = s }
        }
        let ids: Set<UUID> = Set(shifts.map { $0.id })

        func untouched(_ record: Record) -> UUID? {
            guard let own = record.session, let session = known[own], session.start == record.start, session.end == record.end else { return nil }
            return own
        }
        func isFree(_ shift: ShiftFact, except own: UUID?) -> Bool {
            return !busy.contains { $0.key != own && $0.value.start < shift.end && $0.value.end > shift.start }
        }

        for (id, record) in records where !ids.contains(id) {
            result.records[id] = nil
            if dropsOrphans, let own = untouched(record) {
                result.removed.append(own)
                busy[own] = nil
            }
        }
        for shift in shifts.sorted(by: { $0.start < $1.start }) {
            let isCounted: Bool = counts(shift, leaves: leaves, refused: refused, now: now, calendar: calendar)
            if let record = records[shift.id] {
                let isSame: Bool = record.start == shift.start && record.end == shift.end && record.place == shift.placeID
                if let own = untouched(record) {
                    if isCounted && isSame { continue }
                    if isCounted && isFree(shift, except: own) {
                        result.moved.append(Update(shift: shift.id, session: own, activity: shift.activity, start: shift.start, end: shift.end,
                                                   place: shift.placeID))
                        busy[own] = DateInterval(start: shift.start, end: shift.end)
                        result.records[shift.id] = Record(session: own, start: shift.start, end: shift.end, place: shift.placeID)
                    } else {
                        result.removed.append(own)
                        busy[own] = nil
                        result.records[shift.id] = isCounted ? Record(session: nil, start: shift.start, end: shift.end, place: shift.placeID) : nil
                    }
                    continue
                }
                if isSame { continue }
            }
            guard isCounted else { continue }
            var session: UUID? = nil
            if isFree(shift, except: nil) {
                let new: UUID = UUID()
                session = new
                result.added.append(Update(shift: shift.id, session: new, activity: shift.activity, start: shift.start, end: shift.end, place: shift.placeID))
                busy[new] = DateInterval(start: shift.start, end: shift.end)
            }
            result.records[shift.id] = Record(session: session, start: shift.start, end: shift.end, place: shift.placeID)
        }
        return result
    }
}
