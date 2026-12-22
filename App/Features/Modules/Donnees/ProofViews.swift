import SwiftUI
import SwiftData
import UIKit

/// Écran `tamper_log` : est-ce que mon historique a été modifié en douce ?
@MainActor
struct TamperLogView: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @State private var log: TamperLog = TamperLog()
    @State private var check: TamperCheck = .empty
    @State private var isUnreadable: Bool = false
    @State private var typed: String = ""

    var body: some View {
        PLTScreen(title: "Journal scellé") {
            resultCard
            if let last = log.entries.last, !isBroken { fingerprintCard(last) }
            if !log.entries.isEmpty { compareCard }
            limits
        }
        .onAppear(perform: refresh)
    }

    private var isBroken: Bool {
        if isUnreadable { return true }
        if case .broken = check { return true }
        return false
    }

    private func refresh() {
        isUnreadable = TamperLogStore.isUnreadable
        log = TamperLogStore.seal(context: context)
        check = TamperChain.verify(log)
    }

    @ViewBuilder
    private var resultCard: some View {
        if isUnreadable {
            PLTBanner(kind: .error, title: "Le journal ne se lit plus", message: "Son fichier est abîmé ou a été modifié. Restaure une sauvegarde pour retrouver l'ancien.")
        } else {
            switch check {
            case .empty:
                PLTEmptyState(symbol: "lock.doc", title: "Rien à sceller", message: "Confirme une session terminée : elle entre dans le journal toute seule.")
            case .intact(let count):
                PLTCard {
                    Text("Chaîne intacte")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                    Text("\(DonneesText.plural(count, "ligne vérifiée", "lignes vérifiées")), dont \(DonneesText.plural(changes, "correction ou suppression", "corrections ou suppressions")).")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            case .broken(let line):
                PLTBanner(kind: .error, title: "Chaîne cassée à la ligne \(line)",
                          message: "Une ligne du journal a été modifiée hors de l'app. J'arrête d'en ajouter pour ne pas cacher le problème.")
            }
        }
    }

    private var changes: Int { return log.entries.filter { $0.kind != .session }.count }

    private func fingerprintCard(_ last: TamperEntry) -> some View {
        PLTCard {
            Text("Empreinte du jour")
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            Text(DonneesHash.short(last.hash))
                .font(.title3.monospaced())
                .foregroundStyle(palette.textPrimary)
                .textSelection(.enabled)
            Text("Envoie-la-toi par mail. Plus tard, elle montrera que tout ce qui était noté ce jour-là n'a pas bougé.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            ShareLink(item: "Life Tracker, journal scellé, ligne \(last.index + 1). Empreinte : \(last.hash)") {
                Text("Partager l'empreinte")
            }
            .buttonStyle(.pltPrimary)
        }
    }

    private var compareCard: some View {
        PLTCard {
            Text("Vérifier une ancienne empreinte")
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            TextField("Colle l'empreinte ici", text: $typed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: 44)
            if typed.filter({ $0.isHexDigit }).count >= 16 {
                let found: Bool = !isBroken && TamperChain.contains(log, fingerprint: typed)
                PLTBanner(kind: found ? .info : .warning, title: found ? "Elle est dans la chaîne" : "Je ne la retrouve pas",
                          message: found ? "Tout ce qui était noté avant elle est resté identique." : "Vérifie que tu l'as copiée en entier, sans le reste du message.")
            }
        }
    }

    private var limits: some View {
        Text("Chaque session confirmée reçoit une empreinte qui dépend de la précédente. Une correction ajoute une ligne, elle n'efface rien. Ce que ça ne prouve pas : que tes heures sont exactes, ni la date réelle si tu n'as envoyé l'empreinte à personne. Quelqu'un qui réécrit tout le journal peut refaire une chaîne valide, sauf si une empreinte existe ailleurs. Aucune valeur juridique garantie. Les notes ne sont pas scellées.")
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
    }
}

/// Écran `proof_pack` : un PDF propre de mes heures à donner à quelqu'un.
@MainActor
struct ProofPackView: View {
    @Environment(\.palette) private var palette
    @State private var start: Date = FactPeriods.month(Date(), calendar: Calendar.current).start
    @State private var end: Date = Date()
    @State private var onlyConfirmed: Bool = false
    @State private var showsPlaces: Bool = true
    @State private var name: String = ""
    @State private var pdf: URL? = nil
    @State private var failed: Bool = false

    private var signature: String { return "\(start.timeIntervalSince1970)|\(end.timeIntervalSince1970)|\(onlyConfirmed)|\(showsPlaces)|\(name)" }

    var body: some View {
        PLTScreen(title: "Dossier justificatif") {
            FactsReader { facts in
                content(facts)
            }
        }
        .onChange(of: signature) { (_: String, _: String) in pdf = nil }
    }

