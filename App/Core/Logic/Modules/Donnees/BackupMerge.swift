import Foundation

/// Ce qu'une restauration va changer, montré avant de confirmer.
struct BackupPreview: Equatable {
    var newSessions: Int = 0
    var changedSessions: Int = 0
    var newPlaces: Int = 0
    /// Employeurs, contrats, taux, créneaux et congés absents du téléphone.
    var newOthers: Int = 0
    var changedOthers: Int = 0
    var backupPlaces: Int = 0
    var backupSessions: Int = 0

    var addsNothing: Bool { return newSessions == 0 && newPlaces == 0 && newOthers == 0 }
    var changesNothing: Bool { return changedSessions == 0 && changedOthers == 0 }
}

/// Fusion pure d'une sauvegarde dans les données actuelles. Rien de ce qui est sur le téléphone n'est jamais retiré.
enum BackupMerge {
    /// Deux lieux de même nom à moins de 200 m environ sont le même lieu, recréé après une réinstallation.
    static let samePlaceDegrees: Double = 0.002

    static func merged(current: ExportDocument, backup original: ExportDocument, prefersBackup: Bool) -> ExportDocument {
        let backup: ExportDocument = adopted(original, onto: current).document
        var result: ExportDocument = current
        result.formatVersion = DataExport.currentFormatVersion
        result.places = union(current.places, backup.places, id: { $0.uid }, prefersBackup: prefersBackup)
        result.sessions = mergedSessions(current: current, backup: backup, prefersBackup: prefersBackup)
        result.employers = unionOptional(current.employers, backup.employers, id: { $0.uid }, prefersBackup: prefersBackup)
        result.contracts = unionOptional(current.contracts, backup.contracts, id: { $0.uid }, prefersBackup: prefersBackup)
        result.rates = unionOptional(current.rates, backup.rates, id: { $0.uid }, prefersBackup: prefersBackup)
        result.shifts = unionOptional(current.shifts, backup.shifts, id: { $0.uid }, prefersBackup: prefersBackup)
        result.leaves = unionOptional(current.leaves, backup.leaves, id: { $0.uid }, prefersBackup: prefersBackup)
        result.events = unionOptional(current.events, backup.events, id: { $0.uid }, prefersBackup: false)
        result.samples = unionOptional(current.samples, backup.samples, id: { $0.uid }, prefersBackup: false)
        return result
    }

    /// Les identifiants de la sauvegarde qui changent en arrivant sur ce téléphone, ancien vers nouveau.
    /// Les fichiers des modules et les réglages les portent aussi : ta fiche de paie suit ton employeur, ta pause suit sa session.
    static func renamed(current: ExportDocument, backup original: ExportDocument) -> [String: String] {
        let found: (document: ExportDocument, map: [String: String]) = adopted(original, onto: current)
        let known: Set<String> = Set(current.sessions.map { $0.uid })
        var map: [String: String] = found.map
        for item in found.document.sessions where !known.contains(item.uid) {
            if let twin = current.sessions.first(where: { isSame($0, item) }) { map[item.uid] = twin.uid }
        }
        return map
    }

    private static func adopted(_ original: ExportDocument, onto current: ExportDocument) -> (document: ExportDocument, map: [String: String]) {
        let places: (document: ExportDocument, map: [String: String]) = remapped(original, onto: current.places)
        let all: (document: ExportDocument, map: [String: String]) = recreated(places.document, onto: current)
        return (all.document, places.map.merging(all.map) { (a: String, _: String) in a })
    }

    /// Même activité, mêmes heures : déjà ressaisie à la main.
    private static func isSame(_ a: ExportedSession, _ b: ExportedSession) -> Bool {
        return a.activity == b.activity && a.start == b.start && a.end == b.end
    }

    static func preview(current: ExportDocument, backup original: ExportDocument) -> BackupPreview {
        let backup: ExportDocument = adopted(original, onto: current).document
        let all: ExportDocument = merged(current: current, backup: original, prefersBackup: true)
        var p: BackupPreview = BackupPreview()
        p.backupPlaces = original.places.count
        p.backupSessions = original.sessions.count
        p.newSessions = all.sessions.count - current.sessions.count
        p.newPlaces = all.places.count - current.places.count
        p.changedSessions = changed(current.sessions, all.sessions, id: { $0.uid })
        add(current.employers, backup.employers, id: { $0.uid }, to: &p)
        add(current.contracts, backup.contracts, id: { $0.uid }, to: &p)
        add(current.rates, backup.rates, id: { $0.uid }, to: &p)
        add(current.shifts, backup.shifts, id: { $0.uid }, to: &p)
        add(current.leaves, backup.leaves, id: { $0.uid }, to: &p)
        return p
    }

