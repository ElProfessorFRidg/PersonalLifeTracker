import SwiftUI
import SwiftData
import UIKit
import LocalAuthentication
import Observation

/// Clés des réglages de confidentialité.
enum SecurityKeys {
    static let hideInSwitcher: String = "plt.privacy_shield.switcher"
    static let hideOnCapture: String = "plt.privacy_shield.capture"
    static let lockOn: String = "plt.biometric_lock.on"
    static let lockDelay: String = "plt.biometric_lock.delay"

    /// Réglage actif par défaut tant que l'utilisateur ne l'a pas coupé.
    static func isOnByDefault(_ key: String) -> Bool {
        return (UserDefaults.standard.object(forKey: key) as? Bool) ?? true
    }
}

enum DeviceAuth {
    enum Outcome {
        case success
        /// Aucun code sur l'iPhone : rien à vérifier, on n'enferme personne.
        case unavailable
        case refused
    }

    /// Vrai si l'iPhone a un code, avec ou sans Face ID.
    static var isAvailable: Bool {
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    /// Face ID ou Touch ID, puis le code de l'iPhone si ça échoue (géré par iOS).
    static func ask(reason: String) async -> Outcome {
        let context: LAContext = LAContext()
        context.localizedFallbackTitle = "Utiliser le code"
        if !context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) { return .unavailable }
        do {
            let ok: Bool = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return ok ? .success : .refused
        } catch let error as LAError where error.code == .passcodeNotSet {
            return .unavailable
        } catch {
            return .refused
        }
    }
}

/// État du verrou et du masque. Le masque est une fenêtre à part : un simple calque resterait sous les feuilles ouvertes.
@MainActor
@Observable
final class SecurityGuard {
    private(set) var isLocked: Bool = false
    private(set) var isAsking: Bool = false
    private(set) var isCaptured: Bool = false
    /// L'utilisateur a choisi de tout montrer pendant cette capture.
    var showsDuringCapture: Bool = false

    @ObservationIgnored private var leftAt: Date? = nil
    @ObservationIgnored private var hasStarted: Bool = false
    @ObservationIgnored private var askedThisTime: Bool = false
    @ObservationIgnored private var window: UIWindow? = nil

    init() {}

    func refreshCapture() {
        let captured: Bool = UIScreen.main.isCaptured
        if captured != isCaptured { isCaptured = captured }
        if !captured { showsDuringCapture = false }
    }

    func phaseChanged(_ phase: ScenePhase, lockOn: Bool, delay: Int, shieldOn: Bool, palette: Palette) {
        let now: Date = Date()
        if !lockOn { isLocked = false }
        switch phase {
        case .background:
            // Relance en arrière-plan sans jamais avoir été vue : le premier affichage restera un lancement.
            if !isLocked && hasStarted { leftAt = now }
            askedThisTime = false
            if lockOn && delay == 0 { isLocked = true }
            updateWindow(visible: isLocked || shieldOn, palette: palette)
        case .inactive:
            lockIfNeeded(lockOn: lockOn, delay: delay, now: now)
            updateWindow(visible: isLocked || shieldOn, palette: palette)
        case .active:
            lockIfNeeded(lockOn: lockOn, delay: delay, now: now)
            updateWindow(visible: isLocked, palette: palette)
            if isLocked && !askedThisTime {
                askedThisTime = true
                unlock(palette: palette)
            }
            askedThisTime = true
        @unknown default:
            break
        }
    }

    /// Au lancement, ou au retour après le délai. `askedThisTime` est remis à faux seulement par un vrai départ en arrière-plan : un simple passage « inactif » ne verrouille pas.
    private func lockIfNeeded(lockOn: Bool, delay: Int, now: Date) {
        if isLocked || isAsking { return }
        if !hasStarted {
            hasStarted = true
            isLocked = LockPolicy.shouldLock(isOn: lockOn, leftAt: nil, now: now, delay: delay)
        } else if let leftAt = leftAt, !askedThisTime {
            isLocked = LockPolicy.shouldLock(isOn: lockOn, leftAt: leftAt, now: now, delay: delay)
        }
    }

