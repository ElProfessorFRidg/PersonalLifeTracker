import SwiftData
import SwiftUI
import XCTest
@testable import PersonalLifeTracker

/// Une seule lecture à la racine : chaque écran dessous suit quand même l'ajout, la correction et la suppression.
@MainActor
final class FactsSharingTests: XCTestCase {
    @MainActor
    private final class Seen {
        var inside: [String] = []
        var alone: [String] = []
    }

    private struct Probe: View {
        let write: ([String]) -> Void

        var body: some View {
            FactsReader { (facts: AppFacts) in
                let notes: [String] = facts.sessions.map { $0.note }
                Text("\(notes.count)").onChange(of: notes, initial: true) { (_: [String], value: [String]) in write(value) }
            }
        }
    }

    func testScreensFollowTheSharedReading() throws {
        let container: ModelContainer = try AppModelContainer.make(inMemory: true)
        let other: ModelContainer = try AppModelContainer.make(inMemory: true)
        let context: ModelContext = container.mainContext
        let settings: AppSettings = AppSettings(defaults: UserDefaults(suiteName: "PLTFacts.\(UUID().uuidString)") ?? UserDefaults.standard)
        let start: Date = Date(timeIntervalSince1970: 1_790_000_000)
        let first: WorkSession = WorkSession(activity: .work, start: start, end: start.addingTimeInterval(3600), place: nil, source: .manual, isConfirmed: true)
        first.note = "un"
        context.insert(first)
        try context.save()

        let seen: Seen = Seen()
        let root: AnyView = AnyView(VStack {
            NavigationStack { Probe { seen.inside = $0 } }
            // Une autre base (le mode démo) ne reçoit pas la lecture de la racine.
            Probe { seen.alone = $0 }.modelContainer(other)
        }
        .sharesFacts().environment(settings).modelContainer(container))
        let host: UIHostingController<AnyView> = UIHostingController(rootView: root)
        let scene: UIWindowScene? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window: UIWindow = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func wait(_ expected: [String], _ step: String) {
            let limit: Date = Date().addingTimeInterval(5)
            while seen.inside != expected && Date() < limit {
                host.view.layoutIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            XCTAssertEqual(seen.inside, expected, step)
        }

        wait(["un"], "à l'ouverture")
        XCTAssertEqual(seen.alone, [])
        let second: WorkSession = WorkSession(activity: .work, start: start.addingTimeInterval(86_400), end: start.addingTimeInterval(90_000), place: nil, source: .manual, isConfirmed: true)
        second.note = "deux"
        context.insert(second)
        try context.save()
        wait(["un", "deux"], "après un ajout")
        second.note = "trois"
        try context.save()
        wait(["un", "trois"], "après une correction")
        context.delete(first)
        try context.save()
        wait(["trois"], "après une suppression")
        XCTAssertEqual(seen.alone, [])
    }
}
