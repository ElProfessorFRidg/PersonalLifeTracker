import SwiftUI
import UIKit

/// Fonction ouverte par un rappel.
struct OpenedModule: Identifiable, Equatable {
    let id: String
}

/// Ce qui ouvre l'app depuis l'extérieur : un planning partagé, l'appui long sur l'icône, un rappel touché.
@MainActor
@Observable
final class AppEntry {
    static let shared: AppEntry = AppEntry()

    enum QuickAction: String {
        case start = "plt.quick.start"
        case stop = "plt.quick.stop"
        case planning = "plt.quick.planning"
    }

    /// Gardée jusqu'à l'affichage des onglets : l'app peut être en plein lancement.
    var action: QuickAction?
    var showsImport: Bool = false
    var openedModule: OpenedModule?
    /// Pages du planning reçu.
    private(set) var pages: [UIImage] = []
    /// Feuilles d'un classeur Excel reçu.
    private(set) var sheets: [SpreadsheetSheet]?
    /// Texte d'un fichier de calendrier ou d'un tableau reçu.
    private(set) var text: String?

    /// Photo, PDF, classeur ou fichier de calendrier ouvert « avec » l'app. La copie déposée par iOS est effacée une fois lue.
    func open(_ url: URL) {
        guard url.isFileURL else { return }
        let hasAccess: Bool = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        let data: Data? = try? Data(contentsOf: url)
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
        // Une liste vide s'affiche aussi : l'import dit que le fichier est illisible.
        pages = []
        sheets = nil
        text = nil
        switch PlanningImportFile.read(data ?? Data(), fileExtension: url.pathExtension) {
        case .pages(let found): pages = found
        case .sheets(let found): sheets = found
        case .text(let found): text = found
        }
        showsImport = true
    }

    func openImport() {
        pages = []
        sheets = nil
        text = nil
        showsImport = true
    }

    /// Les raccourcis suivent l'état : Démarrer, ou Arrêter quand une session tourne.
    static func refreshShortcuts(isRunning: Bool) {
        let first: UIApplicationShortcutItem = isRunning
            ? item(.stop, title: "Arrêter la session", symbol: "stop.fill")
            : item(.start, title: "Démarrer une session", symbol: "play.fill")
        UIApplication.shared.shortcutItems = [first, item(.planning, title: "Importer un planning", symbol: "doc.viewfinder")]
    }

    private static func item(_ action: QuickAction, title: String, symbol: String) -> UIApplicationShortcutItem {
        return UIApplicationShortcutItem(type: action.rawValue, localizedTitle: title, localizedSubtitle: nil,
                                         icon: UIApplicationShortcutIcon(systemImageName: symbol), userInfo: nil)
    }
}

/// Reçoit les raccourcis de l'icône, que SwiftUI ne transmet pas.
final class AppEntryDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { AppEntry.shared.action = AppEntry.QuickAction(rawValue: item.type) }
        let configuration: UISceneConfiguration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = AppEntrySceneDelegate.self
        return configuration
    }
}

final class AppEntrySceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        AppEntry.shared.action = AppEntry.QuickAction(rawValue: shortcutItem.type)
        completionHandler(true)
    }
}
