import SwiftUI
import WidgetKit

@main
struct LifeTrackerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CurrentSessionWidget()
        WorkedHoursWidget()
        PlanWidget()
        PicksWidget()
        JarWidget()
        ExamWidget()
        BigDayWidget()
        SessionLiveActivityWidget()
        FocusLiveActivityWidget()
        if #available(iOS 18.0, *) {
            SessionControl()
        }
    }
}
