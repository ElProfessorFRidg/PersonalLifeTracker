import CoreGraphics
import Foundation
import ImageIO

// Fait lire par le vrai code de l'app des captures d'un planning d'équipe (noms inventés), avec la vraie reconnaissance de texte.
// lire <dossier des images> : sort en erreur si une seule heure de la semaine est fausse.

let expected: [String] = [
    "05 14:00-18:00, 06 06:00-14:00, 07 06:00-14:00, 08 14:00-22:00, 09 06:00-14:00",
    "04 07:00-14:00, 05 07:00-14:00, 06 07:00-14:00, 08 07:00-14:00, 09 06:00-14:00, 10 08:00-13:00",
    "04 14:00-22:00, 05 14:00-22:00, 06 14:00-22:00, 08 07:00-11:00",
    "04 07:00-14:00, 05 14:00-20:00, 06 07:00-13:00, 08 14:00-22:00, 09 14:00-22:00",
    "04 14:00-22:00, 05 14:00-20:00, 06 07:00-14:00, 07 14:00-22:00, 08 14:00-20:00",
    "04 07:00-14:00, 05 14:00-22:00, 07 09:00-14:00, 08 07:00-14:00, 09 08:00-16:00",
    "05 12:00-22:00, 06 14:00-22:00, 07 14:00-22:00, 08 14:00-20:00",
    "09 14:00-22:00, 10 08:00-13:00",
]
/// Trop petit pour être garanti : l'app doit le dire, pas inventer.
let lenient: Set<String> = ["capture-petit-ecran.jpg"]

var calendar: Calendar = Calendar(identifier: .iso8601)
calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
let now: Date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18))!
let options: ScheduleParseOptions = ScheduleParseOptions(names: ["Lina"], referenceDate: now, calendar: calendar)

func clock(_ minutes: Int) -> String { return String(format: "%02d:%02d", minutes / 60, minutes % 60) }

func week(_ lines: [OCRTextLine], _ row: Int) -> (text: String, isSure: Bool) {
    var one: ScheduleParseOptions = options
    one.forcedRowIndex = row
    let read: ScheduleParseResult = ScheduleReader.read(lines: lines, options: one)
    let text: String = read.shifts.map { String(format: "%02d ", calendar.component(.day, from: $0.day)) + clock($0.startMinutes) + "-" + clock($0.endMinutes) }.joined(separator: ", ")
    return (text, read.matchesTotal != false && read.unreadable.isEmpty && read.shifts.allSatisfy { $0.level == .high })
}

let folder: URL = URL(fileURLWithPath: CommandLine.arguments[1])
let names: [String] = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".jpg") }.sorted()
var isWrong: Bool = false
for name in names {
    guard let source = CGImageSourceCreateWithURL(folder.appendingPathComponent(name) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fatalError(name) }
    let start: Date = Date()
    let first: PlanningPhotoReader.Page = try await PlanningPhotoReader.page(image, options: options)
    let middle: Date = Date()
    let page: PlanningPhotoReader.Page = await PlanningPhotoReader.checked(first, options: options)
    let result: ScheduleParseResult = ScheduleReader.read(lines: page.lines, options: options)
    print(String(format: "\n== %@ %dx%d, feuille %dx%d, %d textes, %.1f s puis %.1f s", name, image.width, image.height, page.image.width, page.image.height,
                 page.lines.count, middle.timeIntervalSince(start), Date().timeIntervalSince(middle)))
    print("lignes : \(result.rowNames), la tienne : \(result.chosenRowIndex.map { "\($0)" } ?? "?"), \(result.warnings)")
    var good: Int = 0
    for row in expected.indices {
        let found: (text: String, isSure: Bool) = result.rowNames.indices.contains(row) ? week(page.lines, row) : ("", false)
        if found.text == expected[row] { good += 1; continue }
        print("  \(row) \(found.isSure ? "FAUX SANS LE DIRE" : "à vérifier") : \(found.text)")
        if found.isSure || !lenient.contains(name) { isWrong = true }
    }
    print("  \(good) semaines justes sur \(expected.count)")
}
exit(isWrong ? 1 : 0)
