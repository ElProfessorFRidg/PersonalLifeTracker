import Foundation
import SwiftData
@testable import PersonalLifeTracker

/// Éléments du jeu d'exemple dont les captures ont besoin (écrans qui prennent un objet en paramètre).
struct ScreenSnapshotSeedHandles {
    let tafPlace: Place
    let coursPlace: Place
    let ongoingSession: WorkSession
    let doubtSession: WorkSession
    let employer: Employer
    let contract: Contract
}

/// `empty` : l'app juste installée. `heavy` : un an de taf presque tous les jours, avec des noms qui n'en finissent pas.
enum ScreenSeedKind { case usual, empty, heavy }

/// Jeu d'exemple de la maquette (design/prototype/README.md, "Données d'exemple communes").
/// Tout est calculé à partir de `now` : "maintenant" vaut 19:10 dans la maquette, ici c'est l'heure réelle de la CI,
/// et les écarts sont gardés (taf en cours depuis 1 h 14, cours de 3 h 57, etc.). Les écrans lisent Date() eux-mêmes,
/// donc on ne peut pas figer l'horloge : c'est pour cela que les données sont relatives à `now`.
@MainActor
enum ScreenSnapshotSeed {
    static func seed(_ kind: ScreenSeedKind, into container: ModelContainer, now: Date, calendar: Calendar) throws -> ScreenSnapshotSeedHandles {
        // Les objets de `empty` vivent dans une autre base : l'écran n'en voit aucun.
        let target: ModelContainer = kind == .empty ? try AppModelContainer.make(inMemory: true) : container
        if kind == .empty { spare.append(target) }
        let handles: ScreenSnapshotSeedHandles = try seed(into: target, now: now, calendar: calendar)
        if kind == .heavy { try addYear(handles, to: target.mainContext, now: now, calendar: calendar) }
        return handles
    }

    private static var spare: [ModelContainer] = []

