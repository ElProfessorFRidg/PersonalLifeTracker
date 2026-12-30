import SwiftUI
import SwiftData

/// Onglet Outils : recherche, la fonction la plus utile maintenant en grand, les favoris en tuiles, puis les thèmes repliés.
struct OutilsView: View {
    /// Change quand il faut ouvrir le clavier de la recherche.
    let searchCall: Int
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @AppStorage(PinnedTools.key) private var pinnedRaw: String = PinnedTools.defaultRaw
    @AppStorage(RecentTools.key) private var recentRaw: String = ""
    @State private var query: String
    @State private var isTyping: Bool = false
    @AppStorage("plt.search.recent") private var searchesRaw: String = ""
    @State private var isEditing: Bool = false
    @State private var openThemes: Set<String> = []
    @State private var visit: Int = 0
    @State private var cache: OutilsCache = OutilsCache()
    @State private var hold: NotedHold = NotedHold()
    @Namespace private var zoom

    init(searchCall: Int = 0, query: String = "") {
        self.searchCall = searchCall
        _query = State(initialValue: query)
    }

    private var isSearching: Bool {
        return !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var motion: Animation? {
        return reducesAnimations || reducesMotion ? nil : .spring(duration: 0.3)
    }

    var body: some View {
        FactsReader { facts in
            screen(facts, board: cache.board(facts: facts, modules: modules, visit: visit, money: { settings.privateMoney($0) }))
        }
        // Au retour d'un écran, un réglage a pu changer une valeur.
        .onAppear { visit += 1 }
    }

    private func isStudent(_ board: OutilsBoard, _ facts: AppFacts) -> Bool {
        return board.nextClass != nil || facts.shifts.contains(where: { $0.activity == .education })
    }

    private func examples(_ facts: AppFacts, isStudent: Bool) -> [String] {
        return PhraseExamples.list(facts: facts, isStudent: isStudent, categories: ArgentExpensesData.load().categories, now: Date(), calendar: Calendar.current)
    }

    private func screen(_ facts: AppFacts, board: OutilsBoard) -> some View {
        PLTHeroScreen(title: "Outils", isRoot: true, tone: board.running?.tone ?? .neutral) {
            titleLine
            ToolSearchField(placeholder: typeSize.isAccessibilitySize ? "Chercher" : "Outil, session, horaire",
                            examples: typeSize.isAccessibilitySize ? [] : examples(facts, isStudent: isStudent(board, facts)), query: $query, call: searchCall, onTyping: { isTyping = $0 })
                .onSubmit { remember() }
        } content: {
            if isSearching {
                OutilsSearchResults(query: query, facts: facts, board: board, index: searchIndex(facts), hold: hold, ask: { query = $0 })
            } else {
                if isTyping { searches }
                if !isEditing { SmartStrip(spot: .home) }
                favorites(board, isNew: facts.sessions.isEmpty && facts.shifts.isEmpty,
                          isStudent: isStudent(board, facts))
                recents(board)
                sections(board)
                allFeaturesLink
            }
        }
    }

    private var titleLine: some View {
        HStack(spacing: Theme.Spacing.s) {
            ToolHeadline("Outils")
            NavigationLink {
                PLTLazyScreen { ReglagesView() }
            } label: {
                PLTHeroIcon(systemName: "gearshape")
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Réglages")
        }
    }

    /// Une fonction coupée sort de la recherche, la recherche dans les données aussi.
    private func searchIndex(_ facts: AppFacts) -> BLSearchIndex {
        return cache.index(facts: facts)
    }

    private var searchList: [String] { return searchesRaw.split(separator: "\n").map(String.init) }

    private func remember() {
        let clean: String = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return }
        searchesRaw = Array(([clean] + searchList.filter { $0 != clean }).prefix(6)).joined(separator: "\n")
    }

    /// Tes dernières recherches et questions, dès que la barre s'ouvre.
    @ViewBuilder
    private var searches: some View {
        let list: [String] = searchList
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Récentes", actionTitle: "Effacer") { searchesRaw = "" }
                PLTListGroup {
                    ForEach(list, id: \.self) { (text: String) in
                        PLTRow(symbol: "clock", title: text, showsSeparator: text != list.last) { query = text }
                    }
                }
            }
        }
    }

    // MARK: Favoris

    private func isPinned(_ id: String) -> Bool {
        return PinnedTools.decode(pinnedRaw).contains(id)
    }

    private func togglePin(_ id: String) {
        withAnimation(motion) { pinnedRaw = PinnedTools.toggled(id, in: pinnedRaw) }
    }

    @ViewBuilder
    private func favorites(_ board: OutilsBoard, isNew: Bool, isStudent: Bool) -> some View {
        let ids: [String] = PinnedTools.decode(pinnedRaw)
        let featuredID: String? = isEditing ? nil : OutilsValues.featured(pinned: ids, values: board.values, isRunning: board.running != nil,
                                                                         nextClass: board.nextClass, isNew: isNew, now: Date())
        let pinned: [ModuleDefinition] = ids.compactMap { (id: String) -> ModuleDefinition? in board.tools.first(where: { $0.id == id }) }
            .filter { $0.id != featuredID }
        if let module = board.tools.first(where: { $0.id == featuredID }), let value = board.values[module.id] {
            featured(module, value: value)
        }
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Favoris", actionTitle: isEditing ? "Terminé" : "Modifier",
                             action: { withAnimation(motion) { isEditing.toggle() } })
            if isEditing || (pinned.isEmpty && featuredID == nil) {
                NavigationLink {
                    ToolSortView(isStudent: isStudent)
                } label: {
                    PLTListGroup {
                        PLTRow(symbol: "rectangle.stack.fill", title: "Choisir en glissant", showsChevron: true, showsSeparator: false)
                    }
                }
                .buttonStyle(.pltRow)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if pinned.isEmpty && featuredID == nil {
                PLTListGroup {
                    PLTRow(symbol: "star", title: isEditing ? "Touche un thème puis une fonction" : "Choisir des favoris",
                           showsSeparator: false, action: isEditing ? nil : { withAnimation(motion) { isEditing = true } })
                }
            } else {
                // Un nombre impair ne laisse pas de trou : la dernière tuile prend toute la largeur.
                let perRow: Int = typeSize.isAccessibilitySize ? 1 : 2
                VStack(spacing: 12) {
                    ForEach(Array(stride(from: 0, to: pinned.count, by: perRow)), id: \.self) { (first: Int) in
                        HStack(spacing: 12) {
                            ForEach(pinned[first..<min(first + perRow, pinned.count)]) { (module: ModuleDefinition) in
                                tile(module, value: board.values[module.id], missing: board.missing[module.id])
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: Récents

    /// Les dernières fonctions ouvertes qui ne sont pas déjà en favori.
    @ViewBuilder
    private func recents(_ board: OutilsBoard) -> some View {
        let pinned: Set<String> = Set(PinnedTools.decode(pinnedRaw))
        let shown: [ModuleDefinition] = Array(RecentTools.decode(recentRaw)
            .filter { !pinned.contains($0) }
            .compactMap { (id: String) -> ModuleDefinition? in board.tools.first(where: { $0.id == id }) }
            .prefix(3))
        if !isEditing && !shown.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Récents")
                PLTListGroup {
                    ForEach(shown) { (module: ModuleDefinition) in
                        toolRow(module, value: board.values[module.id], isLast: module.id == shown.last?.id)
                    }
                }
            }
        }
    }

    /// La tuile large : le chiffre en grand, dessiné quand il y a un avancement.
    private func featured(_ module: ModuleDefinition, value: OutilsValue) -> some View {
        NavigationLink {
            ModuleScreenHost(moduleID: module.id).pltZoomTarget(module.id, in: zoom)
        } label: {
            PLTCard(isNow: true, tone: value.activity?.tone ?? .neutral) {
                HStack(spacing: Theme.Spacing.s) {
                    Label(ModuleIcons.shortTitle(for: module), systemImage: ModuleIcons.symbol(for: module.id))
                        .font(.headline)
                    Spacer(minLength: Theme.Spacing.s)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                PLTHeroFigure(value.text)
                PLTHeroCaption(value.caption)
                if let done = value.done {
                    PLTGauge(done: done, planned: value.planned, target: value.target, tone: value.activity?.tone ?? .neutral,
                             summary: "\(value.text) \(value.caption)")
                }
            }
        }
        .buttonStyle(.pltTap)
        .pltZoomSource(module.id, in: zoom)
        .contextMenu { pinButton(module) }
    }

    @ViewBuilder
    private func tile(_ module: ModuleDefinition, value: OutilsValue?, missing: String?) -> some View {
        if isEditing {
            Button {
                togglePin(module.id)
            } label: {
                tileContent(module, value: nil)
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Retirer \(ModuleIcons.shortTitle(for: module)) des favoris")
        } else {
            NavigationLink {
                ModuleScreenHost(moduleID: module.id).pltZoomTarget(module.id, in: zoom)
            } label: {
                tileContent(module, value: value, missing: missing)
            }
            .buttonStyle(.pltTap)
            .pltZoomSource(module.id, in: zoom)
            .contextMenu { pinButton(module) }
        }
    }

    private func tileContent(_ module: ModuleDefinition, value: OutilsValue?, missing: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .top) {
                ToolGlyph(moduleID: module.id, tone: value?.activity?.tone ?? .accent)
                Spacer(minLength: 0)
                if isEditing { star(isOn: true) }
            }
            Spacer(minLength: Theme.Spacing.s)
            if let value = value {
                Text(ModuleIcons.shortTitle(for: module))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                ToolFigure(value.text)
                Text(value.caption)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            } else {
                Text(ModuleIcons.shortTitle(for: module))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                if let missing = missing {
                    Text(missing)
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 132, maxHeight: .infinity, alignment: .topLeading)
        .modifier(PLTGroupBackground(color: palette.surface))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
    }

    private func star(isOn: Bool) -> some View {
        Image(systemName: isOn ? "star.fill" : "star")
            .font(.body)
            .foregroundStyle(palette.accent)
            .accessibilityHidden(true)
    }

    private func pinButton(_ module: ModuleDefinition) -> some View {
        let pinned: Bool = isPinned(module.id)
        return Button {
            togglePin(module.id)
        } label: {
            Label(pinned ? "Retirer des favoris" : "Mettre en favori", systemImage: pinned ? "star.slash" : "star")
        }
    }

    // MARK: Thèmes

    @ViewBuilder
    private func sections(_ board: OutilsBoard) -> some View {
        let groups: [ModuleCatalog.Group] = board.groups
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Par sujet")
                PLTListGroup {
                    ForEach(groups) { (group: ModuleCatalog.Group) in
                        themeHeader(group, isLast: group.id == groups.last?.id && !openThemes.contains(group.theme))
                        if openThemes.contains(group.theme) {
                            ForEach(group.modules) { (module: ModuleDefinition) in
                                toolRow(module, value: board.values[module.id],
                                        isLast: group.id == groups.last?.id && module.id == group.modules.last?.id)
                            }
                        }
                    }
                }
            }
        }
    }

    private func themeHeader(_ group: ModuleCatalog.Group, isLast: Bool) -> some View {
        let open: Bool = openThemes.contains(group.theme)
        return Button {
            withAnimation(motion) {
                if open { openThemes.remove(group.theme) } else { openThemes.insert(group.theme) }
            }
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(group.theme)
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                    // Ce qu'il y a dedans se lit sans l'ouvrir.
                    if !open {
                        Text(group.modules.prefix(4).map { ModuleIcons.shortTitle(for: $0) }.joined(separator: ", "))
                            .font(.footnote)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                            .transition(.opacity)
                    }
                }
                .padding(.vertical, Theme.Spacing.s)
                Spacer(minLength: Theme.Spacing.s)
                Text("\(group.modules.count)")
                    .font(.system(.body, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .rotationEffect(.degrees(open ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(open ? "Ouvert" : "Fermé")
    }

    @ViewBuilder
    private func toolRow(_ module: ModuleDefinition, value: OutilsValue?, isLast: Bool) -> some View {
        if isEditing {
            Button {
                togglePin(module.id)
            } label: {
                HStack(spacing: 0) {
                    PLTRow(symbol: ModuleIcons.symbol(for: module.id), title: ModuleIcons.shortTitle(for: module), showsSeparator: false)
                    star(isOn: isPinned(module.id)).padding(.trailing, Theme.Spacing.m)
                }
                .overlay(alignment: .bottom) { if !isLast { DODivider() } }
            }
            .buttonStyle(.pltRow)
            .accessibilityValue(isPinned(module.id) ? "Favori" : "Pas en favori")
        } else {
            NavigationLink {
                ModuleScreenHost(moduleID: module.id)
            } label: {
                PLTRow(symbol: ModuleIcons.symbol(for: module.id), title: ModuleIcons.shortTitle(for: module), value: value?.rowText,
                       showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.pltRow)
            .contextMenu { pinButton(module) }
            .accessibilityHint(module.summary)
        }
    }

    private var allFeaturesLink: some View {
        let asleep: Int = ModuleCatalog.optionalModules().filter { $0.isAvailable && !modules.isEnabled($0.id) }.count
        return NavigationLink {
            FonctionnalitesView()
        } label: {
            PLTListGroup {
                PLTRow(symbol: "switch.2", title: "Fonctions",
                       value: asleep == 0 ? nil : DonneesText.plural(asleep, "coupée", "coupées"),
                       showsChevron: true, showsSeparator: false)
            }
        }
        .buttonStyle(.pltRow)
    }
}

/// Résultats : la meilleure fonction en grand, les autres, puis tes données.
private struct OutilsSearchResults: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Query private var places: [Place]
    /// Relu à chaque nouvelle recherche, pas à chaque lettre.
    @State private var notes: Memo<Int, BLSearchIndex> = Memo()
    let query: String
    let facts: AppFacts
    let board: OutilsBoard
    let index: BLSearchIndex
    let hold: NotedHold
    /// Remplace la recherche par une question, qui a sa réponse sur place.
    let ask: (String) -> Void

    var body: some View {
        let ids: Set<String> = Set(board.tools.map { $0.id })
        let off: Set<String> = Set(board.inactive.map { $0.id })
        let hits: [ModuleDefinition] = ModuleCatalog.ranked(query: OutilsSearch.essential(query))
        // Une phrase dont un seul mot parle d'une fonction la trouve quand même.
        let ranked: [ModuleDefinition] = hits.isEmpty ? [AskTopics.closest(query)].compactMap { $0 } : hits
        let tools: [ModuleDefinition] = ranked.filter { ids.contains($0.id) || ToolMerges.settings.contains($0.id) }
        let inactive: [ModuleDefinition] = Array(ranked.filter { off.contains($0.id) }.prefix(5))
        let pages: [AppPage] = Array(AppPage.search(OutilsSearch.essential(query)).filter { (page: AppPage) -> Bool in !tools.contains { $0.id == page.toolID } }.prefix(3))
        // « J'ai fini à 21 h 30 hier » : la correction d'abord, elle attend un oui.
        let told: VoiceResult? = AskReading.correction(query, facts: facts, now: Date(), calendar: Calendar.current)
        let wish: QuickWish? = told != nil ? nil : QuickWish.read(query, categories: ArgentExpensesData.load().categories, subjects: board.subjects + NotedActions.gradeSubjects(), facts: facts, noted: hold.things(for: query), isRunning: facts.running != nil,
                                              now: Date(), calendar: Calendar.current)
        let reply: AskAnswer? = wish == nil && told == nil ? answer : nil
        let wantsData: Bool = query.trimmingCharacters(in: .whitespaces).count >= 2
        let noted: [BLSearchItem] = wantsData ? notes(0) { BLSearchIndex(NotedSearchReader.items(settings: settings)) }.search(query, limit: 8) : []
        let found: [BLSearchItem] = noted + (wantsData ? index.search(query, limit: 20 - noted.count) : [])
        let secret: SecretWords.Reply? = SecretWords.reply(to: query)
        // « Bana » en rayon : le code tout de suite.
        let till: TillCode? = wish == nil && told == nil && modules.isActive(TillCodes.moduleID) ? TillCodes.quick(query, in: TillCodesData.load().codes) : nil
        if let secret = secret { secretCard(secret) }
        if let told = told { VoiceChangeCard(result: told).id(query) }
        if let wish = wish { QuickWishCard(wish: wish, query: query, facts: facts) }
        if let reply = reply {
            replyCard(reply)
            // Le message, la page ou l'écran qui règle la question, avant la liste des fonctions.
            if reply.message != nil || reply.page != nil || reply.moduleID != nil { AskFollowUp(question: query, answer: reply) }
            PLTListGroup {
                NavigationLink { AskView(asked: query) } label: {
                    PLTRow(symbol: ModuleIcons.symbol(for: "ask_assistant"), title: "Poser une autre question", showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.pltRow)
            }
        }
        if let till = till {
            NavigationLink { TillCodesView() } label: { TillDisplay(title: till.name, digits: till.code) }
                .buttonStyle(.pltTap)
        }
        if let best = tools.first {
            bestResult(best, value: board.values[best.id])
        }
        if tools.count > 1 {
            others(Array(tools.dropFirst()))
        }
        if !pages.isEmpty {
            pageList(pages)
        }
        if !inactive.isEmpty {
            inactiveList(inactive)
        }
        if !found.isEmpty {
            data(found)
        }
        if tools.isEmpty && found.isEmpty && pages.isEmpty && inactive.isEmpty && reply == nil && secret == nil && wish == nil && till == nil {
            PLTCard { PLTEmptyState(symbol: "magnifyingglass", title: "Aucun résultat") }
            if modules.isActive("ask_assistant") {
                DOSuggestions(items: AskMoment.suggestions(isWorking: board.running == .work, now: Date(), calendar: Calendar.current, limit: 3), action: ask)
            }
        }
    }

    /// « Je bosse quand ? » tapé dans la recherche a sa réponse, sans ouvrir l'outil.
    private var answer: AskAnswer? {
        guard AskContext.isQuestion(query) else { return nil }
        let reply: AskAnswer = AskSource.answer(query, facts: facts, settings: settings)
        return reply.understood ? reply : nil
    }

    private func secretCard(_ secret: SecretWords.Reply) -> some View {
        PLTCard(raised: true) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: secret.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                Text(secret.text)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                Spacer(minLength: 0)
            }
        }
        .transition(.scale(scale: 0.9).combined(with: .opacity))
        .onAppear { if secret.isRain { NotificationCenter.default.post(name: .pltRain, object: nil) } }
    }

    private func replyCard(_ reply: AskAnswer) -> some View {
        PLTCard(raised: true) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(reply.text)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                if !reply.bars.isEmpty { AskBarsView(bars: reply.bars) }
                if let basis = reply.basis {
                    Text(basis)
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let source = reply.source { CTSourceLink(source: source) }
        }
    }

    private func pageList(_ pages: [AppPage]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Écrans")
            PLTListGroup {
                ForEach(pages) { (page: AppPage) in
                    NavigationLink {
                        AppPageScreen(page: page)
                    } label: {
                        PLTRow(symbol: page.symbol, title: page.title, showsChevron: true, showsSeparator: page != pages.last)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }


    /// Un appui allume la fonction : elle passe tout de suite en premier résultat.
    private func inactiveList(_ list: [ModuleDefinition]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "À activer")
            PLTListGroup {
                ForEach(list) { (module: ModuleDefinition) in
                    PLTRow(symbol: ModuleIcons.symbol(for: module.id), title: ModuleIcons.shortTitle(for: module), value: "Activer",
                           showsSeparator: module.id != list.last?.id, action: { modules.setEnabled(module.id, true) })
                }
            }
        }
    }

    private func bestResult(_ module: ModuleDefinition, value: OutilsValue?) -> some View {
        NavigationLink {
            ModuleScreenHost(moduleID: module.id)
        } label: {
            PLTCard(raised: true) {
                HStack(spacing: Theme.Spacing.m) {
                    ToolGlyph(moduleID: module.id)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text(ModuleIcons.shortTitle(for: module))
                            .font(.system(.title2, design: .rounded).weight(.bold))
                            .multilineTextAlignment(.leading)
                        if let value = value {
                            Text("\(value.text) \(value.caption)")
                                .font(.subheadline.monospacedDigit())
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.pltTap)
        .accessibilityHint(module.summary)
    }

    private func others(_ tools: [ModuleDefinition]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Fonctions")
            PLTListGroup {
                ForEach(tools) { (module: ModuleDefinition) in
                    NavigationLink {
                        ModuleScreenHost(moduleID: module.id)
                    } label: {
                        PLTRow(symbol: ModuleIcons.symbol(for: module.id), title: ModuleIcons.shortTitle(for: module),
                               value: board.values[module.id]?.rowText, showsChevron: true, showsSeparator: module.id != tools.last?.id)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    private func data(_ found: [BLSearchItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Tes données")
            PLTListGroup {
                ForEach(found) { (item: BLSearchItem) in
                    NavigationLink {
                        destination(item)
                    } label: {
                        PLTRow(symbol: symbol(item.kind), title: item.title, subtitle: item.subtitle, showsChevron: true,
                               showsSeparator: item.id != found.last?.id)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    private func symbol(_ kind: BLSearchItem.Kind) -> String {
        switch kind {
        case .session: return "clock"
        case .place: return "mappin"
        case .shift: return "calendar"
        case .employer: return "building.2"
        case .module: return "square.grid.2x2"
        case .noted(let id): return ModuleIcons.symbol(for: id)
        }
    }

    @ViewBuilder
    private func destination(_ item: BLSearchItem) -> some View {
        switch item.kind {
        case .session(let id):
            SessionByID(id: id)
        case .place(let id):
            if let place = places.first(where: { $0.uid == id }) {
                LieuDetailView(place: place)
            }
        case .shift(let date):
            PlanningJourView(day: date)
        case .employer:
            EmploiView()
        case .module(let id), .noted(let id):
            ModuleScreenHost(moduleID: id)
        }
    }
}

/// Affiche l'écran d'un module, ou un état clair s'il n'existe pas.
struct ModuleScreenHost: View {
    let moduleID: String
    @State private var related: RelatedClaim

    init(moduleID: String) {
        self.moduleID = moduleID
        _related = State(initialValue: RelatedClaim(moduleID))
    }

    var body: some View {
        Group {
            if let screen = ModuleScreens.screen(for: moduleID) {
                screen
            } else {
                ModuleDetailView(moduleID: moduleID)
            }
        }
        .environment(\.pltRelated, related)
        .environment(\.pltOpenedPart, ToolMerges.isPart(moduleID) ? moduleID : nil)
        .onAppear { RecentTools.record(moduleID) }
        .userActivity(ToolSpotlight.activityType) { (activity: NSUserActivity) in ToolSpotlight.describe(activity, moduleID: moduleID) }
    }
}

/// L'écran d'une page qui n'est pas une fonction.
struct AppPageScreen: View {
    let page: AppPage

    var body: some View {
        switch page {
        case .settings: ReglagesView()
        case .features: FonctionnalitesView()
        case .setup: SetupAssistantView()
        case .employment: EmploiView()
        case .planningImport: PlanningImportView()
        case .shareWeek:
            FactsReader { (facts: AppFacts) in
                WeekSharePage(facts: facts, weekStart: AppPage.weekToShare(facts, now: Date(), calendar: PlanningSupport.calendar))
            }
        case .places: LieuxView()
        case .diagnostic: DiagnosticView()
        case .backup: FolderBackupView()
        }
    }
}
