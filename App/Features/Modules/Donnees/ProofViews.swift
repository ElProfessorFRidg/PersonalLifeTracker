import SwiftUI
import SwiftData
import UIKit

/// Module tamper_log, dans le Dossier justificatif : est-ce que mon historique a été modifié en douce ?
@MainActor
struct TamperLogSection: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @State private var log: TamperLog = TamperLog()
    @State private var check: TamperCheck = .empty
    @State private var isUnreadable: Bool = false
    @State private var typed: String = ""

    private var isOn: Bool { return modules.isActive("tamper_log") }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Journal scellé")
            problem
            PLTListGroup {
                Toggle("Sceller mes sessions confirmées", isOn: Binding<Bool>(get: { isOn }, set: { (on: Bool) in withAnimation(.snappy) { modules.setEnabled("tamper_log", on) } }))
                    .frame(minHeight: 44)
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.xs)
                if isOn { status }
            }
            if isOn {
                if let last = log.entries.last, !isBroken { fingerprintCard(last) }
                if !log.entries.isEmpty { compareCard }
                limits
            }
        }
        .onAppear(perform: refresh)
        .onChange(of: isOn) { (_: Bool, _: Bool) in refresh() }
    }

    @ViewBuilder
    private var status: some View {
        if !isUnreadable {
            switch check {
            case .empty:
                PLTRow(title: "Aucune session confirmée à sceller", showsSeparator: false)
            case .intact(let count):
                PLTRow(title: count > 1 ? "Lignes intactes" : "Ligne intacte",
                       subtitle: changes == 0 ? nil : "Dont \(DonneesText.plural(changes, "correction ou suppression", "corrections ou suppressions"))",
                       value: "\(count)", showsSeparator: false)
            case .broken(let line):
                PLTRow(title: "Chaîne cassée à la ligne \(line)", showsSeparator: false)
            }
        }
    }

    private var isBroken: Bool {
        if isUnreadable { return true }
        if case .broken = check { return true }
        return false
    }

    private func refresh() {
        if !isOn { return }
        isUnreadable = TamperLogStore.isUnreadable
        log = TamperLogStore.seal(context: context)
        check = TamperChain.verify(log)
    }

    @ViewBuilder
    private var problem: some View {
        if isOn && isUnreadable {
            PLTBanner(kind: .error, title: "Fichier abîmé ou modifié", message: "Restaure une sauvegarde pour retrouver l'ancien.")
        } else if isOn && isBroken {
            PLTBanner(kind: .error, title: "Une ligne a été modifiée hors de l'app",
                      message: "J'arrête d'en ajouter pour ne pas cacher le problème.")
        }
    }

    private var changes: Int { return log.entries.filter { $0.kind != .session }.count }

    private func fingerprintCard(_ last: TamperEntry) -> some View {
        PLTCard {
            Text("Empreinte du jour")
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            Text(DonneesHash.short(last.hash))
                .font(.title2.weight(.semibold).monospaced())
                .foregroundStyle(palette.textPrimary)
                .textSelection(.enabled)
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
            PLTTextField("Colle l'empreinte ici", text: $typed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.plt)
            if typed.filter({ $0.isHexDigit }).count >= 16 {
                let found: Bool = !isBroken && TamperChain.contains(log, fingerprint: typed)
                PLTBanner(kind: found ? .info : .warning, title: found ? "Elle est dans la chaîne" : "Je ne la retrouve pas",
                          message: found ? "Tout ce qui était noté avant elle est resté identique." : "Vérifie que tu l'as copiée en entier, sans le reste du message.")
            }
        }
    }

    private var limits: some View {
        DOMention(text: "Ne prouve ni que tes heures sont exactes, ni leur date.",
                  detail: "Chaque session confirmée reçoit une empreinte qui dépend de la précédente ; une correction ajoute une ligne. Envoie-toi l'empreinte par mail : sans copie ailleurs, quelqu'un qui réécrit tout le journal peut refaire une chaîne valide. Aucune valeur juridique garantie. Les notes ne sont pas scellées.")
    }
}

/// Écran `proof_pack` : un PDF propre de mes heures à donner à quelqu'un.
@MainActor
struct ProofPackView: View {
    @Environment(\.palette) private var palette
    @State private var start: Date = HoursToSend.interval(now: Date(), closingDay: 0, calendar: Calendar.current).start
    @State private var end: Date = ProofPackView.lastDay(HoursToSend.interval(now: Date(), closingDay: 0, calendar: Calendar.current))
    @State private var isPlaced: Bool = false
    @State private var onlyConfirmed: Bool = false
    @State private var showsPlaces: Bool = true
    @State private var name: String = ""
    @AppStorage("plt.planning.profileNames") private var profileNames: String = ""
    @State private var pdf: URL? = nil
    @State private var failed: Bool = false

