import Foundation
import Observation

/// Emploi du temps scolaire, dans `module_school_timetable.json`.
@Observable
final class SchoolTimetableStore {
    static let shared: SchoolTimetableStore = SchoolTimetableStore()

    private(set) var timetable: SchoolTimetable
    @ObservationIgnored private let file: JSONFileStore<SchoolTimetable>

    init(file: JSONFileStore<SchoolTimetable> = JSONFileStore<SchoolTimetable>(fileName: "module_school_timetable.json")) {
        self.file = file
        self.timetable = file.load(defaultValue: SchoolTimetable())
    }

    func reload() {
        let saved: SchoolTimetable = file.load(defaultValue: SchoolTimetable())
        if saved != timetable { timetable = saved }
    }

    func update(_ change: (inout SchoolTimetable) -> Void) {
        var copy: SchoolTimetable = timetable
        change(&copy)
        timetable = copy
        file.save(copy)
    }
}
