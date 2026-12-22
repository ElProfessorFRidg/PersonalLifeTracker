import Foundation

/// Calcul pur des rappels du groupe École (au plus 5). Pendant les examens, on se tait.
enum EcoleReminders {
    static let limit: Int = 5

    static func isQuiet(_ date: Date, snapshot: EcoleSnapshot, active: Set<String>, calendar: Calendar) -> Bool {
        if !active.contains("exam_mode") { return false }
        return ExamModeRules.isActive(snapshot.examPeriod, now: date, calendar: calendar)
    }

    /// La veille à 20:00 de chaque prochaine nuit courte.
    static func shortNights(slots: [ShortNightSlot], snapshot: EcoleSnapshot, active: Set<String>,
                            now: Date, calendar: Calendar) -> [ModuleReminder] {
        var result: [ModuleReminder] = []
        var cursor: Date = now
        for _ in 0..<40 {
            if result.count >= limit { break }
            guard let night = ShortNightRules.nextNight(now: cursor, slots: slots,
                                                        thresholdMinutes: snapshot.nightThresholdMinutes,
                                                        calendar: calendar) else { break }
            cursor = night.nextStart
            guard night.isShort,
                  let fire = ShortNightRules.notificationDate(for: night, now: now, calendar: calendar),
                  !isQuiet(fire, snapshot: snapshot, active: active, calendar: calendar) else { continue }
            result.append(ModuleReminder(key: SchoolCalendarRules.dayText(night.nextStart, calendar: calendar), date: fire,
                                         title: ShortNightRules.title,
                                         body: ShortNightRules.message(night, calendar: calendar)))
        }
        return result
    }

    /// Trajet estimé sans réseau : depuis le domicile à vol d'oiseau, sinon la durée par défaut.
    static func offlineSeconds(to placeUID: UUID, places: [PlaceFact], settings: TravelSettings) -> Int {
        let mode: TravelMode = settings.mode(for: placeUID)
        var meters: Double? = nil
        if let home = places.first(where: { $0.type == .domicile }),
           let target = places.first(where: { $0.id == placeUID }) {
            meters = TravelDepartureRules.straightLineMeters(fromLatitude: home.latitude, fromLongitude: home.longitude,
                                                             toLatitude: target.latitude, toLongitude: target.longitude)
        }
        return TravelDepartureRules.resolve(mapKitSeconds: nil, distanceMeters: meters, mode: mode,
                                            fallbackMinutes: settings.fallbackMinutes).seconds
    }

    /// Rappel à l'heure de départ. `known` : durées calculées avec Plans, par début de créneau.
    static func travel(shifts: [TravelShift], places: [PlaceFact], known: [Date: Int], snapshot: EcoleSnapshot,
                       active: Set<String>, now: Date, calendar: Calendar) -> [ModuleReminder] {
        var result: [ModuleReminder] = []
        for shift in shifts where shift.start > now {
            if result.count >= limit { break }
            if !snapshot.travel.notifies(for: shift.placeUID) { continue }
            let seconds: Int = known[shift.start]
                ?? offlineSeconds(to: shift.placeUID, places: places, settings: snapshot.travel)
            let departure: Date = TravelDepartureRules.departure(shiftStart: shift.start, travelSeconds: seconds,
                                                                 marginMinutes: snapshot.travel.marginMinutes)
            if departure <= now || isQuiet(departure, snapshot: snapshot, active: active, calendar: calendar) { continue }
            result.append(ModuleReminder(key: "\(Int(shift.start.timeIntervalSince1970))", date: departure,
                                         title: "Pars maintenant",
                                         body: TravelDepartureRules.notificationBody(
                                            departure: departure, travelSeconds: seconds, shiftStart: shift.start,
                                            activity: shift.activity, calendar: calendar)))
        }
        return result
    }
}
