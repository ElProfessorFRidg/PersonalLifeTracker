import Foundation
import SwiftData
import UserNotifications

/// Résultat d'une tentative d'envoi.
enum DetectionNotifyOutcome: Equatable {
    case queued(body: String)
    case skipped(reason: String)
}

/// Session à corriger demandée depuis une notification : l'Accueil l'ouvre dès qu'il est affiché.
struct PendingCorrectionStore {
    static let changed: Notification.Name = Notification.Name("plt.pendingCorrectionChanged")
    static let key: String = "plt.pendingCorrectionSessionUID"
    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    var sessionUID: UUID? {
        guard let text = defaults.string(forKey: PendingCorrectionStore.key) else { return nil }
        return UUID(uuidString: text)
    }

    func set(_ uid: UUID) {
        defaults.set(uid.uuidString, forKey: PendingCorrectionStore.key)
        NotificationCenter.default.post(name: PendingCorrectionStore.changed, object: nil)
    }

    func clear() {
        defaults.removeObject(forKey: PendingCorrectionStore.key)
    }
}

/// Notifications locales de détection (section 45) : "Oui, c'est bon", l'heure à compter dans la zone de doute, et "Corriger".
/// Tout sauf "Corriger" marche sans ouvrir l'app.
@MainActor
final class DetectionNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let confirmActionID: String = "plt.action.confirm"
    static let correctActionID: String = "plt.action.correct"
    private static let sentDatesKey: String = "plt.notifications.sentDates"

    private let container: ModelContainer
    private let defaults: UserDefaults
    private let center: UNUserNotificationCenter
    private let calendarProvider: () -> Calendar

    init(container: ModelContainer,
         defaults: UserDefaults = UserDefaults.standard,
         center: UNUserNotificationCenter = UNUserNotificationCenter.current(),
         calendarProvider: @escaping () -> Calendar = { Calendar.current }) {
        self.container = container
        self.defaults = defaults
        self.center = center
        self.calendarProvider = calendarProvider
        super.init()
    }

    var pendingCorrection: PendingCorrectionStore {
        return PendingCorrectionStore(defaults: defaults)
    }

    /// À appeler au lancement, avant la fin du démarrage de l'app (le delegate doit exister quand une action arrive).
    func install() {
        center.delegate = self
        let confirm = UNNotificationAction(identifier: DetectionNotifier.confirmActionID,
                                           title: "Oui, c'est bon", options: [])
        let correct = UNNotificationAction(identifier: DetectionNotifier.correctActionID,
                                           title: "Corriger", options: [.foreground])
        var categories: Set<UNNotificationCategory> = [
            UNNotificationCategory(identifier: DetectionNotificationRules.confirmCategory, actions: [confirm, correct],
                                   intentIdentifiers: [], options: [])
        ]
        categories.insert(UNNotificationCategory(identifier: DetectionNotificationRules.noticeCategory, actions: [correct],
                                                 intentIdentifiers: [], options: []))
        for hour in 0..<24 {
            let titles = DetectionNotificationRules.hourTitles(hour: hour)
            let before = UNNotificationAction(identifier: DetectionNotificationRules.hourBeforeActionID, title: titles.before, options: [])
            let after = UNNotificationAction(identifier: DetectionNotificationRules.hourAfterActionID, title: titles.after, options: [])
            categories.insert(UNNotificationCategory(identifier: DetectionNotificationRules.doubtCategory(hour: hour),
                                                     actions: [before, after, correct], intentIdentifiers: [], options: []))
        }
        categories.insert(MissedShiftReminder.notificationCategory)
        for late in LateEndReminder.notificationCategories { categories.insert(late) }
        center.setNotificationCategories(categories)
    }

    // MARK: Envoi

    private func sentDates() -> [Date] {
        let raw: [Double] = (defaults.array(forKey: DetectionNotifier.sentDatesKey) as? [Double]) ?? []
        return raw.map { Date(timeIntervalSince1970: $0) }
    }

    private func remember(_ date: Date) {
        var raw: [Double] = (defaults.array(forKey: DetectionNotifier.sentDatesKey) as? [Double]) ?? []
        raw.append(date.timeIntervalSince1970)
        if raw.count > 60 { raw = Array(raw.suffix(60)) }
        defaults.set(raw, forKey: DetectionNotifier.sentDatesKey)
    }

    /// Programme la notification d'une borne si les limites le permettent. Un identifiant par session et par borne :
    /// un doublon remplace l'ancienne notification au lieu de s'ajouter.
    func notify(kind: DetectionNotificationKind, sessionUID: UUID, placeName: String, placeType: PlaceType,
                bound: Date, notice: DetectionNotice = .question(planned: nil), now: Date = Date()) -> DetectionNotifyOutcome {
        let calendar: Calendar = calendarProvider()
        QuoBackgroundReminders.sessionBoundDetected(kind: kind, placeType: placeType, bound: bound,
                                                    context: container.mainContext, now: now, calendar: calendar)
        let verdict: DetectionNotificationRules.Verdict = DetectionNotificationRules.verdict(
            now: now, sentDates: sentDates(), calendar: calendar,
            preferences: NotificationPreferencesStore(defaults: defaults).effective(), kind: kind,
            isOnVacation: VacationPauseStore(defaults: defaults).isPaused(now: now))
        switch verdict {
        case .mutedType:
            return .skipped(reason: "ce type de notification est coupé")
        case .vacation:
            return .skipped(reason: "mode vacances")
        case .quietHours:
            return .skipped(reason: "heures silencieuses")
        case .dailyLimitReached:
            return .skipped(reason: "maximum quotidien atteint")
        case .send:
            break
        }
        let asksHour: Bool = AppSettings(defaults: defaults).calculationBase == .fullHours
        let text: DetectionNotificationText
        var inDoubt: Bool = asksHour && DetectionNotificationRules.isInDoubtZone(bound, calendar: calendar)
        var category: String = DetectionNotificationRules.category(for: bound, asksHour: asksHour, calendar: calendar)
        switch notice {
        case .question(let planned):
            text = DetectionNotificationRules.text(kind: kind, placeName: placeName, placeType: placeType, bound: bound,
                                                   planned: planned, asksHour: asksHour, calendar: calendar)
        case .asPlanned(let start, let end, let planned):
            text = DetectionNotificationRules.plannedText(kind: kind, placeName: placeName, placeType: placeType, start: start, end: end,
                                                          planned: planned, calendar: calendar)
            inDoubt = false
            category = DetectionNotificationRules.noticeCategory
        case .missed(let seenAt):
            text = DetectionNotificationRules.missedText(kind: kind, placeName: placeName, placeType: placeType, bound: bound,
                                                         seenAt: seenAt, calendar: calendar)
        }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = UNNotificationSound.default
        content.categoryIdentifier = category
        content.userInfo = ["sessionUID": sessionUID.uuidString, "kind": kind.rawValue, "doubt": inDoubt]
        let identifier: String = "plt.\(kind.rawValue).\(sessionUID.uuidString)"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        center.add(request) { _ in }
        NotificationHistoryStore(defaults: defaults).record(id: identifier, type: kind.rawValue, date: now)
        remember(now)
        return .queued(body: text.body)
    }

    // MARK: Réponses

    private func session(with uid: UUID) -> WorkSession? {
        let context: ModelContext = container.mainContext
        let all: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>())) ?? []
        return all.first { $0.uid == uid }
    }

    /// Une notification ouverte ou utilisée n'est pas « ignorée » (section 123).
    func noteResponse(identifier: String, date: Date) {
        let history: NotificationHistoryStore = NotificationHistoryStore(defaults: defaults)
        if let type = PendingReminder(id: identifier, date: date).type {
            history.record(id: identifier, type: type, date: date)
        }
        history.markAnswered(id: identifier)
    }

    func handleResponse(actionID: String, sessionUIDText: String?, kind: DetectionNotificationKind?, isDoubt: Bool) {
        guard let text = sessionUIDText, let uid = UUID(uuidString: text) else { return }
        switch actionID {
        case DetectionNotifier.confirmActionID, DetectionNotificationRules.hourBeforeActionID, DetectionNotificationRules.hourAfterActionID:
            answer(uid, actionID: actionID, kind: kind)
        case DetectionNotifier.correctActionID:
            askCorrection(uid)
        default:
            // Le tap simple ouvre l'app : on ouvre la session seulement s'il reste une heure à choisir.
            if actionID == UNNotificationDefaultActionIdentifier && isDoubt { askCorrection(uid) }
        }
    }

    /// Même effet que la réponse dans l'app : la session est confirmée, l'app apprend, la question ne revient pas, les widgets suivent.
    private func answer(_ uid: UUID, actionID: String, kind: DetectionNotificationKind?) {
        guard let s = session(with: uid) else { return }
        let bound: Date? = kind == .departure ? s.endDate : s.startDate
        var hour: Date? = bound.flatMap { DetectionNotificationRules.chosenHour(actionID: actionID, bound: $0, calendar: s.calendar) }
        // En base exacte, « Oui » retient l'heure exacte : la zone de doute ne pose plus de question.
        if actionID == DetectionNotifier.confirmActionID, let exact = bound, AppSettings(defaults: defaults).calculationBase == .exact,
           DetectionNotificationRules.isInDoubtZone(exact, calendar: s.calendar) {
            hour = exact
        }
        if let kept = hour {
            if kind == .departure { s.chosenEnd = kept } else { s.chosenStart = kept }
        }
        s.isConfirmed = true
        let context: ModelContext = container.mainContext
        context.insert(DetectionEvent(kind: .arrivalConfirmed, placeName: s.place?.name, placeUID: s.place?.uid,
                                      detail: "Confirmé depuis la notification (session \(uid.uuidString))"))
        context.saveOrReport()
        HabitLearning.recordFeedback(for: s, store: HabitStore.shared)
        NotificationCoordinator.sessionAnswered(uid, defaults: defaults)
        NowPostponeStore(defaults: defaults).clear(uid)
        LiveActivityService.sessionDidChange()
    }

    private func askCorrection(_ uid: UUID) {
        pendingCorrection.set(uid)
        let context: ModelContext = container.mainContext
        let place: Place? = session(with: uid)?.place
        context.insert(DetectionEvent(kind: .userCorrected, placeName: place?.name, placeUID: place?.uid,
                                      detail: "Correction demandée depuis la notification (session \(uid.uuidString))"))
        context.saveOrReport()
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let actionID: String = response.actionIdentifier
        let identifier: String = response.notification.request.identifier
        let date: Date = response.notification.date
        let uidText: String? = response.notification.request.content.userInfo["sessionUID"] as? String
        let kindText: String? = response.notification.request.content.userInfo["kind"] as? String
        let doubt: Bool = (response.notification.request.content.userInfo["doubt"] as? Bool) ?? false
        let shiftInfo: [String: String]? = MissedShiftReminder.info(response.notification.request.content)
        let lateInfo: [String: String]? = LateEndReminder.info(response.notification.request.content)
        Task { @MainActor in
            self.noteResponse(identifier: identifier, date: date)
            if let info = shiftInfo {
                MissedShiftReminder.answer(actionID: actionID, info: info, context: self.container.mainContext)
            }
            if let info = lateInfo {
                LateEndReminder.answer(actionID: actionID, info: info, context: self.container.mainContext)
            }
            if actionID == UNNotificationDefaultActionIdentifier, let screen = PendingReminder.screen(for: identifier) {
                AppEntry.shared.openedModule = OpenedModule(id: screen)
            }
            self.handleResponse(actionID: actionID, sessionUIDText: uidText,
                                kind: kindText.flatMap { DetectionNotificationKind(rawValue: $0) }, isDoubt: doubt)
            completionHandler()
        }
    }
}
