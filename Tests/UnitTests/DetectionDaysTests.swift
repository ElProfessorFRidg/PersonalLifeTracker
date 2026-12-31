import XCTest
@testable import PersonalLifeTracker

/// Des journées entières avec un iPhone distrait : entrées et sorties perdues, doublées, en retard. Le moteur reste cohérent.
final class DetectionDaysTests: XCTestCase {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z: UInt64 = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private let home: DetectionPlace = DetectionPlace(uid: UUID(), name: "Maison", type: .domicile)
    private let shop: DetectionPlace = DetectionPlace(uid: UUID(), name: "Magasin", type: .taf)
    private let school: DetectionPlace = DetectionPlace(uid: UUID(), name: "Lycée", type: .cours)
    private let market: DetectionPlace = DetectionPlace(uid: UUID(), name: "Marché", type: .courses)

    private struct Day {
        var sessions: [(place: UUID, start: Date, end: Date?)] = []
        var problems: [String] = []
    }

    /// `loss` : part des événements perdus, en pour cent.
    private func live(seed: UInt64, loss: Int) -> (day: Day, stays: [(place: DetectionPlace, from: Date, to: Date)]) {
        var dice: Dice = Dice(state: seed)
        let start: Date = nov16(6, 0, 0)
        var stays: [(place: DetectionPlace, from: Date, to: Date)] = []
        var clock: Date = start
        var last: UUID = home.uid
        for _ in 0..<Int.random(in: 2...6, using: &dice) {
            let next: DetectionPlace = [home, shop, school, market].filter { $0.uid != last }.randomElement(using: &dice) ?? home
            let leave: Date = clock.addingTimeInterval(TimeInterval(Int.random(in: 2...300, using: &dice) * 60))
            stays.append((next, clock, leave))
            clock = leave.addingTimeInterval(TimeInterval(Int.random(in: 4...40, using: &dice) * 60))
            last = next.uid
        }
        var events: [(date: Date, input: DetectionInput)] = []
        func add(_ date: Date, _ make: (Date) -> DetectionInput) {
            if Int.random(in: 0..<100, using: &dice) < loss { return }
            let late: Date = date.addingTimeInterval(TimeInterval(Int.random(in: 0...180, using: &dice)))
            events.append((late, make(late)))
            if Int.random(in: 0..<10, using: &dice) == 0 { events.append((late.addingTimeInterval(5), make(late.addingTimeInterval(5)))) }
        }
        for stay in stays {
            add(stay.from) { .entered(place: stay.place, date: $0, accuracy: 20) }
            add(stay.to) { .exited(place: stay.place, date: $0) }
        }
        events.sort { $0.date < $1.date }

        var engine: DetectionEngine = DetectionEngine()
        var day: Day = Day()
        var open: Int? = nil
        let all: [DetectionPlace] = [home, shop, school, market]
        func feed(_ input: DetectionInput) {
            let running: DetectionPlace? = open.flatMap { (i: Int) -> DetectionPlace? in all.first { $0.uid == day.sessions[i].place } }
            engine.syncRunningSession(isRunning: open != nil, place: running, detectedSince: open.map { day.sessions[$0].start })
            for decision in engine.handle(input) {
                switch decision {
                case .startSession(let place, let date, _):
                    if open != nil { day.problems.append("deux sessions à la fois") }
                    if let before = day.sessions.last?.end, before > date { day.problems.append("deux sessions se chevauchent") }
                    day.sessions.append((place.uid, date, nil))
                    open = day.sessions.count - 1
                case .stopSession(let place, let date), .missedDeparture(let place, _, let date):
                    guard let i = open else { day.problems.append("arrêt sans session"); continue }
                    if day.sessions[i].place != place.uid { day.problems.append("arrêt du mauvais lieu") }
                    if date < day.sessions[i].start { day.problems.append("fin avant le début") }
                    day.sessions[i].end = date
                    open = nil
                default: break
                }
            }
        }
        for event in events {
            while let deadline = engine.nextDeadline(), deadline < event.date { feed(.tick(date: deadline.addingTimeInterval(1))) }
            feed(event.input)
        }
        while let deadline = engine.nextDeadline() { feed(.tick(date: deadline.addingTimeInterval(1))) }
        return (day, stays)
    }

    func testTheDayStaysCoherentWhateverIsLost() {
        for seed in 0..<1_500 {
            for loss in [0, 15, 40] {
                let problems: [String] = live(seed: UInt64(seed), loss: loss).day.problems
                if !problems.isEmpty { return XCTFail("journée \(seed), \(loss) % perdus : \(problems)") }
            }
        }
    }

    /// Rien de perdu : chaque présence de plus de 10 min au taf ou en cours donne une session, à 4 min près.
    func testNothingLostNothingMissing() {
        for seed in 0..<1_500 {
            let lived = live(seed: UInt64(seed), loss: 0)
            let expected = lived.stays.filter { $0.place.createsSessions && $0.to.timeIntervalSince($0.from) >= 600 }
            for stay in expected {
                let found: Bool = lived.day.sessions.contains { (one: (place: UUID, start: Date, end: Date?)) -> Bool in
                    guard let end = one.end, one.place == stay.place.uid else { return false }
                    return abs(one.start.timeIntervalSince(stay.from)) <= 240 && abs(end.timeIntervalSince(stay.to)) <= 240
                }
                if !found { return XCTFail("journée \(seed) : \(stay.place.name) de \(stay.from) à \(stay.to), sessions \(lived.day.sessions)") }
            }
        }
    }
}
