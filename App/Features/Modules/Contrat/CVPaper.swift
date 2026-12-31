import SwiftUI
import UIKit

/// Ce qu'on complète en touchant la feuille.
enum CVPart: Identifiable, Equatable {
    case you
    case job(String)
    case newJob
    case school(String)
    case newSchool
    case extras

    var id: String {
        switch self {
        case .you: return "you"
        case .job(let id): return "job-" + id
        case .newJob: return "new-job"
        case .school(let id): return "school-" + id
        case .newSchool: return "new-school"
        case .extras: return "extras"
        }
    }
}

/// La page A4, en points PDF. Couleurs fixes : le papier est blanc même en mode sombre.
struct CVPaper: View {
    static let size: CGSize = CGSize(width: 595, height: 842)
    static let inks: [UInt32] = [0x1F3A5F, 0x1D5945, 0xA8452C, 0x5B2E5A, 0x333B45]
    private static let names: [String] = ["Bleu nuit", "Vert", "Brique", "Prune", "Ardoise"]
    static func inkName(_ index: Int) -> String { return names[index % names.count] }

    let sheet: CVSheet
    /// Sur l'écran : ce qui manque se voit en gris et chaque bloc se touche. Dans le PDF : rien.
    var onTap: ((CVPart) -> Void)? = nil