    private var signature: String { return "\(start.timeIntervalSince1970)|\(end.timeIntervalSince1970)|\(onlyConfirmed)|\(showsPlaces)|\(name)" }

    var body: some View {
        FactsReader { facts in
            content(facts).onAppear { place(facts) }
        }
        .onChange(of: signature) { (_: String, _: String) in pdf = nil }
    }

    private static func lastDay(_ interval: DateInterval) -> Date {
        return min(Date(), interval.end.addingTimeInterval(-60))
    }

    /// Une paie du 21 au 20 : les dates le savent.
    private func place(_ facts: AppFacts) {
        if isPlaced { return }
        isPlaced = true
        let calendar: Calendar = Calendar.current
        let closing: Int = ArgentPeriodData.load().closingDay(ArgentJob.from(facts: facts, now: Date(), calendar: calendar).employerKey)
        guard closing > 0, ModuleStore.live?.isActive("pay_period") == true else { return }
        let period: DateInterval = HoursToSend.interval(now: Date(), closingDay: closing, calendar: calendar)
        start = period.start
        end = ProofPackView.lastDay(period)
    }

    private func report(_ facts: AppFacts) -> ProofReport {
        let calendar: Calendar = Calendar.current
        let first: Date = calendar.startOfDay(for: min(start, end))
        let last: DateInterval = FactPeriods.day(max(start, end), calendar: calendar)
        return ProofRules.report(facts: facts, interval: DateInterval(start: first, end: last.end), onlyConfirmed: onlyConfirmed,
                                 showPlaces: showsPlaces, now: Date(), calendar: calendar)
    }

    private func content(_ facts: AppFacts) -> some View {
        let r: ProofReport = report(facts)
        return PLTHeroScreen(title: "Dossier justificatif") {
            if r.rows.isEmpty {
                ToolHeadline("Aucune session de taf terminée sur ces dates")
            } else {
                PLTHeroFigure(Formatting.duration(minutes: r.countedMinutes))
                PLTHeroCaption("\(DonneesText.plural(r.rows.count, "session", "sessions")) de taf, en \(r.baseTitle.lowercased())")
            }
        } content: {
            if failed { PLTBanner(kind: .error, title: "Le PDF n'a pas pu être créé", message: "Vérifie la place libre sur ton iPhone.") }
            if r.unconfirmed > 0 {
                PLTBanner(kind: .warning, title: DonneesText.plural(r.unconfirmed, "session non confirmée", "sessions non confirmées"),
                          message: "Le PDF les signale.")
            }
            if r.rows.isEmpty { BLAddSessionButton(activity: .work) }
            options
            TamperLogSection().id("tamper_log")
            DOMention(text: "Ne prouve pas que les heures sont exactes.", detail: ProofRules.disclaimer)
        } bar: {
            if let url = pdf {
                ShareLink(item: url) { Text("Partager le PDF") }
                    .buttonStyle(.pltPrimary)
            } else {
                Button("Créer le PDF") { make(r) }
                    .buttonStyle(.pltPrimary)
                    .disabled(r.rows.isEmpty)
            }
        }
    }

    private var options: some View {
        PLTCard {
            DatePicker("Du", selection: $start, displayedComponents: .date)
                .frame(minHeight: 44)
            DatePicker("Au", selection: $end, displayedComponents: .date)
                .frame(minHeight: 44)
            Toggle("Seulement les sessions confirmées", isOn: $onlyConfirmed)
                .frame(minHeight: 44)
            Toggle("Afficher les lieux", isOn: $showsPlaces)
                .frame(minHeight: 44)
            PLTTextField(knownName ?? "Ton nom (facultatif)", text: $name)
                .textFieldStyle(.plt)
        }
    }

    /// Le nom donné pour lire les plannings, le plus complet.
    private var knownName: String? {
        return PlanningImportModel.parseNames(profileNames).max { $0.count < $1.count }
    }

    private func make(_ r: ProofReport) {
        failed = false
        let typed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            pdf = try ProofPDF.write(r, name: typed.isEmpty ? knownName ?? "" : typed, now: Date(), calendar: Calendar.current)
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
