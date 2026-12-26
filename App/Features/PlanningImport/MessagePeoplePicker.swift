import SwiftUI

/// Un message qui donne les horaires de plusieurs personnes : toucher son prénom garde les siens.
struct MessagePeoplePicker: View {
    let people: [String]
    var showsTitle: Bool = true
    let onPick: (String) -> Void

    var body: some View {
        if !people.isEmpty {
            if showsTitle { PLTSectionHeader(title: "Tu es qui ?") }
            PLTListGroup {
                ForEach(people, id: \.self) { (name: String) in
                    Button { onPick(name) } label: {
                        PLTRow(symbol: "person", title: name, showsChevron: true, showsSeparator: name != people.last)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }
}