    private static let text: Color = Color(hex: 0x23272E)
    private static let soft: Color = Color(hex: 0x646C78)
    private static let ghost: Color = Color(hex: 0x9AA3B0)
    private var ink: Color { return Color(hex: CVPaper.inks[sheet.tint % CVPaper.inks.count]) }
    private var isDraft: Bool { return onTap != nil }
    private var zoom: CGFloat { return CGFloat(sheet.textScale) }

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 0) {
                side.frame(width: 185, alignment: .topLeading)
                main.frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.top, 28)
            Spacer(minLength: 0)
        }
        .frame(width: CVPaper.size.width, height: CVPaper.size.height, alignment: .top)
        .background(Color.white)
        .clipped()
        .environment(\.colorScheme, .light)
    }

    // MARK: En-tête

    private var header: some View {
        zone(.you) {
            HStack(spacing: 24) {
                Text(TeamFace.initials(sheet.name).isEmpty ? "?" : TeamFace.initials(sheet.name))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink)
                    .frame(width: 84, height: 84)
                    .background(Color.white, in: Circle())
                VStack(alignment: .leading, spacing: 6) {
                    Text(sheet.name.isEmpty ? "Ton nom" : sheet.name)
                        .font(.system(size: 38, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.white.opacity(sheet.name.isEmpty ? 0.55 : 1))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if !sheet.headline.isEmpty || isDraft {
                        Text(sheet.headline.isEmpty ? "Ce que tu cherches" : sheet.headline)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.white.opacity(sheet.headline.isEmpty ? 0.55 : 0.9))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 36)
            .frame(maxWidth: .infinity, minHeight: 148, alignment: .leading)
            .background(ink)
        }
    }

    // MARK: Colonne de gauche

    private var side: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !sheet.contacts.isEmpty || isDraft {
                zone(.you) { block("Contact", lines: sheet.contacts, empty: "Téléphone, e-mail, ville") }
            }
            if !sheet.languages.isEmpty || isDraft { zone(.extras) { block("Langues", lines: sheet.languages, empty: "Anglais, espagnol") } }
            if !sheet.assets.isEmpty || isDraft { zone(.extras) { block("Atouts", lines: sheet.assets, empty: "Permis, caisse, sourire") } }
            if !sheet.hobbies.isEmpty || isDraft { zone(.extras) { block("Loisirs", lines: sheet.hobbies, empty: "Sport, musique") } }
        }
        .padding(.leading, 36)
        .padding(.trailing, 12)
    }

    private func block(_ title: String, lines: [String], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            heading(title)
            if lines.isEmpty {
                Text(empty).font(.system(size: 11 * zoom)).foregroundStyle(CVPaper.ghost)
            } else {
                ForEach(Array(lines.prefix(8).enumerated()), id: \.offset) { (_: Int, line: String) in
                    Text(line)
                        .font(.system(size: 11 * zoom))
                        .foregroundStyle(CVPaper.text)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 15 * zoom, weight: .heavy, design: .rounded))
            .foregroundStyle(ink)
    }

    // MARK: Colonne de droite

    private var main: some View {
        VStack(alignment: .leading, spacing: 26) {
            if !sheet.jobs.isEmpty || isDraft {
                VStack(alignment: .leading, spacing: 12) {
                    heading("Expérience")
                    if sheet.jobs.isEmpty {
                        zone(.newJob) { ghostLine("Ajoute ton premier job") }
                    }
                    ForEach(sheet.jobs) { (job: CVEntry) in
                        zone(.job(job.id)) { entry(title: job.role, ghost: "Ton poste", place: job.place, period: job.period, text: job.missions) }
                    }
                }
            }
            if !sheet.schools.isEmpty || isDraft {
                VStack(alignment: .leading, spacing: 12) {
                    heading("Formation")
                    if sheet.schools.isEmpty {
                        zone(.newSchool) { ghostLine("Ajoute ton diplôme") }
                    }
                    ForEach(sheet.schools) { (school: CVSchool) in
                        zone(.school(school.id)) { entry(title: school.title, ghost: "Ton diplôme", place: school.place, period: school.period, text: "") }
                    }
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 36)
    }

    private func ghostLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13 * zoom, weight: .semibold))
            .foregroundStyle(CVPaper.ghost)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
    }

    private func entry(title: String, ghost: String, place: String, period: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Circle().fill(ink).frame(width: 9, height: 9).padding(.top, 5 * zoom)
            VStack(alignment: .leading, spacing: 3) {
                if !title.isEmpty || isDraft {
                    Text(title.isEmpty ? ghost : title)
                        .font(.system(size: 14 * zoom, weight: .bold))
                        .foregroundStyle(title.isEmpty ? CVPaper.ghost : CVPaper.text)
                        .lineLimit(2)
                }
                let line: String = [place, period].filter { !$0.isEmpty }.joined(separator: ", ")
                if !line.isEmpty {
                    Text(line).font(.system(size: 11.5 * zoom, weight: .medium)).foregroundStyle(CVPaper.soft).lineLimit(2)
                }
                if !text.isEmpty {
                    Text(text).font(.system(size: 11.5 * zoom)).foregroundStyle(CVPaper.text).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func zone<Block: View>(_ part: CVPart, @ViewBuilder block: () -> Block) -> some View {
        if let onTap = onTap {
            Button { onTap(part) } label: { block().contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else {
            block()
        }
    }
}

/// La feuille à la taille de l'écran. Elle se pose en arrivant.
struct CVPreview: View {
    let sheet: CVSheet
    let onTap: (CVPart) -> Void

    var body: some View {
        PLTGrow { (growth: Double) in
            Color.clear
                .aspectRatio(CVPaper.size.width / CVPaper.size.height, contentMode: .fit)
                .overlay { page }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                .rotationEffect(.degrees(-5 * (1 - growth)), anchor: .bottomLeading)
                .offset(y: 60 * (1 - growth))
        }
        .pltAnimation(.smooth(duration: 0.35), value: sheet)
        // Les lignes dessous disent et ouvrent la même chose.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Aperçu du CV")
    }

    private var page: some View {
        GeometryReader { (proxy: GeometryProxy) in
            let scale: CGFloat = proxy.size.width / CVPaper.size.width
            CVPaper(sheet: sheet, onTap: onTap)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }
}

enum CVPDF {
    /// Du vrai texte dans le PDF : il se copie, et les sites d'emploi le lisent.
    @MainActor
    static func write(_ sheet: CVSheet) -> URL? {
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent(sheet.fileName)
        var box: CGRect = CGRect(origin: .zero, size: CVPaper.size)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        let renderer = ImageRenderer(content: CVPaper(sheet: sheet))
        renderer.proposedSize = ProposedViewSize(CVPaper.size)
        renderer.render { (_: CGSize, draw: (CGContext) -> Void) in
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
        }
        context.closePDF()
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
