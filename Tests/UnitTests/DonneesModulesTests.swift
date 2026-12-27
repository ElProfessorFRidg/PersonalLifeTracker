import XCTest
@testable import PersonalLifeTracker

/// Règles pures des modules Données et sécurité. Valeurs attendues calculées à la main.
final class DonneesModulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    /// Mardi 17 novembre 2026, midi.
    private let now: Date = nov17(12, 0)

    private func session(_ start: Date, _ end: Date?, source: SessionSource = .manual, confirmed: Bool = true, place: UUID? = nil) -> SessionFact {
        return SessionFact(start: start, end: end, source: source, isConfirmed: confirmed, placeID: place)
    }

    // MARK: Fiabilité

    func testSessionScoreAddsUpItsProblems() {
        let clean: SessionFact = session(nov16(9, 0), nov16(17, 0))
        XCTAssertEqual(DataTrustRules.session(clean, others: [clean], base: .fullHours, now: now, calendar: cal)?.score, 100)
        // Pas confirmée (60) et fin à 17:20 sans choix (moins 30).
        let shaky: SessionFact = session(nov16(9, 0), nov16(17, 20), source: .gps, confirmed: false)
        let report: TrustReport? = DataTrustRules.session(shaky, others: [], base: .fullHours, now: now, calendar: cal)
        XCTAssertEqual(report?.score, 30)
        XCTAssertEqual(report?.reasons.map { $0.text }, ["Pas encore confirmée", "Une heure à choisir"])
        XCTAssertEqual(report?.level, .low)
        XCTAssertEqual(DataTrustRules.session(shaky, others: [], base: .exact, now: now, calendar: cal)?.score, 60)
        XCTAssertNil(DataTrustRules.session(session(nov17(9, 0), nil), others: [], base: .exact, now: now, calendar: cal))
    }

    func testOverlapCostsForty() {
        let a: SessionFact = session(nov16(9, 0), nov16(12, 0))
        let b: SessionFact = session(nov16(11, 0), nov16(14, 0))
        XCTAssertEqual(DataTrustRules.session(a, others: [a, b], base: .fullHours, now: now, calendar: cal)?.score, 60)
    }

    func testPeriodIsWeightedByDurationAndCountsMissingShifts() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(nov16(9, 0), nov16(17, 0)), session(nov17(8, 0), nov17(10, 0), source: .gps, confirmed: false)]
        let week: DateInterval = FactPeriods.week(now, calendar: cal)
        // (480 x 100 + 120 x 60) / 600 = 92
        XCTAssertEqual(DataTrustRules.period(week, facts: facts, now: now, calendar: cal)?.score, 92)
        facts.shifts = [ShiftFact(start: nov16(18, 0), end: nov16(20, 0))]
        // 55 200 / 720 = 76,67
        let report: TrustReport? = DataTrustRules.period(week, facts: facts, now: now, calendar: cal)
        XCTAssertEqual(report?.score, 77)
        XCTAssertEqual(report?.reasons.map { $0.text }, ["1 session à confirmer", "1 créneau de taf prévu sans heures"])
        // En congé ce jour-là : le créneau ne manque plus.
        facts.leaves = [LeaveFact(startDay: nov16(0, 0), endDay: nov16(0, 0))]
        XCTAssertEqual(DataTrustRules.period(week, facts: facts, now: now, calendar: cal)?.score, 92)
        XCTAssertNil(DataTrustRules.period(week, facts: AppFacts(), now: now, calendar: cal))
    }

    func testPlaceNeedsThreeSessionsAndReadsCorrections() {
        let place: UUID = UUID()
        let a: SessionFact = session(nov16(8, 0), nov16(9, 0), source: .gps, place: place)
        let b: SessionFact = session(nov16(10, 0), nov16(11, 0), source: .gps, place: place)
        let c: SessionFact = session(nov16(12, 0), nov16(13, 0), source: .gps, confirmed: false, place: place)
        XCTAssertNil(DataTrustRules.place(place, sessions: [a, b], events: [], now: now))
        // (100 + 100 + 60) / 3 = 86,67
        XCTAssertEqual(DataTrustRules.place(place, sessions: [a, b, c], events: [], now: now)?.score, 87)
        let fix: TrustEvent = TrustEvent(date: nov16(14, 0), kind: .userCorrected, placeID: place, sessionID: a.id)
        // (60 + 100 + 60) / 3 = 73,33
        XCTAssertEqual(DataTrustRules.place(place, sessions: [a, b, c], events: [fix], now: now)?.score, 73)
        let refused: TrustEvent = TrustEvent(date: nov16(14, 0), kind: .entryRejected, placeID: place)
        XCTAssertEqual(DataTrustRules.place(place, sessions: [a, b, c], events: [refused], now: now)?.score, 77)
    }

    /// Des heures ajoutées après coup, avant la première détection, ne font pas passer le lieu pour « Incertain ».
    func testPlaceIsJudgedFromItsFirstDetection() {
        let place: UUID = UUID()
        let old: [SessionFact] = [6, 7, 8, 9].map { (h: Int) -> SessionFact in return session(nov16(h, 0), nov16(h, 30), source: .planning, place: place) }
        XCTAssertNil(DataTrustRules.place(place, sessions: old, events: [], now: now))
        let seen: [SessionFact] = [10, 11, 12].map { (h: Int) -> SessionFact in return session(nov16(h, 0), nov16(h, 30), source: .gps, place: place) }
        XCTAssertEqual(DataTrustRules.place(place, sessions: old + seen, events: [], now: now)?.score, 100)
        // Après elle, une session écrite à la main est une détection ratée : (3 x 100 + 40) / 4.
        let missed: SessionFact = session(nov16(13, 0), nov16(13, 30), source: .manual, place: place)
        XCTAssertEqual(DataTrustRules.place(place, sessions: old + seen + [missed], events: [], now: now)?.score, 85)
    }

    func testSessionIDIsReadFromAnEventDetail() {
        let id: UUID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        XCTAssertEqual(DataTrustRules.sessionID(inDetail: "Correction demandée (session 11111111-2222-3333-4444-555555555555)"), id)
        XCTAssertNil(DataTrustRules.sessionID(inDetail: "Correction demandée"))
    }

    func testBreakInEndsAfterTenConfirmationsOrFourteenDays() {
        let one: SessionFact = session(nov16(9, 0), nov16(10, 0), source: .gps, confirmed: false)
        let young: BreakInState = BreakInRules.state(sessions: [one], events: [], now: now, calendar: cal)
        XCTAssertFalse(young.isFinished)
        XCTAssertEqual(young.questions, [one.id])
        XCTAssertEqual(young.target, 10)
        let old: BreakInState = BreakInRules.state(sessions: [one], events: [], now: makeDate(cal, 2026, 11, 30, 9, 0), calendar: cal)
        XCTAssertTrue(old.isFinished)
        // Une correction sur une seule session : 5 confirmations de plus, et les 14 jours ne suffisent plus.
        let fix: TrustEvent = TrustEvent(date: nov16(11, 0), kind: .userCorrected, placeID: nil, sessionID: one.id)
        let hard: BreakInState = BreakInRules.state(sessions: [one], events: [fix], now: makeDate(cal, 2026, 12, 10, 9, 0), calendar: cal)
        XCTAssertFalse(hard.isFinished)
        XCTAssertEqual(hard.target, 15)
        let ten: [SessionFact] = (0..<10).map { (i: Int) -> SessionFact in session(nov16(i, 0), nov16(i, 30), source: .gps) }
        XCTAssertTrue(BreakInRules.state(sessions: ten, events: [], now: now, calendar: cal).isFinished)
    }

    func testSayingNoCountsInTheBreakInUntilItIsUndone() {
        let one: SessionFact = session(nov16(9, 0), nov16(10, 0), source: .gps)
        let gone: UUID = UUID()
        let no: TrustEvent = TrustEvent(date: nov16(18, 13), kind: .passedBy, placeID: nil, sessionID: gone)
        let state: BreakInState = BreakInRules.state(sessions: [one], events: [no, no], now: now, calendar: cal)
        XCTAssertEqual(state.checked, 2)
        XCTAssertEqual(state.fraction, 0.2, accuracy: 0.001)
        let back: TrustEvent = TrustEvent(date: nov16(9, 0), kind: .passedBy, placeID: nil, sessionID: one.id)
        XCTAssertEqual(BreakInRules.state(sessions: [one], events: [back], now: now, calendar: cal).checked, 1)
        XCTAssertTrue(BreakInRules.state(sessions: [], events: [no], now: now, calendar: cal).hasDetections)
    }

    func testTheScreenSaysWhoValidatedASession() {
        let one: SessionFact = session(nov16(9, 0), nov16(10, 0), source: .gps)
        XCTAssertNil(BreakInRules.origin(of: one, events: []), "le journal ne le dit pas : on ne devine pas")
        let planned: TrustEvent = TrustEvent(date: nov16(10, 0), kind: .departureConfirmed, placeID: one.placeID, isPlanned: true)
        XCTAssertEqual(BreakInRules.origin(of: one, events: [planned]), .planning)
        let mine: TrustEvent = TrustEvent(date: nov16(12, 0), kind: .arrivalConfirmed, placeID: nil, sessionID: one.id)
        XCTAssertEqual(BreakInRules.origin(of: one, events: [planned, mine]), .you)
        let other: TrustEvent = TrustEvent(date: nov16(11, 0), kind: .departureConfirmed, placeID: one.placeID, isPlanned: true)
        XCTAssertNil(BreakInRules.origin(of: one, events: [other]))
    }

    func testReliabilityCenterPutsBlockingProblemsFirst() {
        var i: CenterInput = CenterInput()
        XCTAssertEqual(ReliabilityCenterRules.status(i), .good)
        i.toReview = 2
        XCTAssertEqual(ReliabilityCenterRules.status(i), .watch)
        XCTAssertEqual(ReliabilityCenterRules.actions(i).map { $0.title }, ["2 sessions à vérifier"])
        i.hasAlwaysLocation = false
        XCTAssertEqual(ReliabilityCenterRules.status(i), .fix)
        XCTAssertEqual(ReliabilityCenterRules.actions(i).first?.target, .settings)
        i.placeCount = 0
        i.sessionCount = 3
        i.notificationsAllowed = false
        XCTAssertEqual(ReliabilityCenterRules.actions(i).count, 3)
        XCTAssertEqual(ReliabilityCenterRules.lights(i).map { $0.state }, [.broken, .watch, .broken, .watch, .watch])
        i.backupActive = false
        XCTAssertEqual(ReliabilityCenterRules.lights(i).last?.state, .off)
        XCTAssertEqual(ReliabilityCenterRules.lights(CenterInput()).map { $0.state }, [.good, .good, .good, .good, .off], "rien à sauvegarder")
    }

    // MARK: Dossier, verrou, signaux

    func testBackupFileNameGoesBothWays() {
        let name: String = FolderBackupRules.fileName(nov16(18, 30, 5), calendar: cal)
        XCTAssertEqual(name, "LifeTracker-2026-11-16-183005.json")
        XCTAssertEqual(FolderBackupRules.date(fromFileName: "LifeTracker-2026-11-16-183005.json", calendar: cal), nov16(18, 30, 5))
        XCTAssertNil(FolderBackupRules.date(fromFileName: "vacances.json", calendar: cal))
        XCTAssertEqual(FolderBackupRules.realName(".LifeTracker-2026-11-16-183005.json.icloud"), "LifeTracker-2026-11-16-183005.json")
    }

    func testCleaningKeepsFourteenRecentAndNeverTouchesOtherFiles() {
        var names: [String] = (1...16).map { (d: Int) -> String in "LifeTracker-2026-11-\(d < 10 ? "0" : "")\(d)-080000.json" }
        names.append("LifeTracker-2026-09-30-080000.json")
        names.append("photo.json")
        // Novembre : les 14 plus récentes restent. Septembre : seule de son mois, gardée.
        XCTAssertEqual(FolderBackupRules.toDelete(names, calendar: cal),
                       ["LifeTracker-2026-11-02-080000.json", "LifeTracker-2026-11-01-080000.json"])
    }

    func testBackupIsDueOncePerDay() {
        XCTAssertTrue(FolderBackupRules.isDue(last: nil, now: now, calendar: cal))
        XCTAssertFalse(FolderBackupRules.isDue(last: nov17(0, 5), now: now, calendar: cal))
        XCTAssertTrue(FolderBackupRules.isDue(last: nov16(23, 55), now: now, calendar: cal))
        XCTAssertEqual(FolderBackupRules.age(nov16(23, 55), now: now, calendar: cal), "hier")
    }

    func testLockRespectsTheDelay() {
        XCTAssertFalse(LockPolicy.shouldLock(isOn: false, leftAt: nil, now: now, delay: 0))
        XCTAssertTrue(LockPolicy.shouldLock(isOn: true, leftAt: nil, now: now, delay: 900))
        XCTAssertFalse(LockPolicy.shouldLock(isOn: true, leftAt: nov17(11, 59, 30), now: now, delay: 60))
        XCTAssertTrue(LockPolicy.shouldLock(isOn: true, leftAt: nov17(11, 59, 0), now: now, delay: 60))
        XCTAssertTrue(LockPolicy.shouldLock(isOn: true, leftAt: nov17(13, 0), now: now, delay: 900))
        XCTAssertEqual(LockPolicy.title(delay: 300), "Après 5 min")
    }

    func testSignalDepartureNeedsFiveMinutes() {
        XCTAssertFalse(SignalRules.acceptsDeparture(start: nov17(11, 55, 1), now: now))
        XCTAssertTrue(SignalRules.acceptsDeparture(start: nov17(11, 55, 0), now: now))
        XCTAssertEqual(SignalRules.note(signal: " Wi-Fi "), "Signal : Wi-Fi")
        XCTAssertEqual(SignalRules.note(signal: nil), "Signal de Raccourcis")
        XCTAssertEqual(IntentDialogs.arrivalIgnored(activity: .work, since: nov16(17, 56), calendar: cal), "Déjà noté : Taf depuis 17:56.")
    }

    // MARK: Journal scellé

    func testHashMatchesTheKnownVector() {
        XCTAssertEqual(DonneesHash.sha256("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(DonneesHash.short("ba7816bf8f01cfea414140de"), "ba78 16bf 8f01 cfea")
    }

    func testChainGrowsAndDetectsAnEdit() {
        var a: SessionFact = session(nov16(9, 0), nov16(17, 0))
        let b: SessionFact = session(nov17(8, 0), nov17(10, 0))
        let waiting: SessionFact = session(nov17(10, 0), nov17(11, 0), source: .gps, confirmed: false)
        XCTAssertEqual(TamperChain.verify(TamperLog()), .empty)
        let first: TamperLog = TamperChain.sealed(TamperLog(), sessions: [a, b, waiting], now: now)
        XCTAssertEqual(TamperChain.verify(first), .intact(count: 2))
        XCTAssertEqual(TamperChain.sealed(first, sessions: [a, b, waiting], now: now), first)

        a.end = nov16(18, 0)
        let second: TamperLog = TamperChain.sealed(first, sessions: [a], now: now)
        XCTAssertEqual(second.entries.map { $0.kind }, [.session, .session, .correction, .removal])
        XCTAssertEqual(TamperChain.verify(second), .intact(count: 4))
        XCTAssertTrue(TamperChain.contains(second, fingerprint: DonneesHash.short(first.entries[1].hash)))
        XCTAssertFalse(TamperChain.contains(second, fingerprint: "abcd"))

        var forged: TamperLog = second
        forged.entries[1].payload = "autre chose"
        XCTAssertEqual(TamperChain.verify(forged), .broken(line: 2))
        forged = second
        forged.entries.remove(at: 0)
        XCTAssertEqual(TamperChain.verify(forged), .broken(line: 1))
    }

    // MARK: Relevé

    func testProofReportListsWorkOnlyWithBothTotals() {
        var facts: AppFacts = AppFacts()
        var study: SessionFact = session(nov16(18, 0), nov16(19, 0))
        study.activity = .education
        facts.sessions = [session(nov16(9, 4), nov16(17, 10)), study, session(nov17(8, 0), nov17(10, 0), source: .gps, confirmed: false)]
        let month: DateInterval = FactPeriods.month(now, calendar: cal)
        let all: ProofReport = ProofRules.report(facts: facts, interval: month, onlyConfirmed: false, showPlaces: true, now: now, calendar: cal)
        XCTAssertEqual(all.title, "Heures de travail du 01/11/2026 au 30/11/2026")
        XCTAssertEqual(all.countedMinutes, 600)
        XCTAssertEqual(all.exactMinutes, 606)
        XCTAssertEqual(all.unconfirmed, 1)
        XCTAssertEqual(all.rows.first, ProofRow(day: "16/11/2026", hours: "09:04 - 17:10", exact: "8 h 06", counted: "8 h", source: "Saisie à la main", place: ""))
        XCTAssertEqual(all.rows.last?.source, "Détectée, non confirmée")
        XCTAssertEqual(all.fingerprint.count, 64)
        let confirmed: ProofReport = ProofRules.report(facts: facts, interval: month, onlyConfirmed: true, showPlaces: true, now: now, calendar: cal)
        XCTAssertEqual(confirmed.rows.count, 1)
        XCTAssertNotEqual(confirmed.fingerprint, all.fingerprint)
        let pdf: Data = ProofPDF.data(all, name: "Camille", now: now, calendar: cal)
        XCTAssertEqual(String(decoding: pdf.prefix(4), as: UTF8.self), "%PDF")
    }

    // MARK: Questions

    private func askFacts() -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(nov16(9, 0), nov16(17, 0))]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2026, 11, 18, 17, 0), end: makeDate(cal, 2026, 11, 18, 21, 0))]
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), hourlyGross: 12.5)]
        return facts
    }

    private func ask(_ question: String, _ facts: AppFacts) -> AskAnswer {
        return AskRules.answer(question, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testQuestionsAreAnsweredFromTheFacts() {
        let facts: AppFacts = askFacts()
        XCTAssertEqual(ask("Combien j'ai bossé cette semaine ?", facts).text, "8 h de taf cette semaine.")
        XCTAssertEqual(ask("Combien j'ai bossé en octobre ?", facts).text, "J'ai aucune heure de taf notée en octobre 2026.")
        XCTAssertEqual(ask("Je bosse quand ?", facts).text, "Ton prochain créneau de taf : mercredi 18 novembre, de 17:00 à 21:00.")
        XCTAssertEqual(ask("Combien j'ai gagné ce mois-ci ?", facts).text, "Environ 100 € brut ce mois-ci.")
        XCTAssertEqual(ask("Je bosse demain ?", facts).text, "Mercredi 18 novembre : de 17:00 à 21:00.")
        XCTAssertEqual(ask("Combien de lundis cette année ?", facts).text, "1 lundi travaillé cette année.")
    }

    /// Lundi 16 novembre fait, mercredi 18 et mercredi 25 prévus, contrat de 12 h.
    func testQuestionsAboutWhatComesNextAreNotAnsweredWithThePast() {
        var facts: AppFacts = askFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 12, hourlyGross: 12.5)]
        facts.shifts.append(ShiftFact(start: makeDate(cal, 2026, 11, 25, 9, 0), end: makeDate(cal, 2026, 11, 25, 12, 0)))
        XCTAssertEqual(ask("Combien d'heures il me reste cette semaine ?", facts).text, "Encore 4 h prévues cette semaine.")
        XCTAssertEqual(ask("Je bosse combien d'heures la semaine prochaine ?", facts).text, "3 h de taf prévues la semaine prochaine.")
        XCTAssertEqual(ask("C'est quoi mon planning de la semaine prochaine ?", facts).text, "Mercredi 25 novembre : de 09:00 à 12:00")
        XCTAssertEqual(ask("Combien de temps je bosse mercredi ?", facts).text, "4 h de taf prévues mercredi 18 novembre.")
        XCTAssertEqual(ask("Combien je vais gagner ce mois-ci ?", facts).text, "Environ 187 € brut ce mois-ci, avec ton planning.")
        XCTAssertEqual(ask("Je bosse le 25 ?", facts).text, "Mercredi 25 novembre : de 09:00 à 12:00.")
        XCTAssertEqual(ask("Je bosse à Noël ?", facts).text, "Rien de prévu en taf vendredi 25 décembre.")
        XCTAssertEqual(ask("Je suis libre mercredi ?", facts).text, "Pas toute la journée : taf de 17:00 à 21:00.")
    }

    func testQuestionsAboutTheContractAndTheMonth() {
        var facts: AppFacts = askFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 6, hourlyGross: 12.5)]
        XCTAssertEqual(ask("Combien d'heures dans mon contrat ?", facts).text, "6 h par semaine dans ton contrat.")
        XCTAssertEqual(ask("Je suis payé combien de l'heure ?", facts).text, "12 € brut de l'heure.")
        XCTAssertEqual(ask("Combien d'heures sup ce mois-ci ?", facts).text, "2 h au-dessus de ton contrat ce mois-ci.")
        XCTAssertEqual(ask("Combien j'ai bossé depuis septembre ?", facts).text, "8 h de taf depuis le mardi 1er septembre.")
        XCTAssertEqual(ask("Et la semaine dernière ?", facts).text, "J'ai aucune heure de taf notée la semaine dernière.")
        XCTAssertEqual(ask("C'est quand la paie ?", facts).text, "Je connais pas ton jour de paie. Note-le dans l'outil Date de paie.")
        let known: AskAnswer = AskRules.answer("C'est quand la paie ?", facts: facts, now: now, calendar: cal, payday: makeDate(cal, 2026, 11, 30, 0, 0), money: { "\($0)" })
        XCTAssertTrue(known.text.hasPrefix("Ta paie : lundi 30 novembre, dans 13 jours."), known.text)
    }

    /// Les questions prêtes de Siri doivent toujours avoir une réponse.
    func testSiriQuestionsAreUnderstood() {
        for item in QuickQuestion.allCases { XCTAssertTrue(ask(item.question, askFacts()).understood, item.rawValue) }
        XCTAssertEqual(ask(QuickQuestion.nextShift.question, askFacts()).text, "Ton prochain créneau de taf : mercredi 18 novembre, de 17:00 à 21:00.")
    }

    func testUnknownQuestionsAreAdmitted() {
        let facts: AppFacts = askFacts()
        // La météo n'est pas dans l'app : c'est dit, avec des mots à elle.
        XCTAssertEqual(ask("Il fait beau ?", facts).text, "J'ai pas la météo.")
        XCTAssertEqual(ask("Combien j'ai mangé ?", facts), AskRules.unknown)
        XCTAssertEqual(ask("", facts), AskRules.unknown)
        for text in AskRules.suggestions { XCTAssertTrue(ask(text, facts).understood, text) }
    }

    func testGlossaryFindsTheLongestTerm() {
        XCTAssertEqual(Glossary.find(in: "C'est quoi le net imposable ?")?.title, "Net imposable")
        XCTAssertTrue(Glossary.search("COMPLEMENTAIRES").contains(where: { $0.title == "Heures complémentaires" }))
        XCTAssertTrue(Glossary.search("zzz").isEmpty)
        XCTAssertEqual(Set(Glossary.terms.map { $0.title }).count, Glossary.terms.count)
    }

    // MARK: Corrections dictées

    private func parse(_ text: String, _ sessions: [SessionFact]) -> VoiceResult {
        var facts: AppFacts = AppFacts()
        facts.sessions = sessions
        return VoiceRules.parse(text, facts: facts, now: now, calendar: cal)
    }

    private func change(_ result: VoiceResult) -> VoiceChange? {
        if case .change(let c) = result { return c }
        return nil
    }

    func testVoiceMovesTheEndOfTheNamedDay() {
        let s: SessionFact = session(nov16(9, 0), nov16(17, 0))
        let c: VoiceChange? = change(parse("J'ai fini à 18 h 30 hier", [s]))
        XCTAssertEqual(c?.action, .setEnd(nov16(18, 30)))
        XCTAssertEqual(c?.sessionID, s.id)
        XCTAssertEqual(c?.summary, "Je mets la fin de ta session de taf du lundi 16 novembre à 18:30 ?")
        XCTAssertEqual(change(parse("j'ai commencé à 8h15 hier", [s]))?.action, .setStart(nov16(8, 15)))
    }

    func testVoiceAsksWhenTwoReadingsAreCredible() {
        let s: SessionFact = session(nov16(8, 0), nov16(12, 0))
        guard case .choose(_, let options) = parse("J'ai fini à 9 h hier", [s]) else { return XCTFail("deux choix attendus") }
        XCTAssertEqual(options.map { $0.action }, [.setEnd(nov16(9, 0)), .setEnd(nov16(21, 0))])
        XCTAssertEqual(change(parse("J'ai fini à 9 h du soir hier", [s]))?.action, .setEnd(nov16(21, 0)))
    }

    func testVoiceCreatesNotesAndRefusesTheImpossible() {
        let saturday: Date = makeDate(cal, 2026, 11, 14, 9, 0)
        XCTAssertEqual(change(parse("J'ai bossé de 9 h à 17 h samedi", []))?.action,
                       .create(start: saturday, end: makeDate(cal, 2026, 11, 14, 17, 0), activity: .work))
        let s: SessionFact = session(nov16(9, 0), nov16(17, 0))
        XCTAssertEqual(change(parse("Ajoute une note : Rush à midi", [s]))?.action, .note("Rush à midi"))
        XCTAssertEqual(change(parse("C'était des courses", [s]))?.action, .activity(.shopping))
        XCTAssertNil(change(parse("J'ai bossé de 9 h à 17 h hier", [s])))
        XCTAssertEqual(parse("bla bla", [s]), .failure(VoiceRules.help))
        XCTAssertNil(change(parse("J'ai fini à 23 h aujourd'hui", [session(nov17(9, 0), nil)])))
    }

    func testVoiceRemovesASessionAndMovesByMinutes() {
        let s: SessionFact = session(nov16(9, 0), nov16(17, 0))
        XCTAssertEqual(change(parse("J'ai pas bossé hier", [s]))?.action, .delete)
        XCTAssertEqual(change(parse("Supprime ma session de lundi", [s]))?.sessionID, s.id)
        XCTAssertEqual(change(parse("J'ai fini 20 minutes plus tard hier", [s]))?.action, .setEnd(nov16(17, 20)))
        XCTAssertEqual(change(parse("J'ai commencé une demi-heure plus tôt hier", [s]))?.action, .setStart(nov16(8, 30)))
        XCTAssertEqual(change(parse("J'ai fini à 18 h 30 le 16", [s]))?.action, .setEnd(nov16(18, 30)))
        XCTAssertNil(change(parse("J'ai pas bossé hier", [])))
    }

    func testVoiceCorrectsBothHoursOfAKnownSession() {
        let s: SessionFact = session(nov16(9, 0), nov16(17, 0))
        for text in ["hier c'était 10h-19h", "je suis arrivé à 10h hier et parti à 19h", "lundi 10h 19h"] {
            let c: VoiceChange? = change(parse(text, [s]))
            XCTAssertEqual(c?.action, .setRange(start: nov16(10, 0), end: nov16(19, 0)), text)
            XCTAssertEqual(c?.sessionID, s.id, text)
        }
        // Deux sessions sous ces heures : impossible de savoir laquelle.
        XCTAssertNil(change(parse("hier 8h-19h", [session(nov16(9, 0), nov16(12, 0)), session(nov16(14, 0), nov16(17, 0))])))
    }

    func testVoiceKeepsThePause() {
        let c: VoiceChange? = change(parse("J'ai bossé hier de 9h à 17h avec 1h de pause", []))
        XCTAssertEqual(c?.action, .create(start: nov16(9, 0), end: nov16(17, 0), activity: .work))
        XCTAssertEqual(c?.pauseMinutes, 60)
        XCTAssertEqual(c?.summary, "J'ajoute une session de taf le lundi 16 novembre, de 09:00 à 17:00, avec 1 h de pause ?")
        XCTAssertEqual(change(parse("hier 9h-17h, 30 min de pause", []))?.pauseMinutes, 30)
    }

    func testVoiceAddsTimeAndRemovesASickDay() {
        let s: SessionFact = session(nov16(9, 0), nov16(17, 0))
        XCTAssertEqual(change(parse("j'ai fait 2h de plus hier", [s]))?.action, .setEnd(nov16(19, 0)))
        XCTAssertEqual(change(parse("30 minutes de moins hier", [s]))?.action, .setEnd(nov16(16, 30)))
        XCTAssertEqual(change(parse("j'étais malade hier", [s]))?.action, .delete)
        XCTAssertEqual(change(parse("supprime hier", [s]))?.action, .delete)
        XCTAssertEqual(parse("20 minutes plus tard hier", [s]), .failure(VoiceRules.help))
    }

    // MARK: Accueil

    func testNudgesSpeakOnlyWhenUseful() {
        var facts: AppFacts = AppFacts()
        facts.sessions = (0..<5).map { (i: Int) -> SessionFact in session(nov16(i * 2, 0), nov16(i * 2 + 1, 0)) }
        let active: Set<String> = ["data_trust", "folder_backup", "break_in"]
        let none: BackupNudgeState = BackupNudgeState(hasFolder: false, lastSuccess: nil)
        let fresh: BackupNudgeState = BackupNudgeState(hasFolder: true, lastSuccess: nov16(20, 0))
        XCTAssertEqual(DonneesNudges.all(facts: facts, active: active, backup: none, now: now, calendar: cal).map { $0.id }, ["folder_backup-setup"])
        XCTAssertTrue(DonneesNudges.all(facts: facts, active: active, backup: fresh, now: now, calendar: cal).isEmpty)
        facts.sessions[0].isConfirmed = false
        let lastDay: Date = makeDate(cal, 2026, 11, 30, 10, 0)
        let sealed: BackupNudgeState = BackupNudgeState(hasFolder: true, lastSuccess: lastDay)
        let end: [ModuleNudge] = DonneesNudges.all(facts: facts, active: active, backup: sealed, now: lastDay, calendar: cal)
        XCTAssertEqual(end.map { $0.id }, ["data_trust-2026-11"])
        XCTAssertEqual(end.first?.message, "Avant d'envoyer tes heures de novembre.")
        XCTAssertTrue(DonneesNudges.all(facts: facts, active: [], backup: none, now: lastDay, calendar: cal).isEmpty)
    }

    // MARK: Textes de date et pluriels

    func testFirstOfMonthReadsPremier() {
        XCTAssertEqual(DonneesText.ordinal("vendredi 1 janvier"), "vendredi 1er janvier")
        XCTAssertEqual(DonneesText.ordinal("du 1 au 7 mars"), "du 1er au 7 mars")
        XCTAssertEqual(DonneesText.ordinal("1 nov."), "1er nov.")
        // Ni « 21 » ni une durée ne changent.
        XCTAssertEqual(DonneesText.ordinal("samedi 21 novembre"), "samedi 21 novembre")
        XCTAssertEqual(DonneesText.ordinal("1 h 30"), "1 h 30")
    }

    func testPluralStartsAtTwo() {
        XCTAssertEqual(DonneesText.plural(0, "lieu", "lieux"), "0 lieu")
        XCTAssertEqual(DonneesText.plural(1, "lieu", "lieux"), "1 lieu")
        XCTAssertEqual(DonneesText.plural(2, "lieu", "lieux"), "2 lieux")
    }

    func testLeaveRangeIsShort() {
        // Le format suit le fuseau du téléphone : dates créées dans le même.
        let local: Calendar = Calendar.current
        let first: Date = makeDate(local, 2027, 1, 1, 12, 0)
        let second: Date = makeDate(local, 2027, 1, 2, 12, 0)
        XCTAssertEqual(CongesFormat.range(start: first, end: first, calendar: local), CongesFormat.date(first))
        let range: String = CongesFormat.range(start: first, end: second, calendar: local)
        XCTAssertEqual(range.components(separatedBy: "2027").count, 2)
        XCTAssertFalse(range.hasPrefix("du "))
    }

    func testDefaultPinnedToolsExist() {
        let ids: [String] = PinnedTools.defaultRaw.split(separator: ",").map { String($0) }
        XCTAssertEqual(ids.count, 4)
        for id in ids {
            XCTAssertEqual(ModuleRegistry.definition(for: id)?.isAvailable, true, id)
        }
    }

    /// La veille à 23 h 50 reste « hier », même dix minutes avant.
    func testNearDays() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 5, 0, 5)
        XCTAssertEqual(DonneesText.nearDay(makeDate(cal, 2027, 1, 5, 21, 0), now: now, calendar: cal), "aujourd'hui")
        XCTAssertEqual(DonneesText.nearDay(makeDate(cal, 2027, 1, 4, 23, 50), now: now, calendar: cal), "hier")
        XCTAssertEqual(DonneesText.nearDay(makeDate(cal, 2027, 1, 6, 9, 0), now: now, calendar: cal), "demain")
        XCTAssertEqual(DonneesText.nearDay(makeDate(cal, 2027, 1, 8, 9, 0), now: now, calendar: cal), "vendredi 8 janvier")
    }
}