    private static func addYear(_ h: ScreenSnapshotSeedHandles, to context: ModelContext, now: Date, calendar: Calendar) throws {
        let longName: String = "Boulangerie-pâtisserie artisanale de la Grande Rue Saint-Barthélemy"
        h.tafPlace.name = longName
        h.tafPlace.address = "1284 bis avenue du Maréchal de Lattre de Tassigny, bâtiment C, 59493 Villeneuve-d'Ascq"
        h.coursPlace.name = "Institut universitaire de technologie, campus des Sciences et des Humanités"
        h.employer.name = longName
        h.contract.weeklyHours = 35
        h.contract.hourlyGrossRate = 128.75
        h.contract.startDate = calendar.date(byAdding: .day, value: -400, to: now) ?? now
        let today: Date = calendar.startOfDay(for: now)
        for offset in 8..<400 where offset % 7 != 3 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let start = calendar.date(bySettingHour: 7, minute: 55, second: 0, of: day) else { continue }
            let isWork: Bool = offset % 3 != 0
            let session: WorkSession = WorkSession(activity: isWork ? .work : .education, start: start, end: start.addingTimeInterval(11.4 * 3600),
                                                   place: nil, source: .gps)
            context.insert(session)
            session.place = isWork ? h.tafPlace : h.coursPlace
            session.note = offset % 5 == 0 ? "Inventaire de fin de mois avec toute l'équipe, puis fermeture tout seul" : ""
        }
        for offset in 2..<40 where offset % 7 != 5 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let start = calendar.date(bySettingHour: 13, minute: 45, second: 0, of: day) else { continue }
            context.insert(PlannedShift(start: start, end: start.addingTimeInterval(10.75 * 3600), activity: .work, placeUID: h.tafPlace.uid,
                                        employerUID: h.employer.uid))
        }
        try context.save()
    }

    static func seed(into container: ModelContainer, now: Date, calendar: Calendar) throws -> ScreenSnapshotSeedHandles {
        let context: ModelContext = container.mainContext
        let today: Date = calendar.startOfDay(for: now)

        func day(_ offset: Int, _ hour: Int, _ minute: Int) -> Date {
            let base: Date = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base) ?? base
        }
        func ago(minutes: Int) -> Date {
            return now.addingTimeInterval(-Double(minutes) * 60.0)
        }

        // Lieux
        let taf: Place = Place(name: "Supérette du Canal", type: .taf, latitude: 48.8885, longitude: 2.3695,
                               radius: 100, address: "12 quai de la Loire, 75019 Paris")
        let cours: Place = Place(name: "Fac de lettres", type: .cours, latitude: 48.8466, longitude: 2.3446,
                                 radius: 150, address: "1 rue Victor Cousin, 75005 Paris")
        let courses: Place = Place(name: "Marché du Canal", type: .courses, latitude: 48.8879, longitude: 2.3711,
                                   radius: 80, address: "Place de la Bataille de Stalingrad, 75019 Paris")
        context.insert(taf)
        context.insert(cours)
        context.insert(courses)

        // Aujourd'hui (lundi 16 novembre dans la maquette)
        let ongoing: WorkSession = WorkSession(activity: .work, start: ago(minutes: 74), end: nil,
                                               place: nil, source: .gps, isConfirmed: true)
        let morningCourse: WorkSession = WorkSession(activity: .education,
                                                     start: ago(minutes: 11 * 60 + 5), end: ago(minutes: 7 * 60 + 8),
                                                     place: nil, source: .gps, isConfirmed: true)
        let errand: WorkSession = WorkSession(activity: .shopping,
                                              start: ago(minutes: 6 * 60 + 50), end: ago(minutes: 6 * 60 + 25),
                                              place: nil, source: .gps, isConfirmed: true)
        context.insert(ongoing)
        context.insert(morningCourse)
        context.insert(errand)

        // Jours précédents. Hier : un début à 14:28 tombe dans la zone de doute (écran Doute).
        let doubt: WorkSession = WorkSession(activity: .work, start: day(-1, 14, 28), end: day(-1, 18, 3),
                                             place: nil, source: .gps, isConfirmed: true)
        let earlier: [WorkSession] = [
            doubt,
            WorkSession(activity: .education, start: day(-1, 8, 5), end: day(-1, 11, 58), place: nil, source: .gps),
            WorkSession(activity: .work, start: day(-2, 17, 58), end: day(-2, 21, 2), place: nil, source: .gps),
            WorkSession(activity: .education, start: day(-3, 8, 10), end: day(-3, 12, 0), place: nil, source: .gps),
            WorkSession(activity: .work, start: day(-3, 17, 55), end: day(-3, 21, 0), place: nil, source: .manual),
            WorkSession(activity: .work, start: day(-5, 18, 0), end: day(-5, 21, 5), place: nil, source: .gps),
            WorkSession(activity: .education, start: day(-6, 8, 0), end: day(-6, 12, 3), place: nil, source: .gps)
        ]
        for s in earlier { context.insert(s) }
        // Liens session -> lieu posés seulement une fois tous les objets insérés dans le contexte.
        ongoing.place = taf
        morningCourse.place = cours
        errand.place = courses
        doubt.place = taf
        for s in earlier {
            if s.activity == .education { s.place = cours } else if s.activity == .work { s.place = taf }
        }

        // Employeur, contrat de 13 h par semaine (CDD jusqu'au 9 décembre 2026) et taux horaire
        let employer: Employer = Employer(name: "Supérette du Canal")
        employer.colorHex = "work"
        var startParts: DateComponents = DateComponents()
        startParts.year = 2026
        startParts.month = 9
        startParts.day = 1
        var endParts: DateComponents = DateComponents()
        endParts.year = 2026
        endParts.month = 12
        endParts.day = 9
        let contractStart: Date = calendar.date(from: startParts) ?? today
        // Le contrat de la maquette finit le 9 décembre : passé cette date, les écrans doivent encore montrer un contrat en cours.
        let contractEnd: Date = max(calendar.date(from: endParts) ?? today, calendar.date(byAdding: .day, value: 60, to: today) ?? today)
        let contract: Contract = Contract(kind: .cdd, startDate: contractStart, endDate: contractEnd,
                                          weeklyHours: 13, employer: nil)
        contract.hourlyGrossRate = 12.0
        contract.placeUIDs = [taf.uid]
        context.insert(employer)
        context.insert(contract)
        contract.employer = employer
        context.insert(PayRate(contractUID: contract.uid, effectiveDate: contractStart, hourlyGross: 12.0))

        // Planning : 18:00 à 21:00 au taf plusieurs soirs, dont aujourd'hui
        let planned: [PlannedShift] = [
            PlannedShift(start: day(-3, 18, 0), end: day(-3, 21, 0), activity: .work, placeUID: taf.uid, employerUID: employer.uid),
            PlannedShift(start: day(-2, 18, 0), end: day(-2, 21, 0), activity: .work, placeUID: taf.uid, employerUID: employer.uid),
            PlannedShift(start: day(0, 18, 0), end: day(0, 21, 0), activity: .work, placeUID: taf.uid, employerUID: employer.uid),
            PlannedShift(start: day(1, 18, 0), end: day(1, 21, 0), activity: .work, placeUID: taf.uid, employerUID: employer.uid),
            PlannedShift(start: day(3, 18, 0), end: day(3, 21, 0), activity: .work, placeUID: taf.uid, employerUID: employer.uid),
            PlannedShift(start: day(8, 18, 0), end: day(8, 21, 0), activity: .work, placeUID: taf.uid, employerUID: employer.uid)
        ]
        for p in planned { context.insert(p) }

        // Un congé payé à venir
        context.insert(LeaveEntry(startDay: day(10, 0, 0), endDay: day(11, 0, 0), kindRaw: "paid",
                                  note: "", employerUID: employer.uid))

        // Journal de détection (écrans Diagnostic et Lieu)
        let events: [DetectionEvent] = [
            DetectionEvent(kind: .monitoringStarted, date: ago(minutes: 12 * 60), detail: "3 lieux surveillés"),
            DetectionEvent(kind: .regionEntered, date: ago(minutes: 76), placeName: taf.name, placeUID: taf.uid, accuracyMeters: 18),
            DetectionEvent(kind: .arrivalConfirmed, date: ago(minutes: 74), placeName: taf.name, placeUID: taf.uid,
                           detail: "Arrivée confirmée", accuracyMeters: 12),
            DetectionEvent(kind: .sessionStarted, date: ago(minutes: 74), placeName: taf.name, placeUID: taf.uid),
            DetectionEvent(kind: .ignoredShortVisit, date: ago(minutes: 6 * 60 + 20), placeName: courses.name,
                           placeUID: courses.uid, detail: "Visite courte")
        ]
        for e in events { context.insert(e) }

        try context.save()
        return ScreenSnapshotSeedHandles(tafPlace: taf, coursPlace: cours, ongoingSession: ongoing,
                                         doubtSession: doubt, employer: employer, contract: contract)
    }
}
