import SwiftUI

/// Module shopping_list : une ligne fait la liste, rangée par rayon. Elle t'attend quand tu entres au magasin.
struct GroceriesView: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var data: GroceryData = GroceryData.load()
    @State private var text: String = ""
    /// Ce qui roule vers la caisse, le temps que le caddie sorte.
    @State private var leaving: [GroceryItem]? = nil
    @State private var trips: Int = 0
    @FocusState private var isTyping: Bool

    private var left: [GroceryItem] { return Groceries.left(data) }
    private var taken: [GroceryItem] { return data.items.filter { $0.isTaken } }

    var body: some View {
        PLTHeroScreen(title: "Courses", tone: .errand) {
            hero
        } content: {
            WalletHereButton()
            entry
            ForEach(Groceries.sections(data.items)) { (section: Groceries.Section) in aisle(section) }
        } bar: {
            if !taken.isEmpty {
                Button("C'est payé") { pay() }
                    .buttonStyle(.pltPrimary)
            }
        }
        .toolbar {
            if !left.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: Groceries.share(left)) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Envoyer la liste")
                }
            }
        }
        .onChange(of: data) { (_: GroceryData, value: GroceryData) in value.save() }
    }

    @ViewBuilder
    private var hero: some View {
        if data.items.isEmpty {
            ToolHeadline(trips > 0 ? "C'est rangé" : "Il manque quoi ?")
        } else if left.isEmpty {
            ToolHeadline("Tout y est")
        } else {
            PLTHeroFigure("\(left.count)", suffix: "à prendre")
        }
        GroceryCart(items: leaving ?? taken, trips: trips)
    }

    // MARK: Ajouter

    private var entry: some View {
        let ideas: [String] = Groceries.ideas(data, now: Date(), calendar: Calendar.current)
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("lait, 2 baguettes, pâtes", text: $text)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { add() }
                    .accessibilityLabel("Ajouter à la liste")
                if !text.isEmpty {
                    Button { add() } label: {
                        Image(systemName: "plus")
                            .font(.headline)
                            .foregroundStyle(palette.accentOn)
                            .frame(width: 44, height: 44)
                            .background(palette.accent, in: Circle())
                    }
                    .buttonStyle(.pltTap)
                    .accessibilityLabel("Ajouter")
                    .transition(.scale.combined(with: .opacity))
                }
            }
            if !ideas.isEmpty {
                DOFlowLayout {
                    ForEach(ideas, id: \.self) { (name: String) in
                        Button { add(name) } label: {
                            Label(name, systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                                .padding(.horizontal, Theme.Spacing.m)
                                .frame(minHeight: 44)
                                .overlay { Capsule().strokeBorder(palette.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.pltTap)
                        .accessibilityLabel("Ajouter \(name)")
                    }
                }
            }
        }
        .pltAnimation(.snappy(duration: 0.25), value: text.isEmpty)
    }

    private func add() {
        // Le clavier reste : on pense rarement à tout d'un coup. Vide, la touche le range.
        let line: String = text
        text = ""
        if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        add(line)
        isTyping = true
    }

    private func add(_ line: String) {
        withAnimation(.snappy) { data.items = Groceries.added(Groceries.read(line), to: data.items) }
    }

    // MARK: La liste

    private func aisle(_ section: Groceries.Section) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: section.aisle.title)
            PLTListGroup {
                ForEach(section.items) { (item: GroceryItem) in row(item, aisle: section.aisle, isLast: item.id == section.items.last?.id) }
            }
        }
    }

    private func row(_ item: GroceryItem, aisle: GroceryAisle, isLast: Bool) -> some View {
        Button { toggle(item) } label: {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: item.isTaken ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.isTaken ? palette.success : palette.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
                Text(item.name)
                    .font(.body.weight(.semibold))
                    .strikethrough(item.isTaken)
                    .foregroundStyle(item.isTaken ? palette.textSecondary : palette.textPrimary)
                Spacer(minLength: 0)
                if !item.amount.isEmpty {
                    Text(item.amount)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { if !isLast { Rectangle().fill(palette.separator).frame(height: 1).padding(.leading, 56) } }
        }
        .buttonStyle(.pltRow)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.name, item.amount].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(item.isTaken ? "Dans le caddie" : "À prendre")
        .accessibilityAddTraits(.isButton)
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(item) }])
    }

    private func toggle(_ item: GroceryItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { data.items[index].isTaken.toggle() }
    }

    private func remove(_ item: GroceryItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { _ = data.items.remove(at: index) }
        undoCenter?.register(message: "\(item.name) retiré") {
            $data.undo { $0.items.insert(item, at: min(index, $0.items.count)) }
        }
    }

    private func pay() {
        let before: GroceryData = data
        let next: GroceryData = Groceries.paid(data, now: Date())
        if !reducesMotion && !reducesAnimations {
            leaving = taken
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(560))
                leaving = nil
            }
        }
        trips += 1
        withAnimation(.snappy) { data = next }
        if next.items.isEmpty { NotificationCenter.default.post(name: .pltRain, object: nil) }
        undoCenter?.register(message: "\(Groceries.count(before.items.count - next.items.count)) payé\(before.items.count - next.items.count == 1 ? "" : "s")") {
            $data.undo { (all: inout GroceryData) in
                let items: [GroceryItem] = ItemRevert.items(before: before.items, after: next.items, now: all.items)
                all = before
                all.items = items
            }
        }
    }
}
