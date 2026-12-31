import SwiftUI

extension Place {
    /// Le pictogramme du lieu : ton choix, sinon ce que son nom raconte.
    var icon: PlaceIcon { return PlaceIconStore.shared.icon(uid: uid, name: name, type: type) }
    var iconFamily: PlaceIconFamily { return PlaceIcons.family(icon, type: type) }
}

extension PlaceIconFamily {
    var color: Color { return Color(hex: hex) }
}

/// Dessin blanc dans un rond de la couleur de sa famille : le même dans les listes et sur la carte.
struct PlaceIconBadge: View {
    let icon: PlaceIcon
    let family: PlaceIconFamily
    let side: CGFloat

    init(_ icon: PlaceIcon, family: PlaceIconFamily, side: CGFloat = 36) {
        self.icon = icon
        self.family = family
        self.side = side
    }

    var body: some View {
        Image(icon.asset)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(.white)
            .frame(width: side * 0.62, height: side * 0.62)
            .frame(width: side, height: side)
            .background(family.color.gradient, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Repère de carte : la pastille cerclée de blanc, sa pointe sur l'endroit exact. À ancrer par le bas.
struct PlacePin: View {
    let icon: PlaceIcon
    let family: PlaceIconFamily
    let side: CGFloat

    init(_ icon: PlaceIcon, family: PlaceIconFamily, side: CGFloat = 40) {
        self.icon = icon
        self.family = family
        self.side = side
    }

    var body: some View {
        VStack(spacing: -3) {
            PlaceIconBadge(icon, family: family, side: side)
                .padding(2.5)
                .background(.white, in: Circle())
                .zIndex(1)
            PlacePinTip()
                .fill(.white)
                .frame(width: 14, height: 9)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
    }
}

private struct PlacePinTip: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.midX + rect.width * 0.12, y: rect.midY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: rect.midX - rect.width * 0.12, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

/// Choisir le pictogramme d'un lieu, parmi tous.
struct PlaceIconPicker: View {
    let place: Place
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var search: String = ""

    init(place: Place) {
        self.place = place
    }

    private var automatic: PlaceIcon {
        return PlaceIconStore.shared.automatic(uid: place.uid, name: place.name, type: place.type)
    }

    private var hasChoice: Bool { return PlaceIconStore.shared.chosen[place.uid.uuidString] != nil }

    var body: some View {
        let groups: [(family: PlaceIconFamily, icons: [PlaceIcon])] = PlaceIcons.groups(search: search, type: place.type)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    if search.isEmpty && hasChoice {
                        PLTListGroup {
                            PLTRow(place: automatic, family: PlaceIcons.family(automatic, type: place.type), title: "Automatique", value: automatic.title,
                                   showsSeparator: false, action: { choose(nil) })
                        }
                    }
                    if groups.isEmpty { DOMention(text: "Aucune icône.") }
                    ForEach(groups, id: \.family) { (group: (family: PlaceIconFamily, icons: [PlaceIcon])) in
                        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                            PLTSectionHeader(title: group.family.title)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: Theme.Spacing.s, alignment: .top)], spacing: Theme.Spacing.m) {
                                ForEach(group.icons) { (icon: PlaceIcon) in cell(icon) }
                            }
                        }
                    }
                }
                .padding(Theme.Spacing.m)
            }
            .background(palette.background.ignoresSafeArea())
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Piscine, gare, bar")
            .navigationTitle("Icône")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    private func cell(_ icon: PlaceIcon) -> some View {
        let isOn: Bool = icon.id == place.icon.id
        return Button(action: { choose(icon) }) {
            VStack(spacing: Theme.Spacing.xs) {
                PlaceIconBadge(icon, family: PlaceIcons.family(icon, type: place.type), side: 48)
                    .padding(4)
                    .overlay { Circle().strokeBorder(isOn ? palette.textPrimary : .clear, lineWidth: 3) }
                Text(icon.title)
                    .font(.caption)
                    .foregroundStyle(isOn ? palette.textPrimary : palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(icon.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func choose(_ icon: PlaceIcon?) {
        PlaceIconStore.shared.choose(icon, for: place.uid)
        dismiss()
    }
}
