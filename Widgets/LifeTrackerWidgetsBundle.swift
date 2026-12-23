import SwiftUI
import WidgetKit

@main
struct LifeTrackerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CurrentSessionWidget()
        WorkedHoursWidget()
        SessionLiveActivityWidget()
        if #available(iOS 18.0, *) {
            SessionControl()
        }
    }
}
