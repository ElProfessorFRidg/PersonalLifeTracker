import Foundation
import WidgetKit

struct WidgetSnapshotEntry: TimelineEntry {
    let date: Date
    let content: WidgetContent
    let relevance: TimelineEntryRelevance?

    init(date: Date, content: WidgetContent) {
        self.date = date
        self.content = content
        var score: Float = 10
        if case .ready(let snapshot) = content {
            if snapshot.running != nil {
                score = 100
            } else if snapshot.currentSlot(at: date) != nil {
                score = 80
            } else if let next = snapshot.nextSlot(after: date), next.start.timeIntervalSince(date) < 2 * 3600 {
                score = 60
            }
        }
        self.relevance = TimelineEntryRelevance(score: score)
    }
}

/// Lit l'instantané écrit par l'app. Ne calcule rien d'autre, ne plante jamais : sans aucun passage, le contenu est `.unavailable`.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetSnapshotEntry {
        return WidgetSnapshotEntry(date: Date(), content: .ready(SnapshotProvider.sample(now: Date())))
    }

    func getSnapshot(in context: Context, completion: @escaping (WidgetSnapshotEntry) -> Void) {
        let real: WidgetContent = WidgetSnapshotFile.content()
        // La galerie du système montre un exemple tant que l'app n'a rien écrit.
        if context.isPreview && real == .unavailable {
            completion(placeholder(in: context))
        } else {
            completion(WidgetSnapshotEntry(date: Date(), content: real))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetSnapshotEntry>) -> Void) {
        let now: Date = Date()
        let content: WidgetContent = WidgetSnapshotFile.content()
        if content != .unavailable { WidgetReceipt.save(now) }
        guard case .ready(let snapshot) = content else {
            // L'app recharge les widgets quand elle écrit : une relecture par heure suffit comme filet.
            completion(Timeline(entries: [WidgetSnapshotEntry(date: now, content: content)], policy: .after(now.addingTimeInterval(3600))))
            return
        }
        let dates: [Date] = WidgetTimelinePlan.dates(snapshot: snapshot, now: now, calendar: Calendar.current)
        let entries: [WidgetSnapshotEntry] = dates.map { WidgetSnapshotEntry(date: $0, content: content) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    /// Exemple pour la galerie de widgets du système, jamais présenté comme des vraies données.
    static func sample(now: Date) -> WidgetSnapshot {
        let calendar: Calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: now)
        return WidgetSnapshot(
            generatedAt: now,
            moduleEnabled: true,
            running: WidgetSnapshot.Running(id: UUID(), activityRaw: ActivityType.work.rawValue, placeName: nil,
                                            start: now.addingTimeInterval(-74 * 60), plannedEnd: now.addingTimeInterval(110 * 60)),
            weekStart: today,
            weekEnd: today.addingTimeInterval(7 * 86_400),
            days: [WidgetSnapshot.Day(date: today, workMinutes: 0, studyMinutes: 237)],
            upcoming: [WidgetSnapshot.Slot(start: today.addingTimeInterval(86_400 + 8 * 3600),
                                           end: today.addingTimeInterval(86_400 + 12 * 3600),
                                           activityRaw: ActivityType.education.rawValue)],
            picks: [WidgetPickMoment(from: now, picks: [
                    WidgetPick(moduleID: "availability_planner", title: "Envoie tes dispos", reason: "6 h prévues sur 13 h",
                               symbol: "calendar.badge.checkmark", toneName: "work"),
                    WidgetPick(moduleID: "month_forecast", title: "Ta fin de mois", reason: "Encore 4 créneaux, 20 h",
                               symbol: "chart.line.uptrend.xyaxis", toneName: "work"),
                    WidgetPick(moduleID: "exam_mode", title: "Examen lundi", reason: "Dans 4 jours", symbol: "graduationcap.fill", toneName: "study")])],
            jar: WidgetSnapshot.Jar(name: "Permis", share: 0.42, symbol: "€"),
            exam: WidgetSnapshot.Exam(name: "Bac général", firstDay: today,
                                      path: String(repeating: "ffwffwf", count: 5) + "hhhhhhhhhhhhhh" + String(repeating: "ffwfffw", count: 4) + "fee"),
            bigDays: [("Concert", "music.note", 12), ("Permis", "car.fill", 26), ("Vacances", "airplane", 41)].map { (item: (String, String, Int)) -> WidgetSnapshot.BigDay in
                WidgetSnapshot.BigDay(name: item.0, symbol: item.1, date: calendar.date(byAdding: .day, value: item.2, to: today) ?? today)
            },
            plan: [(0, 18, 21, ActivityType.work), (1, 8, 12, .education), (1, 14, 17, .education), (2, 9, 14, .work), (3, 8, 12, .education), (4, 17, 21, .work), (5, 10, 18, .work)]
                .map { (item: (Int, Int, Int, ActivityType)) -> WidgetSnapshot.Slot in
                    let day: Date = calendar.date(byAdding: .day, value: item.0, to: today) ?? today
                    return WidgetSnapshot.Slot(start: day.addingTimeInterval(Double(item.1) * 3600), end: day.addingTimeInterval(Double(item.2) * 3600),
                                               activityRaw: item.3.rawValue)
                },
            city: sampleCity(today: today, calendar: calendar),
            tasks: [WidgetSnapshot.TodoLine(id: "1", text: "Rendre les clés", day: today, minutes: 18 * 60),
                    WidgetSnapshot.TodoLine(id: "2", text: "Demander mon planning", cue: "En arrivant au taf"),
                    WidgetSnapshot.TodoLine(id: "3", text: "Payer le loyer", day: calendar.date(byAdding: .day, value: 1, to: today))],
            payday: WidgetSnapshot.Payday(dates: [calendar.date(byAdding: .day, value: 12, to: today) ?? today]))
    }

    /// Un mois d'exemple bien rempli.
    private static func sampleCity(today: Date, calendar: Calendar) -> WidgetSnapshot.City {
        let month: Date = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let count: Int = calendar.range(of: .day, in: .month, for: today)?.count ?? 30
        let blocks: [CityBlock] = (0..<count).map { (index: Int) -> CityBlock in
            var one: CityBlock = CityBlock(day: calendar.date(byAdding: .day, value: index, to: month) ?? month, number: index + 1, column: 0, row: 0)
            let isPast: Bool = one.day < today
            if isPast && index % 3 != 1 { one.work = 120 + index * 47 % 300 }
            if isPast && index % 4 == 0 { one.study = 180 }
            if !isPast && index % 2 == 0 { one.planned = 240 }
            one.isLate = index % 2 == 0
            return one
        }
        return WidgetSnapshot.City(month: month, blocks: blocks)
    }
}