    private func report(_ facts: AppFacts) -> ProofReport {
        let calendar: Calendar = Calendar.current
        let first: Date = calendar.startOfDay(for: min(start, end))
        let last: DateInterval = FactPeriods.day(max(start, end), calendar: calendar)
        return ProofRules.report(facts: facts, interval: DateInterval(start: first, end: last.end), onlyConfirmed: onlyConfirmed,
                                 showPlaces: showsPlaces, now: Date(), calendar: calendar)
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let r: ProofReport = report(facts)
        PLTCard {
            Text(Formatting.duration(minutes: r.countedMinutes))
                .font(.largeTitle.weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
            Text("\(DonneesText.plural(r.rows.count, "session", "sessions")) de taf, base : \(r.baseTitle.lowercased())")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
        }
        if r.unconfirmed > 0 {
            PLTBanner(kind: .warning, title: DonneesText.plural(r.unconfirmed, "session non confirmée", "sessions non confirmées"),
                      message: "Elles sont marquées comme telles dans le PDF. Confirme-les avant, c'est plus solide.")
        }
        options
        actions(r)
        Text(ProofRules.disclaimer)
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
    }

    private var options: some View {
        PLTCard {
            DatePicker("Du", selection: $start, displayedComponents: .date)
                .frame(minHeight: 44)
            DatePicker("Au", selection: $end, displayedComponents: .date)
                .frame(minHeight: 44)
            Toggle("Seulement les sessions confirmées", isOn: $onlyConfirmed)
                .tint(palette.accent)
                .frame(minHeight: 44)
            Toggle("Afficher les lieux", isOn: $showsPlaces)
                .tint(palette.accent)
                .frame(minHeight: 44)
            TextField("Ton nom sur le document (facultatif)", text: $name)
                .frame(minHeight: 44)
        }
        .environment(\.locale, Locale(identifier: "fr_FR"))
    }

    @ViewBuilder
    private func actions(_ r: ProofReport) -> some View {
        if failed { PLTBanner(kind: .error, title: "Le PDF n'a pas pu être créé", message: "Vérifie la place libre sur ton iPhone.") }
        if let url = pdf {
            ShareLink(item: url) { Text("Partager le PDF") }
                .buttonStyle(.pltPrimary)
        } else {
            Button("Créer le PDF") { make(r) }
                .buttonStyle(.pltPrimary)
                .disabled(r.rows.isEmpty)
        }
        if r.rows.isEmpty {
            Text("Aucune session de taf terminée sur ces dates. Élargis la période.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func make(_ r: ProofReport) {
        failed = false
        do {
            pdf = try ProofPDF.write(r, name: name.trimmingCharacters(in: .whitespacesAndNewlines), now: Date(), calendar: Calendar.current)
        } catch {
            failed = true
        }
    }
}

/// Mise en page A4 du relevé.
enum ProofPDF {
    private static let page: CGRect = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let margin: CGFloat = 40
    private static let rowHeight: CGFloat = 18
    /// Abscisses des colonnes : date, heures, exact, retenu, source, lieu.
    private static let columns: [CGFloat] = [40, 105, 205, 260, 315, 440]
    private static let columnTitles: [String] = ["Date", "Heures", "Exact", "Retenu", "Source", "Lieu"]

    static func write(_ r: ProofReport, name: String, now: Date, calendar: Calendar) throws -> URL {
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("LifeTracker-heures.pdf")
        try data(r, name: name, now: now, calendar: calendar).write(to: url, options: [.atomic])
        return url
    }

    static func data(_ r: ProofReport, name: String, now: Date, calendar: Calendar) -> Data {
        let renderer: UIGraphicsPDFRenderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { (context: UIGraphicsPDFRendererContext) in
            var y: CGFloat = 0
            var number: Int = 0
            func newPage() {
                context.beginPage()
                number += 1
                draw("Page \(number)", x: 500, y: 810, width: 55, size: 8)
                y = margin
            }
            func header() {
                for (i, title) in columnTitles.enumerated() { draw(title, x: columns[i], y: y, width: width(i), size: 9, bold: true) }
                y += rowHeight
            }
            newPage()
            draw(r.title, x: margin, y: y, width: 515, size: 16, bold: true)
            y += 26
            if !name.isEmpty {
                draw(name, x: margin, y: y, width: 515, size: 11)
                y += 18
            }
            draw("Total retenu : \(Formatting.duration(minutes: r.countedMinutes)) (\(r.baseTitle.lowercased())). Total exact : \(Formatting.duration(minutes: r.exactMinutes)).",
                 x: margin, y: y, width: 515, size: 11)
            y += 18
            draw("Document créé le \(DonneesText.shortDate(now, calendar: calendar)). Sessions non confirmées : \(r.unconfirmed).", x: margin, y: y, width: 515, size: 9)
            y += 24
            header()
            for row in r.rows {
                if y > 780 {
                    newPage()
                    header()
                }
                let cells: [String] = [row.day, row.hours, row.exact, row.counted, row.source, row.place]
                for (i, cell) in cells.enumerated() { draw(cell, x: columns[i], y: y, width: width(i), size: 9) }
                y += rowHeight
            }
            if y > 690 { newPage() }
            y += 12
            draw("Empreinte SHA-256 du contenu :", x: margin, y: y, width: 515, size: 9, bold: true)
            y += 14
            draw(r.fingerprint, x: margin, y: y, width: 515, size: 8)
            y += 18
            draw(ProofRules.disclaimer, x: margin, y: y, width: 515, height: 60, size: 8)
        }
    }

    private static func width(_ column: Int) -> CGFloat {
        let next: CGFloat = column + 1 < columns.count ? columns[column + 1] : page.width - margin
        return next - columns[column] - 4
    }

    private static func draw(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat = 0, size: CGFloat, bold: Bool = false) {
        let style: NSMutableParagraphStyle = NSMutableParagraphStyle()
        style.lineBreakMode = height > 0 ? .byWordWrapping : .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size),
            .foregroundColor: UIColor.black,
            .paragraphStyle: style
        ]
        let rect: CGRect = CGRect(x: x, y: y, width: width, height: height > 0 ? height : size * 1.5)
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }
}
