import AppIntents
import SwiftUI
import WidgetKit

/// Un toucher dans le Centre de contrôle, sur l'écran verrouillé ou avec le bouton Action (scénario BC). iOS 17 garde le widget et Raccourcis.
@available(iOS 18.0, *)
struct SessionControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "plt.control.session", provider: SessionControlProvider()) { (isRunning: Bool) in
            ControlWidgetToggle("Session", isOn: isRunning, action: ToggleSessionControlIntent()) { (isOn: Bool) in
                Label(isOn ? "En cours" : "Démarrer", systemImage: isOn ? "stop.fill" : "play.fill")
            }
        }
        .displayName("Session")
        .description("Démarre ou termine ta session.")
    }
}

/// Même instantané que les widgets.
@available(iOS 18.0, *)
struct SessionControlProvider: ControlValueProvider {
    var previewValue: Bool { return false }

    func currentValue() async throws -> Bool {
        guard case .ready(let snapshot) = WidgetContent.from(data: WidgetSnapshotFile.read()) else { return false }
        return snapshot.running != nil
    }
}