    func unlock(palette: Palette) {
        if isAsking { return }
        isAsking = true
        Task { @MainActor in
            let outcome: DeviceAuth.Outcome = await DeviceAuth.ask(reason: "Ouvre tes heures et ta paie.")
            isAsking = false
            switch outcome {
            case .success, .unavailable:
                isLocked = false
                leftAt = Date()
                askedThisTime = true
                updateWindow(visible: false, palette: palette)
            case .refused:
                break
            }
        }
    }

    private func updateWindow(visible: Bool, palette: Palette) {
        if !visible {
            window?.isHidden = true
            window = nil
            return
        }
        if window != nil { return }
        let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first else { return }
        let cover: UIWindow = UIWindow(windowScene: scene)
        cover.windowLevel = UIWindow.Level.alert + 1
        cover.rootViewController = UIHostingController(rootView: SecurityCover(guardian: self, palette: palette))
        cover.isHidden = false
        window = cover
    }
}

/// Écran opaque, avec le bouton de déverrouillage si l'app est verrouillée.
private struct SecurityCover: View {
    let guardian: SecurityGuard
    let palette: Palette

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack(spacing: Theme.Spacing.l) {
                Image(systemName: guardian.isLocked ? "lock.fill" : "eye.slash.fill")
                    .font(.largeTitle)
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                Text(guardian.isLocked ? "Life Tracker est verrouillé" : "Life Tracker")
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                if guardian.isLocked {
                    Button("Déverrouiller") { guardian.unlock(palette: palette) }
                        .buttonStyle(.pltPrimary)
                        .disabled(guardian.isAsking)
                    Text("Si Face ID ne marche pas, le code de ton iPhone suffit.")
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(Theme.Spacing.xl)
        }
        .environment(\.palette, palette)
    }
}

/// Verrou, masque du sélecteur d'apps, mode démo, et travail discret en arrière-plan. Posé une seule fois, dans RootView.
@MainActor
struct SecurityOverlay: ViewModifier {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.palette) private var palette
    @State private var guardian: SecurityGuard = SecurityGuard()

    private var lockOn: Bool {
        return modules.isActive("biometric_lock") && UserDefaults.standard.bool(forKey: SecurityKeys.lockOn)
    }

    private var shieldOn: Bool { return modules.isActive("privacy_shield") }

    private var masksCapture: Bool {
        return guardian.isCaptured && shieldOn && !guardian.showsDuringCapture && SecurityKeys.isOnByDefault(SecurityKeys.hideOnCapture)
    }

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            banner
            stage(content)
        }
        .overlay {
            // Filet si la fenêtre du masque n'a pas pu s'ouvrir (tout premier affichage).
            if guardian.isLocked { SecurityCover(guardian: guardian, palette: palette) }
        }
        .onChange(of: scenePhase, initial: true) { (_: ScenePhase, phase: ScenePhase) in
            guardian.refreshCapture()
            guardian.phaseChanged(phase, lockOn: lockOn, delay: UserDefaults.standard.integer(forKey: SecurityKeys.lockDelay),
                                  shieldOn: shieldOn && SecurityKeys.isOnByDefault(SecurityKeys.hideInSwitcher), palette: palette)
            if phase == .background {
                DonneesBackground.run(context: context, backupOn: modules.isActive("folder_backup"), sealOn: modules.isActive("tamper_log"))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { (_: Notification) in
            guardian.refreshCapture()
        }
    }

    @ViewBuilder
    private var banner: some View {
        if DemoMode.shared.isOn {
            SecurityBanner(text: "MODE DÉMO, données inventées", actionTitle: "Quitter", action: { DemoMode.shared.isOn = false })
        } else if masksCapture {
            SecurityBanner(text: "Capture en cours, contenu masqué", actionTitle: "Montrer", action: { guardian.showsDuringCapture = true })
        }
    }

    @ViewBuilder
    private func stage(_ content: Content) -> some View {
        if DemoMode.shared.isOn, let demo = DemoStage.current() {
            content
                .environment(demo.modules)
                .modelContainer(demo.container)
        } else {
            content
                .redacted(reason: masksCapture ? RedactionReasons.placeholder : RedactionReasons())
        }
    }
}

private struct SecurityBanner: View {
    @Environment(\.palette) private var palette
    let text: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.accentOn)
            Spacer(minLength: Theme.Spacing.s)
            Button(actionTitle, action: action)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.accentOn)
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .background(palette.accent.ignoresSafeArea(edges: .top))
    }
}
