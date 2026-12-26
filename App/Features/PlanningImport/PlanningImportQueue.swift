import PDFKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension UTType {
    static let excelSheet: UTType = UTType("org.openxmlformats.spreadsheetml.sheet") ?? UTType(filenameExtension: "xlsx") ?? .spreadsheet
    static let calendarFile: UTType = UTType(filenameExtension: "ics") ?? .calendarEvent
}

/// Ce que contient un fichier reçu ou choisi : des pages à lire, des feuilles de calcul, ou du texte.
enum PlanningImportFile {
    case pages([UIImage])
    case sheets([SpreadsheetSheet])
    case text(String)

    static let types: [UTType] = [.image, .pdf, .excelSheet, .commaSeparatedText, .tabSeparatedText, .calendarFile, .calendarEvent, .plainText, .zip]

    static func read(_ data: Data, fileExtension: String) -> PlanningImportFile {
        switch fileExtension.lowercased() {
        case "xlsx", "xlsm":
            return .sheets(SpreadsheetReader.sheets(data))
        case "zip":
            return .text(PlanningChatLog.exported(data, calendar: PlanningSupport.calendar) ?? "")
        case "csv", "tsv", "ics", "txt":
            let text: String = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            if text.contains("BEGIN:VCALENDAR") { return .text(text) }
            if PlanningChatLog.isChat(text, calendar: PlanningSupport.calendar) { return .text(PlanningChatLog.recent(text, calendar: PlanningSupport.calendar)) }
            let sheet: SpreadsheetSheet = SpreadsheetSheet(csv: text)
            let names: [String] = PlanningImportModel.parseNames(UserDefaults.standard.string(forKey: "plt.planning.profileNames") ?? "")
            let isTeam: Bool = SpreadsheetPlanning.isTeamTable(sheet, names: names, now: Date(), calendar: PlanningSupport.calendar)
            return isTeam ? .sheets([sheet]) : .text(text)
        default:
            return .pages(PlanningImportQueue.images(from: data))
        }
    }
}

/// Ce qui reste à lire quand tu importes plusieurs photos ou pages d'un coup.
enum PlanningImportSource {
    case photo(PhotosPickerItem)
    case image(UIImage)
    case sheet(SpreadsheetSheet)

    func load() async -> UIImage? {
        switch self {
        case .image(let image):
            return image
        case .sheet:
            return nil
        case .photo(let item):
            guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
            return UIImage(data: data)
        }
    }
}

enum PlanningImportQueue {
    static let limit: Int = 10

    /// Images d'un fichier : la photo elle-même, ou les pages d'un PDF.
    static func images(from data: Data) -> [UIImage] {
        if let image = UIImage(data: data) { return [image] }
        guard let document = PDFDocument(data: data) else { return [] }
        var pages: [UIImage] = []
        for index in 0..<min(document.pageCount, limit) {
            guard let page = document.page(at: index) else { continue }
            let bounds: CGRect = page.bounds(for: .cropBox)
            let longest: CGFloat = max(bounds.width, bounds.height)
            if longest <= 0 { continue }
            let scale: CGFloat = 2600 / longest
            // La vignette applique déjà la rotation de la page.
            let isTurned: Bool = page.rotation % 180 != 0
            let size: CGSize = isTurned
                ? CGSize(width: bounds.height * scale, height: bounds.width * scale)
                : CGSize(width: bounds.width * scale, height: bounds.height * scale)
            pages.append(page.thumbnail(of: size, for: .cropBox))
        }
        return pages
    }
}
