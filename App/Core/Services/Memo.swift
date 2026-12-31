import Foundation
import Observation

/// Compte les écritures des réglages et des petits fichiers : un résultat gardé en mémoire sait qu'il a pu changer.
final class DataRevision: @unchecked Sendable {
    static let shared: DataRevision = DataRevision()
    private let lock: NSLock = NSLock()
    private var value: Int = 0

    private init() {
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { [weak self] _ in self?.bump() }
    }

    var current: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func bump() {
        lock.lock()
        value += 1
        lock.unlock()
    }
}

/// Garde le dernier résultat d'un calcul pur, quel que soit l'écran qui le demande. Une autre clé le refait.
final class Kept<Key: Equatable, Value>: @unchecked Sendable {
    private let lock: NSLock = NSLock()
    private var last: (key: Key, value: Value)? = nil

    func callAsFunction(_ key: Key, _ build: () -> Value) -> Value {
        lock.lock()
        let known: (key: Key, value: Value)? = last
        lock.unlock()
        if let known = known, known.key == key { return known.value }
        let fresh: Value = build()
        lock.lock()
        last = (key, fresh)
        lock.unlock()
        return fresh
    }
}

/// Clé d'un calcul qui ne suit pas la seconde : tes données, et le moment arrondi.
struct SlowKey: Equatable {
    let facts: AppFacts
    let calendar: Calendar
    let slot: Int
    var extra: [Set<String>] = []

    init(_ facts: AppFacts, now: Date, every seconds: Double, calendar: Calendar, extra: [Set<String>] = []) {
        self.facts = facts
        self.calendar = calendar
        self.extra = extra
        slot = Int((now.timeIntervalSinceReferenceDate / seconds).rounded(.down))
    }
}

@MainActor
@Observable
final class MemoPulse {
    var beats: Int = 0
}

/// Garde le dernier résultat d'un gros calcul d'écran tant que sa clé ne change pas : ouvrir une feuille ou toucher un bouton ne refait rien.
/// Ce que le calcul observe reste suivi : une modification le refait.
@MainActor
final class Memo<Key: Equatable, Value> {
    private let pulse: MemoPulse = MemoPulse()
    private var key: Key? = nil
    private var value: Value? = nil
    private var round: Int = 0

    func callAsFunction(_ wanted: Key, _ build: () -> Value) -> Value {
        _ = pulse.beats
        if let known = value, key == wanted { return known }
        round += 1
        let mine: Int = round
        let fresh: Value = withObservationTracking {
            return build()
        } onChange: { [weak self] in
            // Appelé juste avant la modification : on recalcule au tour suivant, une fois la nouvelle valeur en place.
            Task { @MainActor in self?.forget(mine) }
        }
        key = wanted
        value = fresh
        return fresh
    }

    /// Un vieux calcul déjà remplacé ne redessine rien.
    private func forget(_ old: Int) {
        guard old == round else { return }
        value = nil
        pulse.beats += 1
    }
}
