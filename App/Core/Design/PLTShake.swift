import UIKit

extension Notification.Name {
    /// Le téléphone vient d'être secoué.
    static let pltShake: Notification.Name = Notification.Name("plt.shake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .pltShake, object: nil) }
        super.motionEnded(motion, with: event)
    }
}
