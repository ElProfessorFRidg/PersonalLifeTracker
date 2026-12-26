import SwiftUI

/// Modules du groupe École actifs, pour la logique pure.
func ecoleActiveIDs(_ modules: ModuleStore) -> Set<String> {
    return Set(EcoleModules.ids.filter { modules.isActive($0) })
}

/// École et journal : point d'entrée unique des modules de ce groupe.
enum EcoleModules: ModuleGroup {
    static let ids: [String] = [
        "school_calendar",
        "exam_mode",
        "study_slots",
        "short_night",
        "notes",
        "breaks",
        "travel_departure",
        "school_timetable",
        "exam_budget",
        "class_work_tradeoff",
        "bac_grade",
        "parcoursup",
        "homework",
        "flashcards",
        "grades"
    ]

    /// Écran d'un module.
    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "school_calendar": return AnyView(CalendrierScolaireView())
        case "exam_mode": return AnyView(ExamModeView())
        case "study_slots": return AnyView(CreneauxRevisionView())
        case "short_night": return AnyView(NuitCourteView())
        case "notes": return AnyView(NotesView())
        case "breaks": return AnyView(PausesView())
        case "travel_departure": return AnyView(TrajetView())
        case "school_timetable": return AnyView(SchoolTimetableView())
        case "exam_budget": return AnyView(ExamBudgetView())
        case "class_work_tradeoff": return AnyView(ClassWorkView())
        case "bac_grade": return AnyView(BacGradeView())
        case "parcoursup": return AnyView(ParcoursupView())
        case "homework": return AnyView(HomeworkView())
        case "flashcards": return AnyView(FlashcardsView())
        case "grades": return AnyView(GradesView())
        default: return nil
        }
    }

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        if active.isDisjoint(with: ids) { return [] }
        return EcoleNudges.all(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: active,
                               now: now, calendar: calendar)
    }
}