    // MARK: Sessions

    private static func mergedSessions(current: ExportDocument, backup: ExportDocument, prefersBackup: Bool) -> [ExportedSession] {
        var result: [ExportedSession] = current.sessions
        var index: [String: Int] = [:]
        for (i, s) in current.sessions.enumerated() { index[s.uid] = i }
        for item in backup.sessions {
            if let i = index[item.uid] {
                // Une session terminée depuis la sauvegarde ne redevient jamais « en cours ».
                let reopens: Bool = item.end == nil && result[i].end != nil
                if prefersBackup && !reopens { result[i] = item }
                continue
            }
            if current.sessions.contains(where: { isSame($0, item) }) { continue }
            var added: ExportedSession = item
            if added.end == nil {
                // Elle tournait au moment de la sauvegarde : dernière heure connue, à confirmer. Sinon elle compterait depuis des mois.
                added.end = max(backup.exportedAt, item.start)
                added.isConfirmed = false
            }
            index[added.uid] = result.count
            result.append(added)
        }
        return result
    }

    // MARK: Lieux recréés

    private static func remapped(_ document: ExportDocument, onto places: [ExportedPlace]) -> (document: ExportDocument, map: [String: String]) {
        let known: Set<String> = Set(places.map { $0.uid })
        var map: [String: String] = [:]
        for p in document.places where !known.contains(p.uid) {
            if let twin = places.first(where: { isSame($0, p) }) { map[p.uid] = twin.uid }
        }
        if map.isEmpty { return (document, [:]) }
        var result: ExportDocument = document
        result.places = document.places.filter { map[$0.uid] == nil }
        for i in result.sessions.indices { result.sessions[i].placeUID = moved(result.sessions[i].placeUID, map) }
        result.shifts = document.shifts.map { (list: [ExportedShift]) -> [ExportedShift] in
            return list.map { (s: ExportedShift) -> ExportedShift in
                var copy: ExportedShift = s
                copy.placeUID = moved(s.placeUID, map)
                return copy
            }
        }
        result.contracts = document.contracts.map { (list: [ExportedContract]) -> [ExportedContract] in
            return list.map { (c: ExportedContract) -> ExportedContract in
                var copy: ExportedContract = c
                copy.placeUIDs = c.placeUIDs.map { map[$0] ?? $0 }
                return copy
            }
        }
        result.samples = document.samples.map { (list: [ExportedSample]) -> [ExportedSample] in
            return list.map { (s: ExportedSample) -> ExportedSample in
                var copy: ExportedSample = s
                copy.placeUID = map[s.placeUID] ?? s.placeUID
                return copy
            }
        }
        return (result, map)
    }

    private static func moved(_ uid: String?, _ map: [String: String]) -> String? {
        guard let uid = uid else { return nil }
        return map[uid] ?? uid
    }

    private static func isSame(_ a: ExportedPlace, _ b: ExportedPlace) -> Bool {
        return DonneesText.fold(a.name) == DonneesText.fold(b.name)
            && abs(a.latitude - b.latitude) < samePlaceDegrees && abs(a.longitude - b.longitude) < samePlaceDegrees
    }

    // MARK: Emploi ressaisi

