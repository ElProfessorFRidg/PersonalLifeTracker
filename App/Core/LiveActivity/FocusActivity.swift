import ActivityKit
import Foundation

/// La séance de concentration sur l'écran verrouillé. En plus du minuteur : sans elle, la séance et la sonnerie marchent pareil.
enum FocusActivity {
    static func start(end: Date, minutes: Int, species: Int) {
        guard ModuleFlag.isEnabled("live_activity_widgets"), LiveActivitySettings.isEnabled(),
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let old: [Activity<FocusActivityAttributes>] = Activity<FocusActivityAttributes>.activities
        let state: FocusActivityAttributes.ContentState = FocusActivityAttributes.ContentState(start: end.addingTimeInterval(-Double(minutes) * 60), end: end)
        // À la fin, iOS redessine tout seul et affiche « C'est fini ».
        _ = try? Activity.request(attributes: FocusActivityAttributes(minutes: minutes, species: species),
                                  content: ActivityContent(state: state, staleDate: end), pushType: nil)
        finish(old)
    }

    static func end() { finish(Activity<FocusActivityAttributes>.activities) }

    private static func finish(_ list: [Activity<FocusActivityAttributes>]) {
        if list.isEmpty { return }
        Task { for one in list { await one.end(nil, dismissalPolicy: .immediate) } }
    }
}
