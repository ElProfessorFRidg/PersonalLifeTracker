import SwiftUI
import WidgetKit

@main
struct LifeTrackerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        // Dix éléments au plus par liste : la ville a la sienne.
        HomeWidgets().body
        SessionLiveActivityWidget()
        FocusLiveActivityWidget()
        if #available(iOS 18.0, *) {
            SessionControl()
        }
    }
}

struct HomeWidgets: WidgetBundle {
    var body: some Widget {
        CurrentSessionWidget()
        WorkedHoursWidget()
        PlanWidget()
        PicksWidget()
        CityWidget()
        JarWidget()
        ExamWidget()
        BigDayWidget()
        TodoWidget()
        PaydayWidget()
    }
}