    /// Après une réinstallation, l'employeur, le contrat ou le créneau ressaisi à la main a un autre identifiant :
    /// il reprend celui du téléphone pour ne pas apparaître deux fois.
    private static func recreated(_ document: ExportDocument, onto current: ExportDocument) -> (document: ExportDocument, map: [String: String]) {
        var result: ExportDocument = document

        let employers: [String: String] = twins(result.employers, current.employers, id: { $0.uid },
                                                same: { DonneesText.fold($0.name) == DonneesText.fold($1.name) })
        result.employers = result.employers?.map { (e: ExportedEmployer) -> ExportedEmployer in
            var copy: ExportedEmployer = e
            copy.uid = employers[e.uid] ?? e.uid
            return copy
        }
        result.contracts = result.contracts?.map { (c: ExportedContract) -> ExportedContract in
            var copy: ExportedContract = c
            copy.employerUID = moved(c.employerUID, employers)
            return copy
        }
        result.shifts = result.shifts?.map { (item: ExportedShift) -> ExportedShift in
            var copy: ExportedShift = item
            copy.employerUID = moved(item.employerUID, employers)
            return copy
        }
        result.leaves = result.leaves?.map { (item: ExportedLeave) -> ExportedLeave in
            var copy: ExportedLeave = item
            copy.employerUID = moved(item.employerUID, employers)
            return copy
        }

        let contracts: [String: String] = twins(result.contracts, current.contracts, id: { $0.uid },
                                                same: { $0.employerUID == $1.employerUID && $0.kind == $1.kind && $0.start == $1.start })
        result.contracts = result.contracts?.map { (c: ExportedContract) -> ExportedContract in
            var copy: ExportedContract = c
            copy.uid = contracts[c.uid] ?? c.uid
            return copy
        }
        result.rates = result.rates?.map { (r: ExportedRate) -> ExportedRate in
            var copy: ExportedRate = r
            copy.contractUID = contracts[r.contractUID] ?? r.contractUID
            return copy
        }

        let rates: [String: String] = twins(result.rates, current.rates, id: { $0.uid },
                                            same: { $0.contractUID == $1.contractUID && $0.effective == $1.effective })
        result.rates = result.rates?.map { (r: ExportedRate) -> ExportedRate in
            var copy: ExportedRate = r
            copy.uid = rates[r.uid] ?? r.uid
            return copy
        }
        let shifts: [String: String] = twins(result.shifts, current.shifts, id: { $0.uid },
                                             same: { $0.activity == $1.activity && $0.start == $1.start && $0.end == $1.end })
        result.shifts = result.shifts?.map { (item: ExportedShift) -> ExportedShift in
            var copy: ExportedShift = item
            copy.uid = shifts[item.uid] ?? item.uid
            return copy
        }
        let leaves: [String: String] = twins(result.leaves, current.leaves, id: { $0.uid }, same: {
            $0.kind == $1.kind && $0.startDay == $1.startDay && $0.endDay == $1.endDay && $0.employerUID == $1.employerUID
        })
        result.leaves = result.leaves?.map { (item: ExportedLeave) -> ExportedLeave in
            var copy: ExportedLeave = item
            copy.uid = leaves[item.uid] ?? item.uid
            return copy
        }
        let map: [String: String] = [employers, contracts, rates, shifts, leaves].reduce([:]) { $0.merging($1) { (a: String, _: String) in a } }
        return (result, map)
    }

    /// Identifiant de la sauvegarde vers celui du téléphone, un pour un. Un élément du téléphone que la sauvegarde
    /// connaît déjà par son identifiant n'est jamais pris pour le jumeau d'un autre.
    private static func twins<T>(_ backup: [T]?, _ current: [T]?, id: (T) -> String, same: (T, T) -> Bool) -> [String: String] {
        let mine: [T] = current ?? []
        let theirs: [T] = backup ?? []
        let known: Set<String> = Set(mine.map(id))
        var taken: Set<String> = Set(theirs.map(id))
        var map: [String: String] = [:]
        for item in theirs where !known.contains(id(item)) {
            if let twin = mine.first(where: { !taken.contains(id($0)) && same($0, item) }) {
                map[id(item)] = id(twin)
                taken.insert(id(twin))
            }
        }
        return map
    }

    // MARK: Outils

    private static func union<T>(_ current: [T], _ backup: [T], id: (T) -> String, prefersBackup: Bool) -> [T] {
        var result: [T] = current
        var index: [String: Int] = [:]
        for (i, item) in current.enumerated() { index[id(item)] = i }
        for item in backup {
            if let i = index[id(item)] {
                if prefersBackup { result[i] = item }
            } else {
                index[id(item)] = result.count
                result.append(item)
            }
        }
        return result
    }

    private static func unionOptional<T>(_ current: [T]?, _ backup: [T]?, id: (T) -> String, prefersBackup: Bool) -> [T]? {
        guard let backup = backup else { return current }
        return union(current ?? [], backup, id: id, prefersBackup: prefersBackup)
    }

    private static func changed<T: Equatable>(_ before: [T], _ after: [T], id: (T) -> String) -> Int {
        var byID: [String: T] = [:]
        for item in after { byID[id(item)] = item }
        return before.filter { (item: T) -> Bool in
            guard let other = byID[id(item)] else { return false }
            return other != item
        }.count
    }

    private static func add<T: Equatable>(_ current: [T]?, _ backup: [T]?, id: (T) -> String, to p: inout BackupPreview) {
        let before: [T] = current ?? []
        let after: [T] = union(before, backup ?? [], id: id, prefersBackup: true)
        p.newOthers += after.count - before.count
        p.changedOthers += changed(before, after, id: id)
    }
}
