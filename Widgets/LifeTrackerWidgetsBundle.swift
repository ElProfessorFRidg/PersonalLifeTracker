import SwiftUI
import WidgetKit

@main
struct LifeTrackerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CurrentSessionWidget()
        WorkedHoursWidget()
        PicksWidget()
        JarWidget()
        SessionLiveActivityWidget()
        FocusLiveActivityWidget()
        if #available(iOS 18.0, *) {
            SessionControl()
        }
    }
}
