import SwiftUI
import WidgetKit

/// Le bocal d'épargne sur l'écran d'accueil. Un toucher ouvre Épargne.
struct JarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.jar", provider: SnapshotProvider()) { entry in
            JarWidgetView(entry: entry)
        }
        .configurationDisplayName("Bocal d'épargne")
        .description("Ton objectif se remplit.")
        .supportedFamilies([.systemSmall])
    }
}

private struct JarWidgetView: View {
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackdrop(tone: .work) }
            .widgetURL(WidgetLink.url(for: "savings"))
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            if let jar = snapshot.jar {
                WidgetJarFace(jar: jar)
            } else {
                Text("Aucun objectif")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.dark.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }
}
