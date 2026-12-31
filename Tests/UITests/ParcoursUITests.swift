import UIKit
import XCTest

/// Robot : ouvre chaque écran, touche chaque bouton et note ce qui ne réagit pas.
/// Données inventées, base vidée à chaque lancement (UITestLaunch).
final class ParcoursUITests: XCTestCase {

    private let springboard: XCUIApplication = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private static let folder: URL = URL(fileURLWithPath: "/tmp/parcours", isDirectory: true)

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        try? FileManager.default.createDirectory(at: ParcoursUITests.folder, withIntermediateDirectories: true)
    }

    // MARK: - Outils

    private struct Control {
        let index: Int
        let label: String
        let isEnabled: Bool
        let isSelected: Bool
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app: XCUIApplication = XCUIApplication()
        app.launchArguments = ["-plt.uitest"] + arguments + ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launch()
        _ = app.windows.firstMatch.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 0.8)
        return app
    }

    private func note(_ line: String) {
        print("PARCOURS|\(line)")
        let url: URL = ParcoursUITests.folder.appendingPathComponent("\(name.filter { $0.isLetter || $0.isNumber }).txt")
        let data: Data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    private func picture(_ app: XCUIApplication, _ title: String) {
        let safe: String = String(title.map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(60))
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: ParcoursUITests.folder.appendingPathComponent(safe + ".png"))
    }

    /// Les secondes d'un chrono changent toutes seules.
    private func masked(_ text: String) -> String {
        return text.replacingOccurrences(of: "\\d+:\\d\\d:\\d\\d|\\d+ s\\b", with: "#", options: .regularExpression)
    }

    private func walk(_ node: XCUIElementSnapshot, _ visit: (XCUIElementSnapshot) -> Void) {
        visit(node)
        for child in node.children { walk(child, visit) }
    }

    private func fingerprint(_ app: XCUIApplication) -> String {
        guard let root = try? app.snapshot() else { return UUID().uuidString }
        var lines: [String] = []
        walk(root) { (node: XCUIElementSnapshot) in
            let value: String = node.value.map { String(describing: $0) } ?? ""
            lines.append("\(node.elementType.rawValue)|\(masked(node.label))|\(masked(value))|\(node.isEnabled)|\(node.isSelected)")
        }
        return lines.joined(separator: "\n")
    }

    private func controls(_ app: XCUIApplication, type: XCUIElement.ElementType) -> [Control] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [Control] = []
        walk(root) { (node: XCUIElementSnapshot) in
            if node.elementType == type {
                found.append(Control(index: found.count, label: node.label, isEnabled: node.isEnabled, isSelected: node.isSelected))
            }
        }
        return found
    }

    /// L'image de l'écran en 40 x 80 gris, sans l'heure : une fenêtre d'iOS (Fichiers, Photos) n'est pas dans l'arbre de l'app.
    private func look() -> [UInt8] {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return [] }
        var pixels: [UInt8] = [UInt8](repeating: 0, count: 40 * 80)
        let space: CGColorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(data: &pixels, width: 40, height: 80, bitsPerComponent: 8, bytesPerRow: 40, space: space,
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 40, height: 80))
        return Array(pixels.dropFirst(6 * 40))
    }

    private func differs(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        if a.count != b.count { return true }
        let moved: Int = zip(a, b).filter { abs(Int($0) - Int($1)) > 30 }.count
        return moved > a.count / 5
    }

    private func systemAlert() -> XCUIElement? {
        let alert: XCUIElement = springboard.alerts.firstMatch
        return alert.exists ? alert : nil
    }

    private func refuse(_ alert: XCUIElement) {
        let buttons: XCUIElementQuery = alert.buttons
        for title in ["Ne pas autoriser", "Refuser", "Don’t Allow", "Don't Allow"] where buttons[title].exists {
            buttons[title].tap()
            return
        }
        if buttons.count > 0 { buttons.element(boundBy: buttons.count - 1).tap() }
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let window: CGRect = app.windows.firstMatch.frame
        for attempt in 0..<14 {
            if !element.exists { return false }
            let frame: CGRect = element.frame
            // Une carte rangée sur le côté : iOS refuse même de dire si elle se touche. On fait défiler sa rangée.
            let isAside: Bool = frame.midX < 12 || frame.midX > window.width - 12
            let isReady: Bool = !isAside && element.isHittable && frame.midY > 60 && frame.midY < window.height - 60
            // Une ligne glissée sous la barre du bas se dit touchable, mais c'est la barre qui prend le toucher.
            let isUnderBar: Bool = isReady && attempt < 3 && frame.midY > window.height * 0.6 && isCovered(frame, in: app)
            // Pareil en haut : un écran ouvert sur une de ses parties a déjà glissé le reste sous le titre.
            let isUnderTitle: Bool = isReady && attempt < 3 && isBehindTitle(frame, in: app)
            if isReady && !isUnderBar && !isUnderTitle { return true }
            if frame.midY > window.height * (isAside ? 0.85 : 0.6) {
                app.swipeUp(velocity: .slow)
            } else if frame.midY < 120 {
                app.swipeDown(velocity: .slow)
            } else if isAside {
                slide(app, y: frame.midY, toLeft: frame.midX > 12)
            } else {
                // En plein écran mais pas encore touchable : l'écran finit de s'ouvrir.
                Thread.sleep(forTimeInterval: 1)
            }
        }
        return element.exists && window.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) && element.isHittable
    }

    /// Amène une ligne loin des barres : glissée sous le titre, elle se dit touchable mais c'est la barre qui prend le toucher.
    private func center(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let height: CGFloat = app.windows.firstMatch.frame.height
        let origin: XCUICoordinate = app.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<24 {
            if !element.exists { return false }
            let y: CGFloat = element.frame.midY
            if y > height * 0.18 && y < height * 0.8 { return element.isHittable }
            let move: CGFloat = max(-height * 0.4, min(height * 0.4, height * 0.5 - y))
            let from: CGFloat = move > 0 ? height * 0.35 : height * 0.75
            // Sur le bord gauche des lignes, pour ne pas toucher un interrupteur en passant.
            origin.withOffset(CGVector(dx: 60, dy: from)).press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: 60, dy: from + move)))
            Thread.sleep(forTimeInterval: 0.6)
        }
        return false
    }

    /// Vrai si un autre bouton ou un champ passe au milieu de ce cadre, sans être dedans ni autour.
    /// Un bouton sans effet est-il resté coincé sous une barre ? Sa hauteur avant, après un glissé au milieu, puis au bord.
    private func moves(_ element: XCUIElement, in app: XCUIApplication) -> String {
        guard element.exists else { return "absent" }
        var found: [Int] = [Int(element.frame.midY)]
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 1)
        found.append(Int(element.frame.midY))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.25)))
        Thread.sleep(forTimeInterval: 1)
        found.append(Int(element.frame.midY))
        return found.map { String($0) }.joined(separator: " puis ") + " sur \(Int(app.windows.firstMatch.frame.height))"
    }

    /// Sous la barre de titre, sans être un de ses boutons.
    private func isBehindTitle(_ frame: CGRect, in app: XCUIApplication) -> Bool {
        let bar: XCUIElement = app.navigationBars.firstMatch
        guard bar.exists, bar.frame.minY <= frame.midY, frame.midY < bar.frame.maxY else { return false }
        return !bar.buttons.allElementsBoundByIndex.contains { abs($0.frame.midX - frame.midX) < 1 && abs($0.frame.midY - frame.midY) < 1 }
    }

    private func isCovered(_ frame: CGRect, in app: XCUIApplication) -> Bool {
        guard let root = try? app.snapshot() else { return false }
        return crosses(frame, root)
    }

    private func crosses(_ frame: CGRect, _ node: XCUIElementSnapshot) -> Bool {
        let isControl: Bool = node.elementType == .button || node.elementType == .textField
        let isApart: Bool = !node.frame.contains(frame) && !frame.contains(node.frame)
        // Entre deux contrôles d'une barre, c'est encore la barre qui prend le toucher.
        if isControl && isApart && node.frame.insetBy(dx: 0, dy: -14).contains(CGPoint(x: frame.midX, y: frame.midY)) { return true }
        return node.children.contains { crosses(frame, $0) }
    }

    private func slide(_ app: XCUIApplication, y: CGFloat, toLeft: Bool) {
        let width: CGFloat = app.windows.firstMatch.frame.width
        let origin: XCUICoordinate = app.coordinate(withNormalizedOffset: .zero)
        let right: XCUICoordinate = origin.withOffset(CGVector(dx: width * 0.85, dy: y))
        let left: XCUICoordinate = origin.withOffset(CGVector(dx: width * 0.25, dy: y))
        if toLeft { right.press(forDuration: 0.05, thenDragTo: left) } else { left.press(forDuration: 0.05, thenDragTo: right) }
        Thread.sleep(forTimeInterval: 1)
    }

    private static let pixel: Data = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).pngData { context in
        UIColor.white.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
    }

    /// Touche chaque bouton de l'écran. Rend les boutons sans effet.
    private func crawl(_ screen: String, _ arguments: [String]) -> [String] {
        let options: [String] = arguments + ["-plt.uitest.screen", screen]
        // « Coller » reste grisé quand il n'y a rien à coller.
        UIPasteboard.general.items = [["public.utf8-plain-text": "samedi 10h-18h"], ["public.png": Self.pixel]]
        var app: XCUIApplication = launch(options)
        if let alert = systemAlert() {
            note("DEMANDE SANS TOUCHER|\(screen)|\(alert.label)")
            picture(app, "demande-\(screen)")
            refuse(alert)
            app = launch(options)
        }
        var baseline: String = fingerprint(app)
        let buttons: [Control] = controls(app, type: .button)
        note("ECRAN|\(screen)|\(buttons.count) boutons")
        picture(app, "ecran-\(screen)")
        var dead: [String] = []
        for button in buttons {
            // L'ordre de l'arbre et celui de la requête diffèrent : le nom et l'état viennent du bouton vraiment touché.
            var element: XCUIElement = app.buttons.element(boundBy: button.index)
            if !element.exists { continue }
            let label: String = element.label
            if label == "Retour" || label == "Back" { continue }
            // Le bouton intérieur d'un menu : celui du dessus, nommé, est touché à son tour.
            if label.isEmpty, let root = try? app.snapshot(), orphans(root).isEmpty { continue }
            if !element.isEnabled {
                note("DESACTIVE|\(screen)|\(label)")
                continue
            }
            // Le choix déjà fait ne change rien quand on le retouche.
            if element.isSelected { continue }
            if !reveal(element, in: app) {
                // Une fenêtre d'iOS restée devant, puis un écran neuf avant d'accuser le bouton.
                if let alert = systemAlert() { refuse(alert) }
                app = launch(options)
                Thread.sleep(forTimeInterval: 2)
                baseline = fingerprint(app)
                element = app.buttons.element(boundBy: button.index)
                if !reveal(element, in: app) {
                    note("INATTEIGNABLE|\(screen)|\(label)|\(element.exists ? "\(element.frame)" : "disparu")")
                    picture(app, "inatteignable-\(screen)-\(label)")
                    continue
                }
            }
            let before: [UInt8] = look()
            element.tap()
            Thread.sleep(forTimeInterval: 0.6)
            if app.state == .notRunning {
                note("PLANTAGE|\(screen)|\(label)")
                dead.append("\(screen) : \(label) (plantage)")
                app = launch(options)
                continue
            }
            if app.state != .runningForeground {
                note("SORT DE L'APP|\(screen)|\(label)")
                // L'app ouverte (Plans) pose parfois sa propre question, et sa fenêtre resterait devant la nôtre.
                Thread.sleep(forTimeInterval: 3)
                if let alert = systemAlert() { refuse(alert) }
                app = launch(options)
                continue
            }
            if let alert = systemAlert() {
                note("DEMANDE IOS|\(screen)|\(label)|\(alert.label)")
                refuse(alert)
                app = launch(options)
                continue
            }
            var after: String = fingerprint(app)
            if after == baseline {
                Thread.sleep(forTimeInterval: 1.2)
                after = fingerprint(app)
            }
            // Le sélecteur de fichiers d'iOS met parfois plusieurs secondes à s'ouvrir : retoucher trop tôt tomberait dessus.
            if after == baseline && !differs(before, look()) {
                Thread.sleep(forTimeInterval: 5)
                after = fingerprint(app)
            }
            // Le simulateur chargé perd parfois un toucher : une seconde chance avant d'accuser le bouton.
            if after == baseline && !differs(before, look()) && element.exists && element.isHittable {
                element.tap()
                Thread.sleep(forTimeInterval: 1.5)
                after = fingerprint(app)
            }
            if after == baseline && differs(before, look()) {
                app = launch(options)
                baseline = fingerprint(app)
                continue
            }
            // Dernier essai sur un écran neuf et posé : les touchers donnés juste après un lancement se perdent.
            if after == baseline {
                app = launch(options)
                Thread.sleep(forTimeInterval: 3)
                baseline = fingerprint(app)
                let again: XCUIElement = app.buttons.element(boundBy: button.index)
                if reveal(again, in: app) {
                    let still: [UInt8] = look()
                    again.tap()
                    Thread.sleep(forTimeInterval: 2.5)
                    if app.state != .runningForeground || systemAlert() != nil || fingerprint(app) != baseline || differs(still, look()) {
                        note("OK AU SECOND ESSAI|\(screen)|\(label)")
                        if let alert = systemAlert() { refuse(alert) }
                        app = launch(options)
                        baseline = fingerprint(app)
                        continue
                    }
                }
            }
            // Moins, déjà au minimum : il doit marcher dès qu'on a fait plus.
            if after == baseline && label.hasSuffix("Décrémenter") {
                let more: XCUIElement = app.buttons.element(boundBy: button.index + 1)
                let less: XCUIElement = app.buttons.element(boundBy: button.index)
                if more.exists && more.label.hasSuffix("Incrémenter") && more.isHittable {
                    more.tap()
                    Thread.sleep(forTimeInterval: 1.5)
                    let raised: String = fingerprint(app)
                    less.tap()
                    Thread.sleep(forTimeInterval: 1.5)
                    if raised != baseline && fingerprint(app) != raised {
                        note("AU MINIMUM|\(screen)|\(label)")
                        app = launch(options)
                        baseline = fingerprint(app)
                        continue
                    }
                }
            }
            // Sous une barre fixe en bas, le doigt tombe sur la barre : on fait défiler, puis on retouche.
            if after == baseline {
                let hidden: XCUIElement = app.buttons.element(boundBy: button.index)
                if hidden.exists && hidden.frame.midY > app.frame.height * 0.7 {
                    let place: CGFloat = hidden.frame.midY
                    app.swipeUp()
                    Thread.sleep(forTimeInterval: 1)
                    let moved: String = fingerprint(app)
                    if hidden.exists && hidden.isHittable && abs(hidden.frame.midY - place) > 40 {
                        hidden.tap()
                        Thread.sleep(forTimeInterval: 1.5)
                        if fingerprint(app) != moved {
                            note("SOUS LA BARRE|\(screen)|\(label)")
                            app = launch(options)
                            baseline = fingerprint(app)
                            continue
                        }
                    }
                }
            }
            if after == baseline {
                note("MORT|\(screen)|\(label)")
                picture(app, "mort-\(screen)-\(label)")
                note("OÙ|\(screen)|\(label)|\(moves(app.buttons.element(boundBy: button.index), in: app))")
                app = launch(options)
                baseline = fingerprint(app)
                dead.append("\(screen) : \(label)")
                continue
            }
            app = launch(options)
            baseline = fingerprint(app)
        }
        return dead
    }

    // MARK: - Deux écrans plus loin

    /// L'app répond-elle encore ? Une app figée ne rend plus son arbre, ou met très longtemps.
    private func answers(_ app: XCUIApplication) -> Bool {
        let start: Date = Date()
        let root: XCUIElementSnapshot? = try? app.snapshot()
        return root != nil && Date().timeIntervalSince(start) < 20
    }

    private func backButton(_ app: XCUIApplication) -> XCUIElement {
        return app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label IN {'Retour', 'Back'}")).firstMatch
    }

    /// Le titre en haut, vide quand l'écran n'a pas de barre : demander le nom d'une barre absente ferait échouer le test.
    private func title(_ app: XCUIApplication) -> String {
        let bar: XCUIElement = app.navigationBars.firstMatch
        return bar.exists ? bar.identifier : ""
    }

    /// Le même genre de ligne, sans ses chiffres : inutile d'ouvrir trente sessions pareilles.
    private func family(_ label: String) -> String {
        return label.replacingOccurrences(of: "\\d+", with: "#", options: .regularExpression)
    }

    /// Ouvre un onglet de l'app entière. Vrai si on y est.
    private func openTab(_ tab: String, _ options: [String]) -> XCUIApplication? {
        let app: XCUIApplication = launch(options)
        let item: XCUIElement = app.tabBars.buttons[tab].firstMatch
        guard item.waitForExistence(timeout: 30) else { return nil }
        item.tap()
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    /// Touche une ligne d'après son nom, et dit si un écran s'est ouvert par-dessus (avec un retour).
    private func push(_ label: String, in app: XCUIApplication) -> Bool {
        let row: XCUIElement = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        guard row.exists, reveal(row, in: app) else { return false }
        let sheet: String = title(app)
        row.tap()
        Thread.sleep(forTimeInterval: 1.2)
        guard answers(app) else { return true }
        return backButton(app).exists && title(app) != sheet
    }

    /// Une app figée ne se voyait pas quand le robot s'arrêtait au premier écran : onglet, puis fiche, puis chaque ligne de la fiche.
    private func descend(_ tab: String) -> [String] {
        let options: [String] = ["-plt.uitest.demo", "-plt.uitest.all"]
        let risky: [String] = ["Supprimer", "Effacer", "Tout effacer", "Réinitialiser", "Appeler", "Itinéraire"]
        var frozen: [String] = []
        guard var app = openTab(tab, options) else { return ["\(tab) : onglet introuvable"] }
        var doors: [String] = []
        for control in controls(app, type: .button) where control.isEnabled && !control.label.isEmpty {
            if !doors.contains(where: { family($0) == family(control.label) }) { doors.append(control.label) }
        }
        let tabs: [String] = ["Accueil", "Planning", "Lieux", "Statistiques", "Outils"]
        for door in doors where !tabs.contains(door) && !risky.contains(where: { door.hasPrefix($0) }) {
            guard let fresh = openTab(tab, options) else { continue }
            app = fresh
            guard push(door, in: app) else { continue }
            if !answers(app) {
                note("FIGÉ|\(tab)|\(door)")
                frozen.append("\(tab) > \(door)")
                continue
            }
            let sheet: String = title(app)
            note("FICHE|\(tab)|\(door)|\(sheet)")
            var seen: Set<String> = []
            for control in controls(app, type: .button) where control.isEnabled && !control.label.isEmpty {
                let label: String = control.label
                if tabs.contains(label) || label == "Retour" || label == "Back" || label == tab { continue }
                if risky.contains(where: { label.hasPrefix($0) }) || !seen.insert(family(label)).inserted { continue }
                let row: XCUIElement = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
                if !row.exists || !reveal(row, in: app) { continue }
                row.tap()
                Thread.sleep(forTimeInterval: 1.2)
                var isThere: Bool = app.state == .runningForeground
                if isThere && !answers(app) {
                    note("FIGÉ|\(tab)|\(door)|\(label)")
                    picture(app, "fige-\(tab)-\(door)-\(label)")
                    frozen.append("\(tab) > \(door) > \(label)")
                    isThere = false
                }
                if isThere && systemAlert() == nil {
                    let now: String = title(app)
                    // Un écran de plus : on revient comme une personne. Rien d'ouvert : on continue là.
                    if backButton(app).exists && now != sheet {
                        note("LIGNE|\(tab)|\(sheet)|\(label)|\(now)")
                        backButton(app).tap()
                        Thread.sleep(forTimeInterval: 1)
                        if answers(app) && title(app) == sheet { continue }
                    }
                }
                if let alert = systemAlert() { refuse(alert) }
                guard let again = openTab(tab, options) else { break }
                app = again
                guard push(door, in: app) else { break }
            }
        }
        return frozen
    }

    private func crawlModules(part: Int, of parts: Int) -> [String] {
        let ids: [String] = ModuleRegistry.all.filter { !$0.isMandatory && $0.id != "biometric_lock" }.map { $0.id }
        var dead: [String] = []
        for (index, id) in ids.enumerated() where index % parts == part {
            dead += crawl(id, ["-plt.uitest.demo", "-plt.uitest.all"])
        }
        return dead
    }

    /// Les cadres des boutons sans nom d'un écran, sauf ceux posés dans un bouton nommé : iOS 26 range ainsi le bouton de ses menus,
    /// et VoiceOver lit le nom de celui du dessus.
    private func orphans(_ node: XCUIElementSnapshot, isNamed: Bool = false) -> [CGRect] {
        let isButton: Bool = node.elementType == .button
        var found: [CGRect] = isButton && node.label.isEmpty && !isNamed ? [node.frame] : []
        for child in node.children { found += orphans(child, isNamed: isNamed || (isButton && !node.label.isEmpty)) }
        return found
    }

    /// Les boutons sans nom d'un écran : VoiceOver dirait juste « bouton ».
    private func nameless(_ screen: String, _ arguments: [String]) -> [String] {
        let app: XCUIApplication = launch(arguments + ["-plt.uitest.screen", screen])
        Thread.sleep(forTimeInterval: 1)
        guard let root = try? app.snapshot() else { return ["\(screen) : écran illisible"] }
        let found: [String] = orphans(root).map { "\(screen) : \($0)" }
        if !found.isEmpty {
            for line in found { note("SANS NOM|\(line)") }
            print(app.debugDescription)
            picture(app, "sans-nom-\(screen)")
        }
        return found
    }

    // MARK: - Parcours

    // Un test par petit lot : une capture ratée par le simulateur arrête un lot, pas tout le parcours.

    func testEveryButtonHasAName() {
        var found: [String] = []
        for screen in ["accueil", "planning", "lieux", "stats", "outils", "reglages", "sessions", "session_ajout"] {
            found += nameless(screen, ["-plt.uitest.demo"])
        }
        for module in ModuleRegistry.all where !module.isMandatory && module.id != "biometric_lock" {
            found += nameless(module.id, ["-plt.uitest.demo", "-plt.uitest.all"])
        }
        XCTAssertEqual(found, [], "boutons sans nom")
    }

    func testScreenAccueil() {
        XCTAssertEqual(crawl("accueil", ["-plt.uitest.demo"]), [], "boutons sans effet")
    }

    func testScreenPlanning() {
        XCTAssertEqual(crawl("planning", ["-plt.uitest.demo"]), [], "boutons sans effet")
    }

    func testScreenLieux() {
        XCTAssertEqual(crawl("lieux", ["-plt.uitest.demo"]), [], "boutons sans effet")
    }

    /// Choisir une autre icône pour un lieu, puis la voir sur sa fiche et dans la liste.
    func testPlaceIconChoice() throws {
        let app: XCUIApplication = try XCTUnwrap(openTab("Lieux", ["-plt.uitest.demo"]))
        let place: XCUIElement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Épicerie Démo")).firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 20) && reveal(place, in: app), "lieu introuvable")
        picture(app, "icone-lieux")
        place.tap()
        Thread.sleep(forTimeInterval: 2)
        picture(app, "icone-fiche")
        let row: XCUIElement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Icône")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10) && reveal(row, in: app), "ligne Icône introuvable")
        row.tap()
        let search: XCUIElement = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "recherche introuvable")
        picture(app, "icone-choix")
        search.tap()
        search.typeText("piz")
        let pizza: XCUIElement = app.buttons["Pizzeria"].firstMatch
        XCTAssertTrue(pizza.waitForExistence(timeout: 10), "dessin introuvable")
        pizza.tap()
        let changed: XCUIElement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Icône", "Pizzeria")).firstMatch
        XCTAssertTrue(changed.waitForExistence(timeout: 10), "le choix n'est pas gardé")
        app.swipeDown()
        app.swipeDown()
        picture(app, "icone-fiche-pizza")
    }

    func testDeepLieux() {
        XCTAssertEqual(descend("Lieux"), [], "l'app se fige")
    }

    func testDeepAccueil() {
        XCTAssertEqual(descend("Accueil"), [], "l'app se fige")
    }

    func testDeepPlanning() {
        XCTAssertEqual(descend("Planning"), [], "l'app se fige")
    }

    func testDeepStats() {
        XCTAssertEqual(descend("Statistiques"), [], "l'app se fige")
    }

    func testScreenDepart() {
        XCTAssertEqual(crawl("travel_departure", ["-plt.uitest.demo", "-plt.uitest.all"]), [], "boutons sans effet")
    }

    func testScreenAgenda() {
        XCTAssertEqual(crawl("calendar_constraints", ["-plt.uitest.demo", "-plt.uitest.all"]), [], "boutons sans effet")
    }

    func testScreenWidgets() {
        XCTAssertEqual(crawl("live_activity_widgets", ["-plt.uitest.demo", "-plt.uitest.all"]), [], "boutons sans effet")
    }

    func testScreenStats() {
        XCTAssertEqual(crawl("stats", ["-plt.uitest.demo"]), [], "boutons sans effet")
    }

    func testScreenOutils() {
        XCTAssertEqual(crawl("outils", ["-plt.uitest.demo"]), [], "boutons sans effet")
    }

    func testScreenReglages() {
        XCTAssertEqual(crawl("reglages", ["-plt.uitest.demo"]), [], "boutons sans effet")
    }

    func testScreenSessions() {
        XCTAssertEqual(crawl("sessions", ["-plt.uitest.demo"]), [], "boutons sans effet")
    }

    func testScreenSessionAjout() {
        XCTAssertEqual(crawl("session_ajout", ["-plt.uitest.demo"]), [], "boutons sans effet")
    }

    // Premier jour : aucune donnée. Rien ne doit être sans issue.

    func testEmptyAccueil() {
        XCTAssertEqual(crawl("accueil", []), [], "boutons sans effet")
    }

    func testEmptyPlanning() {
        XCTAssertEqual(crawl("planning", []), [], "boutons sans effet")
    }

    func testEmptyLieux() {
        XCTAssertEqual(crawl("lieux", []), [], "boutons sans effet")
    }

    func testEmptyStats() {
        XCTAssertEqual(crawl("stats", []), [], "boutons sans effet")
    }

    func testEmptyOutils() {
        XCTAssertEqual(crawl("outils", []), [], "boutons sans effet")
    }

    func testModulesA1() {
        XCTAssertEqual(crawlModules(part: 0, of: 15), [], "boutons sans effet")
    }

    func testModulesA2() {
        XCTAssertEqual(crawlModules(part: 1, of: 15), [], "boutons sans effet")
    }

    func testModulesA3() {
        XCTAssertEqual(crawlModules(part: 2, of: 15), [], "boutons sans effet")
    }

    func testModulesA4() {
        XCTAssertEqual(crawlModules(part: 3, of: 15), [], "boutons sans effet")
    }

    func testModulesA5() {
        XCTAssertEqual(crawlModules(part: 4, of: 15), [], "boutons sans effet")
    }

    func testModulesB1() {
        XCTAssertEqual(crawlModules(part: 5, of: 15), [], "boutons sans effet")
    }

    func testModulesB2() {
        XCTAssertEqual(crawlModules(part: 6, of: 15), [], "boutons sans effet")
    }

    func testModulesB3() {
        XCTAssertEqual(crawlModules(part: 7, of: 15), [], "boutons sans effet")
    }

    func testModulesB4() {
        XCTAssertEqual(crawlModules(part: 8, of: 15), [], "boutons sans effet")
    }

    func testModulesB5() {
        XCTAssertEqual(crawlModules(part: 9, of: 15), [], "boutons sans effet")
    }

    func testModulesC1() {
        XCTAssertEqual(crawlModules(part: 10, of: 15), [], "boutons sans effet")
    }

    func testModulesC2() {
        XCTAssertEqual(crawlModules(part: 11, of: 15), [], "boutons sans effet")
    }

    func testModulesC3() {
        XCTAssertEqual(crawlModules(part: 12, of: 15), [], "boutons sans effet")
    }

    func testModulesC4() {
        XCTAssertEqual(crawlModules(part: 13, of: 15), [], "boutons sans effet")
    }

    func testModulesC5() {
        XCTAssertEqual(crawlModules(part: 14, of: 15), [], "boutons sans effet")
    }

    /// Une fonction coupée s'active en touchant n'importe où sur sa ligne.
    func testEveryFeatureTurnsOnFromItsRow() {
        let app: XCUIApplication = launch(["-plt.uitest.demo", "-plt.uitest.screen", "fonctionnalites"])
        var stuck: [String] = []
        // Par nom : l'ordre de l'arbre n'est pas celui de la requête, et chaque ligne contient un deuxième interrupteur sans nom.
        let names: [String] = controls(app, type: .switch).map { $0.label }.filter { !$0.isEmpty }
        // La liste raccourcit quand deux fonctions se réunissent (88 le 31 décembre) : ici on veut seulement qu'elle soit bien là.
        XCTAssertGreaterThan(Set(names).count, 60, "lignes de fonctions introuvables")
        let origin: XCUICoordinate = app.coordinate(withNormalizedOffset: .zero)
        // Toucher le nom d'une fonction éteinte montre ce qu'elle fait, sans l'allumer.
        if let name = names.first(where: { (app.switches[$0].firstMatch.value as? String) == "0" }) {
            let element: XCUIElement = app.switches[name].firstMatch
            _ = reveal(element, in: app)
            XCTAssertTrue(center(element, in: app), "\(name) inatteignable")
            origin.withOffset(CGVector(dx: 150, dy: element.frame.midY)).tap()
            let bar: XCUIElement = app.navigationBars["Fonction"]
            XCTAssertTrue(bar.waitForExistence(timeout: 5), "la ligne n'ouvre pas sa description")
            picture(app, "fonctionnalite-description")
            bar.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(element.waitForExistence(timeout: 5), "pas de retour à la liste")
            XCTAssertEqual(element.value as? String, "0", "regarder une fonction l'a allumée")
        }
        // L'interrupteur, lui, est au bout de la ligne.
        let edge: CGFloat = app.windows.firstMatch.frame.width - 64
        for name in names {
            let element: XCUIElement = app.switches[name].firstMatch
            guard (element.value as? String) == "0" else { continue }
            _ = reveal(element, in: app)
            guard center(element, in: app) else {
                stuck.append("\(name) (inatteignable)")
                continue
            }
            origin.withOffset(CGVector(dx: edge, dy: element.frame.midY)).tap()
            Thread.sleep(forTimeInterval: 0.4)
            if (element.value as? String) != "1" {
                stuck.append(name)
                note("NE S'ACTIVE PAS|fonctionnalites|\(name)")
                picture(app, "interrupteur-\(name)")
            }
            // Activer une alerte ouvre la demande d'iOS par-dessus la liste : répondre, comme on le ferait, avant la ligne suivante.
            if let alert = systemAlert() {
                note("DEMANDE IOS|fonctionnalites|\(name)|\(alert.label)")
                // Un toucher donné pendant que la fenêtre s'ouvre se perd : recommencer tant qu'elle est là.
                for _ in 0..<3 where alert.exists {
                    alert.buttons.element(boundBy: max(0, alert.buttons.count - 1)).tap()
                    Thread.sleep(forTimeInterval: 1.5)
                }
            }
        }
        picture(app, "fonctionnalites-fin")
        XCTAssertEqual(stuck, [])
    }

    // MARK: - Récap plein écran

    /// « Page 3 sur 9 » donne 3. Zéro quand le récap est fermé.
    private func recapPage(_ app: XCUIApplication) -> Int {
        let bar: XCUIElement = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "Page \\d+ sur \\d+")).firstMatch
        if !bar.waitForExistence(timeout: 5) { return 0 }
        return Int(bar.label.split(separator: " ").dropFirst().first ?? "") ?? 0
    }

    /// Il avance seul jusqu'au bocal, se rejoue, suit le doigt et se ferme en glissant vers le bas.
    func testRecapPlaysToTheJar() {
        let app: XCUIApplication = launch(["-plt.uitest.demo", "-plt.uitest.all", "-plt.uitest.screen", "recaps"])
        let cover: XCUIElement = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "voir en plein écran")).firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 20), "pas d'entrée vers le récap")
        XCTAssertTrue(reveal(cover, in: app))
        cover.tap()
        // Personne ne touche rien : les photos montrent les pages, les passages et le mouvement.
        for i in 0..<30 {
            Thread.sleep(forTimeInterval: 1)
            picture(app, "recap-\(i < 10 ? "0" : "")\(i)")
        }
        let keep: XCUIElement = app.buttons["Garder mon bocal"]
        XCTAssertTrue(keep.waitForExistence(timeout: 150), "le récap n'arrive pas seul au bocal")
        // Les pièces tombent, puis le couvercle et l'étiquette.
        for i in 0..<4 {
            Thread.sleep(forTimeInterval: 1.5)
            picture(app, "recap-bocal-\(i)")
        }
        let last: Int = recapPage(app)
        app.buttons["Revoir"].tap()
        let first: Int = recapPage(app)
        XCTAssertGreaterThan(first, 0)
        XCTAssertLessThan(first, last, "« Revoir » ne revient pas au début")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.45)).tap()
        let next: Int = recapPage(app)
        XCTAssertGreaterThan(next, first, "toucher à droite n'avance pas")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 4)
        note("RECAP|dernière \(last), début \(first), après un toucher \(next), après un appui de 4 s \(recapPage(app))")
        picture(app, "recap-apres-appui")

        let from: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        XCTAssertTrue(cover.waitForExistence(timeout: 10), "glisser vers le bas ne ferme pas")
        picture(app, "recap-ferme")
    }

    /// Ouvert une fois, un récap reste à portée : sur l'Accueil tant que sa période est là, dans Stats tout le temps.
    func testRecapCanBeSeenAgain() {
        let isOffered: NSPredicate = NSPredicate(format: "label ENDSWITH %@", "voir en plein écran")
        for screen in ["accueil", "stats"] {
            let app: XCUIApplication = launch(["-plt.uitest.demo", "-plt.uitest.all", "-plt.uitest.screen", screen])
            if screen == "stats" { app.buttons["Mois"].firstMatch.tap() }
            let cover: XCUIElement = app.buttons.matching(isOffered).firstMatch
            // L'Accueil n'en propose qu'à certaines dates, et le mois en cours peut être vide.
            if !cover.waitForExistence(timeout: 15) {
                note("RECAP|\(screen)|rien à proposer aujourd'hui")
                picture(app, "revoir-\(screen)-rien")
                continue
            }
            XCTAssertTrue(reveal(cover, in: app), "\(screen) : l'entrée ne se touche pas")
            picture(app, "revoir-\(screen)-avant")
            cover.tap()
            XCTAssertGreaterThan(recapPage(app), 0, "\(screen) : le récap ne s'ouvre pas")
            app.buttons["Fermer"].firstMatch.tap()
            let again: XCUIElement = screen == "stats" ? cover : app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Revoir t")).firstMatch
            XCTAssertTrue(again.waitForExistence(timeout: 10), "\(screen) : plus moyen de le revoir")
            XCTAssertTrue(reveal(again, in: app), "\(screen) : l'entrée pour le revoir ne se touche pas")
            picture(app, "revoir-\(screen)-apres")
            again.tap()
            XCTAssertGreaterThan(recapPage(app), 0, "\(screen) : le récap ne se rouvre pas")
        }
    }

    /// Glisse vers la droite, bien au milieu de l'écran : le bord d'iOS n'y est pour rien.
    private func swipeBack(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.46)))
        Thread.sleep(forTimeInterval: 1)
    }

    private func search(_ app: XCUIApplication, _ text: String) {
        let clear: XCUIElement = app.buttons["Effacer la recherche"]
        if clear.exists { clear.tap() }
        let field: XCUIElement = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "pas de recherche")
        field.tap()
        field.typeText(text)
    }

    /// Les gestes d'une vraie personne, dans l'app avec ses onglets : retoucher Outils, écrire un créneau et un frais, revenir en glissant.
    func testGesturesLikeAPerson() {
        let app: XCUIApplication = launch(["-plt.uitest.demo", "-plt.uitest.all"])
        let bar: XCUIElement = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 30))
        bar.buttons["Outils"].tap()
        let field: XCUIElement = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "Outils sans recherche")
        Thread.sleep(forTimeInterval: 1.5)
        picture(app, "gestes-outils")
        bar.buttons["Outils"].tap()
        let focused: XCTNSPredicateExpectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 8), .completed, "retoucher Outils n'ouvre pas la recherche")
        picture(app, "gestes-recherche")

        search(app, "samedi 14h 18h")
        let slot: XCUIElement = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Ajouter au planning")).firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 10), "le créneau écrit n'est pas proposé")
        picture(app, "gestes-creneau")
        slot.tap()
        let save: XCUIElement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label == %@", "Enregistrer 1", "Continuer")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15), "le créneau écrit n'arrive pas à la relecture")
        picture(app, "gestes-creneau-relu")
        swipeBack(app)
        picture(app, "gestes-retour")
        XCTAssertTrue(slot.waitForExistence(timeout: 10), "glisser au milieu de l'écran ne revient pas")

        // La catégorie est dite : un seul toucher suffit.
        search(app, "repas 8,50")
        let meal: XCUIElement = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Noter ce frais")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 10), "le repas écrit n'est pas proposé")
        meal.tap()
        let isNoted: XCUIElement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Repas", "Noté")).firstMatch
        XCTAssertTrue(isNoted.waitForExistence(timeout: 10), "le repas n'est pas noté en un toucher")
        picture(app, "gestes-repas")

        search(app, "frais 12")
        let expense: XCUIElement = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Noter ce frais")).firstMatch
        XCTAssertTrue(expense.waitForExistence(timeout: 10), "le frais écrit n'est pas proposé")
        expense.tap()
        let keep: XCUIElement = app.buttons["Enregistrer"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 15), "le frais ne s'ouvre pas rempli")
        picture(app, "gestes-frais")
        XCTAssertTrue(keep.isEnabled, "le montant écrit n'est pas dans le formulaire")
        swipeBack(app)
        // Le recul peut finir en deux temps quand iOS annule son animation : on attend l'écran d'avant, pas une durée fixe.
        let isGone: XCTNSPredicateExpectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.navigationBars["Frais"])
        XCTAssertEqual(XCTWaiter.wait(for: [isGone], timeout: 5), .completed, "glisser depuis une ligne du formulaire ne revient pas")

        search(app, "sombre")
        let theme: XCUIElement = app.buttons["Thème sombre"]
        XCTAssertTrue(theme.waitForExistence(timeout: 10), "le thème n'est pas proposé")
        theme.tap()
        Thread.sleep(forTimeInterval: 1)
        picture(app, "gestes-sombre")
        // Le clavier cache les onglets.
        field.typeText("\n")

        // Glisser sur les barres change de semaine : les deux photos se comparent.
        bar.buttons["Statistiques"].tap()
        Thread.sleep(forTimeInterval: 2)
        let before: String = fingerprint(app)
        picture(app, "gestes-stats-avant")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.42))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.42)))
        Thread.sleep(forTimeInterval: 1.5)
        picture(app, "gestes-stats-apres")
        note("GESTES|stats|\(before == fingerprint(app) ? "rien ne change" : "la période change")")
    }

    /// Revenir en glissant, depuis plusieurs endroits et à plusieurs vitesses.
    func testSwipeBackFromAnywhere() {
        let app: XCUIApplication = launch(["-plt.uitest.demo", "-plt.uitest.all"])
        let bar: XCUIElement = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 30))
        bar.buttons["Outils"].tap()
        // Une liste sans curseur ni période à changer : seul le retour peut prendre le geste.
        let door: XCUIElement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fonctions")).firstMatch
        func drag(_ from: CGVector, _ to: CGVector, _ speed: XCUIGestureVelocity) {
            app.coordinate(withNormalizedOffset: from)
                .press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: to), withVelocity: speed, thenHoldForDuration: 0)
        }
        func open() {
            XCTAssertTrue(door.waitForExistence(timeout: 10))
            door.tap()
            XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1.2)
        }
        let ways: [(String, () -> Void)] = [
            ("bord", { drag(CGVector(dx: 0.004, dy: 0.5), CGVector(dx: 0.85, dy: 0.5), .default) }),
            ("bord-encore", { drag(CGVector(dx: 0.004, dy: 0.62), CGVector(dx: 0.7, dy: 0.62), .slow) }),
            ("ligne", { drag(CGVector(dx: 0.3, dy: 0.45), CGVector(dx: 0.95, dy: 0.46), .default) }),
            ("ligne-vite", { drag(CGVector(dx: 0.3, dy: 0.45), CGVector(dx: 0.95, dy: 0.46), .fast) }),
            ("ligne-lent", { drag(CGVector(dx: 0.3, dy: 0.45), CGVector(dx: 0.95, dy: 0.46), .slow) }),
            ("ligne-encore", { drag(CGVector(dx: 0.3, dy: 0.45), CGVector(dx: 0.95, dy: 0.46), .default) }),
            ("ligne-court", { drag(CGVector(dx: 0.3, dy: 0.55), CGVector(dx: 0.75, dy: 0.55), .default) }),
            ("ligne-toujours", { drag(CGVector(dx: 0.35, dy: 0.62), CGVector(dx: 0.9, dy: 0.6), .default) }),
            ("titre", { drag(CGVector(dx: 0.2, dy: 0.17), CGVector(dx: 0.95, dy: 0.18), .default) }),
            ("bas", { drag(CGVector(dx: 0.3, dy: 0.8), CGVector(dx: 0.95, dy: 0.8), .fast) }),
            ("balayage", { app.swipeRight(velocity: .fast) })
        ]
        for (name, swipe) in ways {
            open()
            swipe()
            Thread.sleep(forTimeInterval: 1.5)
            let isHome: Bool = door.exists
            note("GESTES|retour|\(name)|\(isHome ? "revient" : "ne revient pas")")
            XCTAssertTrue(isHome, "glisser (\(name)) ne revient pas")
            if !isHome {
                app.navigationBars.buttons.firstMatch.tap()
                Thread.sleep(forTimeInterval: 1)
            }
        }
        // Un petit glissement, puis le doigt s'arrête : l'écran revient à sa place.
        open()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
            .press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45)), withVelocity: .slow, thenHoldForDuration: 0.6)
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertFalse(door.exists, "un petit glissement recule à tort")
        // Descendre puis aller un peu de côté reste un défilement.
        drag(CGVector(dx: 0.4, dy: 0.7), CGVector(dx: 0.55, dy: 0.3), .default)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(door.exists, "défiler recule à tort")
        app.terminate()
    }

    /// Glisser une ligne vers la gauche découvre ses boutons, à toute vitesse, et le bouton agit.
    func testRowSwipeShowsItsActions() {
        for (name, speed) in [("lent", XCUIGestureVelocity.slow), ("vite", XCUIGestureVelocity.fast)] {
            let app: XCUIApplication = launch(["-plt.uitest.demo", "-plt.uitest.screen", "sessions"])
            let row: XCUIElement = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Démo")).element(boundBy: 2)
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            let middle: CGFloat = row.frame.midY / app.frame.height
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
                .press(forDuration: 0.03, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)), withVelocity: speed, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1)
            picture(app, "ligne-\(name)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: middle)).tap()
            Thread.sleep(forTimeInterval: 1.2)
            picture(app, "ligne-\(name)-supprimer")
            let isDone: Bool = app.staticTexts["Session supprimée"].exists || app.buttons["Annuler : Session supprimée"].exists
            note("GESTES|ligne|\(name)|\(isDone ? "supprimée, annulable" : "rien")")
            XCTAssertTrue(isDone, "le bouton découvert (\(name)) ne fait rien")
            app.terminate()
        }
    }

    private func named(_ start: String, in app: XCUIApplication) -> XCUIElement {
        return app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// Un créneau à venir montre l'équipe, puis « Voir la journée » ferme la feuille et ouvre le jour. Deux fois : le retour doit laisser le Planning vivant.
    func testTeamOfTheDay() {
        guard let app = openTab("Planning", ["-plt.uitest.demo", "-plt.uitest.all", "-plt.uitest.team"]) else { return XCTFail("onglet introuvable") }
        for turn in 1...2 {
            let row: XCUIElement = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Avec Karim")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15) && reveal(row, in: app), "aucun créneau à venir ne dit avec qui (tour \(turn))")
            row.tap()
            XCTAssertTrue(app.staticTexts["Ton équipe"].waitForExistence(timeout: 10), "le créneau ne montre pas l'équipe (tour \(turn))")
            XCTAssertTrue(named("Marie-Charlotte D.", in: app).exists, "un nom manque dans le créneau")
            let more: XCUIElement = app.buttons["Voir 1 autre personne"]
            XCTAssertTrue(more.exists && reveal(more, in: app), "« Voir 1 autre personne » ne se touche pas")
            more.tap()
            XCTAssertTrue(named("Paul,", in: app).waitForExistence(timeout: 5), "Paul reste caché")
            picture(app, "equipe-creneau-\(turn)")
            let whole: XCUIElement = app.buttons["Voir la journée"]
            XCTAssertTrue(whole.exists && reveal(whole, in: app), "« Voir la journée » ne se touche pas")
            whole.tap()
            let isOpen: Bool = app.navigationBars["Jour"].waitForExistence(timeout: 8)
            Thread.sleep(forTimeInterval: 1)
            picture(app, "equipe-jour-\(turn)")
            note("EQUIPE|\(turn)|\(isOpen ? "jour ouvert" : "rien")|\(title(app))")
            XCTAssertTrue(isOpen, "« Voir la journée » n'ouvre pas le jour (tour \(turn))")
            XCTAssertTrue(answers(app), "l'app ne répond plus")
            for name in ["Karim,", "Marie-Charlotte D.,", "Paul,", "Pas prévus : Sam"] {
                XCTAssertTrue(named(name, in: app).exists, "\(name) manque dans la journée")
            }
            if !isOpen { return }
            backButton(app).tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        XCTAssertTrue(answers(app), "le Planning ne répond plus au retour")
    }

    /// L'écran suit le doigt : photographié depuis un autre fil pendant que le doigt est posé.
    func testScreenFollowsTheFinger() {
        let app: XCUIApplication = launch(["-plt.uitest.demo", "-plt.uitest.all"])
        let bar: XCUIElement = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 30))
        bar.buttons["Outils"].tap()
        let door: XCUIElement = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fonctions")).firstMatch
        XCTAssertTrue(door.waitForExistence(timeout: 10))
        door.tap()
        Thread.sleep(forTimeInterval: 2)
        let folder: URL = ParcoursUITests.folder
        for shot in 0..<14 {
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.6 + Double(shot) * 0.3) {
                let png: Data = XCUIScreen.main.screenshot().pngRepresentation
                try? png.write(to: folder.appendingPathComponent("suit-\(shot).png"))
            }
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45))
            .press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.45)), withVelocity: .slow, thenHoldForDuration: 2)
        Thread.sleep(forTimeInterval: 1.5)
        picture(app, "suit-fin")
        XCTAssertTrue(door.exists, "l'écran ne revient pas après avoir suivi le doigt")
    }

    /// Aucune demande d'autorisation avant un toucher, au premier lancement comme à chaque étape.
    func testFirstLaunchAsksNothingByItself() {
        let app: XCUIApplication = launch(["-plt.uitest.onboarding"])
        Thread.sleep(forTimeInterval: 3)
        picture(app, "premier-lancement")
        XCTAssertNil(systemAlert(), "demande iOS sans toucher")
    }
}
