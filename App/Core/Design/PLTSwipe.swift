import SwiftUI
import UIKit

// Les gestes de l'app, au même endroit : glisser vers la droite pour revenir, glisser sur une période pour en changer,
// glisser une ligne vers la gauche pour ses actions. Un seul geste à la fois, et le défilement reste prioritaire de haut en bas.

/// Ce qu'une zone fait d'un glissement de côté.
enum SwipeSense {
    /// Rien, mais l'écran ne recule pas : un curseur, une frise.
    case blocked
    /// Un coup vers la gauche avance (1), vers la droite recule (-1).
    case step((Int) -> Void)
    /// Une ligne qui découvre ses actions. Distance du doigt, puis vitesse à la fin (nil pendant le geste).
    case reveal(isOpen: () -> Bool, move: (CGFloat, CGFloat?) -> Void)
}

/// Repère invisible posé derrière une vue : dit où commence une zone et ce qu'elle accepte.
final class SwipeAreaView: UIView {
    var sense: SwipeSense = .blocked

    private static let known: NSHashTable<SwipeAreaView> = NSHashTable<SwipeAreaView>.weakObjects()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { SwipeAreaView.known.remove(self) } else { SwipeAreaView.known.add(self) }
    }

    /// La plus petite zone sous le doigt, dans cet écran.
    static func at(_ point: CGPoint, in host: UIView) -> SwipeAreaView? {
        var best: SwipeAreaView? = nil
        for area in known.allObjects where area.window != nil && area.window === host.window && area.isDescendant(of: host) {
            let frame: CGRect = area.convert(area.bounds, to: host)
            guard frame.contains(point), area.isOnScreen else { continue }
            if let old = best, old.bounds.width * old.bounds.height <= frame.width * frame.height { continue }
            best = area
        }
        return best
    }

    /// Faux dans un écran recouvert par un autre.
    private var isOnScreen: Bool {
        var view: UIView? = self
        while let current = view {
            if current.isHidden || current.alpha < 0.01 { return false }
            view = current.superview
        }
        return true
    }
}

private struct SwipeArea: UIViewRepresentable {
    let sense: SwipeSense

    func makeUIView(context: Context) -> SwipeAreaView {
        let view: SwipeAreaView = SwipeAreaView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.sense = sense
        return view
    }

    func updateUIView(_ view: SwipeAreaView, context: Context) { view.sense = sense }
}

/// Règles des gestes, sans vue : testables.
enum SwipeRules {
    static let stepDistance: CGFloat = 44
    static let flick: CGFloat = 420
    static let buttonWidth: CGFloat = 84

    /// De côté, franchement : un défilement un peu penché n'est pas un geste.
    static func isSideways(_ velocity: CGPoint) -> Bool {
        return abs(velocity.x) > abs(velocity.y) * 1.4
    }

    static func step(distance: CGFloat, velocity: CGFloat) -> Int? {
        let isFar: Bool = abs(distance) >= stepDistance
        let isFast: Bool = abs(velocity) >= flick && distance * velocity > 0
        if !isFar && !isFast { return nil }
        // Revenu en arrière avant de lever le doigt : il a changé d'avis.
        if abs(velocity) >= flick && distance * velocity < 0 { return nil }
        return distance < 0 ? 1 : -1
    }

    /// Un tiers de l'écran, ou un coup sec. Le doigt revenu en arrière a changé d'avis.
    static func goesBack(distance: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        if velocity < -flick / 2 { return false }
        return distance >= width / 3 || (distance >= stepDistance && velocity >= flick)
    }

    /// Décalage d'une ligne : jamais vers la droite, et de plus en plus dur au-delà des boutons.
    static func offset(base: CGFloat, distance: CGFloat, width: CGFloat) -> CGFloat {
        let x: CGFloat = min(0, base + distance)
        return x < -width ? -width + (x + width) * 0.35 : x
    }

    static func staysOpen(x: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        if velocity < -flick { return true }
        if velocity > flick { return false }
        return x < -width / 2
    }
}

/// Au lever du doigt, iOS lit la vitesse pour choisir entre reculer et revenir en place, et annule souvent un doigt qui s'arrête.
/// La règle de l'app décide : un tiers de l'écran suffit.
final class BackPan: UIPanGestureRecognizer {
    override func velocity(in view: UIView?) -> CGPoint {
        let real: CGPoint = super.velocity(in: view)
        guard state == .ended, let host = self.view else { return real }
        let isBack: Bool = SwipeRules.goesBack(distance: translation(in: host).x, velocity: real.x, width: host.bounds.width)
        return CGPoint(x: isBack ? max(real.x, 1_000) : min(real.x, 0), y: real.y)
    }

    /// Un bouton déjà enfoncé ne garde pas le doigt qui part franchement de côté. Un défilement ou un appui long, si.
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool {
        // Le recul d'iOS depuis le bord s'arrête souvent en route : le nôtre fait la même chose et va au bout.
        let holds: Bool = !(other is UIScreenEdgePanGestureRecognizer) && (other is UIPanGestureRecognizer || other is UILongPressGestureRecognizer)
        SwipeTrace.add("bloqué par \(type(of: other)) ? \(holds)")
        return holds
    }
}

/// À retirer : ce que voient les gestes, pour le robot.
enum SwipeTrace {
    static let path: String? = UserDefaults.standard.string(forKey: "plt.swipe.trace")

    static func add(_ text: String) {
        guard let path = path, let data = (text + "\n").data(using: .utf8) else { return }
        if let file = FileHandle(forWritingAtPath: path) {
            file.seekToEndOfFile()
            file.write(data)
            file.closeFile()
        } else {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}

/// Posé une fois par pile d'écrans : le retour en glissant, partout sur l'écran, et les zones ci-dessus.
final class SwipeDirector: NSObject, UIGestureRecognizerDelegate {
    private weak var nav: UINavigationController?
    private let areaPan: UIPanGestureRecognizer = UIPanGestureRecognizer()
    private var backPan: UIPanGestureRecognizer? = nil
    /// L'écran d'où part le doigt, quand le recul se décide au lever.
    private weak var leaving: UIViewController? = nil
    private var popsAtEnd: Bool = false
    /// Ce que le doigt touchait en partant.
    private weak var touched: UIView? = nil
    private var active: SwipeAreaView? = nil

    private static var key: UInt8 = 0

    static func install(on nav: UINavigationController) {
        if objc_getAssociatedObject(nav, &key) != nil { return }
        let director: SwipeDirector = SwipeDirector(nav)
        objc_setAssociatedObject(nav, &key, director, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private init(_ nav: UINavigationController) {
        self.nav = nav
        super.init()
        areaPan.addTarget(self, action: #selector(moved(_:)))
        areaPan.maximumNumberOfTouches = 1
        areaPan.delegate = self
        nav.view.addGestureRecognizer(areaPan)
        addBack(nav)
    }

    /// Le même recul que depuis le bord de l'écran, animé par iOS et qui suit le doigt, mais commencé n'importe où.
    /// iOS 26 en a un, qui renonce quand le doigt part lentement d'une ligne ou d'un bouton : le nôtre passe devant.
    /// Si iOS ne prête plus son animation, l'écran recule au lever du doigt.
    private func addBack(_ nav: UINavigationController) {
        let pan: BackPan = BackPan()
        if class_getInstanceVariable(UIGestureRecognizer.self, "_targets") != nil,
           let targets = nav.interactivePopGestureRecognizer?.value(forKey: "targets") {
            pan.setValue((targets as? NSArray)?.mutableCopy() ?? targets, forKey: "targets")
        } else {
            popsAtEnd = true
        }
        pan.addTarget(self, action: #selector(left(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        nav.view.addGestureRecognizer(pan)
        backPan = pan
        silenceContentPop(nav)
    }

    /// iOS 26 suit le même doigt avec son propre recul : s'il finit avant le nôtre, il annule l'animation des deux.
    private func silenceContentPop(_ nav: UINavigationController) {
        if #available(iOS 26.0, *), !popsAtEnd, let twin = nav.interactiveContentPopGestureRecognizer, twin.isEnabled { twin.isEnabled = false }
    }

    /// Au lever du doigt : recule si iOS ne l'a pas déjà fait.
    @objc private func left(_ pan: UIPanGestureRecognizer) {
        guard let nav = nav else { return }
        SwipeTrace.add("recul \(pan.state.rawValue) x \(Int(pan.translation(in: nav.view).x)) v \(Int(pan.velocity(in: nav.view).x)) transition \(nav.transitionCoordinator != nil)")
        if pan.state == .began { release(pan, in: nav.view) }
        guard pan.state == .ended, let screen = leaving, pan.velocity(in: nav.view).x > 0 else { return }
        leaving = nil
        // Un geste très court se termine avant que l'animation d'iOS ait commencé : elle est alors annulée.
        if let running = nav.transitionCoordinator {
            running.animate(alongsideTransition: nil) { [weak self] (done: UIViewControllerTransitionCoordinatorContext) in
                SwipeTrace.add("fin, annulée \(done.isCancelled)")
                if done.isCancelled { DispatchQueue.main.async { self?.pop(screen) } }
            }
        } else {
            DispatchQueue.main.async { [weak self] in self?.pop(screen) }
        }
    }

    /// Le bouton sous le doigt se relâche dès que l'écran bouge. Relâché plus tard, sa ligne se redessine pendant le recul et iOS l'annule.
    private func release(_ pan: UIPanGestureRecognizer, in host: UIView) {
        var view: UIView? = touched
        while let current = view {
            for other in current.gestureRecognizers ?? [] where other !== pan && other !== areaPan && other.isEnabled
                && !(other is UIPanGestureRecognizer) && !(other is UILongPressGestureRecognizer) {
                SwipeTrace.add("relâche \(type(of: other)) \(other.state.rawValue)")
                other.isEnabled = false
                other.isEnabled = true
            }
            if current === host { break }
            view = current.superview
        }
        touched = nil
    }

    private func pop(_ screen: UIViewController) {
        guard let nav = nav, nav.topViewController === screen, nav.transitionCoordinator == nil, nav.presentedViewController == nil else { return }
        SwipeTrace.add("recul au lever")
        nav.popViewController(animated: true)
    }

    // MARK: Qui prend le geste

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer, let host = nav?.view else { return false }
        let velocity: CGPoint = pan.velocity(in: host)
        guard SwipeRules.isSideways(velocity) else {
            if recognizer === backPan { SwipeTrace.add("pas de côté \(Int(velocity.x)),\(Int(velocity.y)) déplacé \(pan.translation(in: host))") }
            return false
        }
        let moved: CGPoint = pan.translation(in: host)
        let now: CGPoint = pan.location(in: host)
        let start: CGPoint = CGPoint(x: now.x - moved.x, y: now.y - moved.y)
        let area: SwipeAreaView? = SwipeAreaView.at(start, in: host)
        if recognizer === areaPan {
            guard let area = area, accepts(area.sense, velocity.x) else { return false }
            active = area
            return true
        }
        let isBack: Bool = canGoBack(velocity.x, area: area, at: start, in: host)
        // L'animation d'iOS change l'écran du dessus dès le début : on retient celui d'où part le doigt avant.
        if isBack, let nav = nav {
            leaving = nav.topViewController
            silenceContentPop(nav)
        }
        SwipeTrace.add("recul permis \(isBack) v \(Int(velocity.x)) départ \(Int(start.x)),\(Int(start.y)) maintenant \(Int(now.x))")
        return isBack
    }

    private func accepts(_ sense: SwipeSense, _ velocity: CGFloat) -> Bool {
        switch sense {
        case .blocked: return false
        case .step: return true
        case .reveal(let isOpen, _): return velocity < 0 || isOpen()
        }
    }

    private func canGoBack(_ velocity: CGFloat, area: SwipeAreaView?, at point: CGPoint, in host: UIView) -> Bool {
        guard let nav = nav, velocity > 0, nav.viewControllers.count > 1, nav.transitionCoordinator == nil,
              nav.topViewController?.navigationItem.hidesBackButton != true else { return false }
        switch area?.sense {
        case .blocked?, .step?: return false
        case .reveal(let isOpen, _)?: if isOpen() { return false }
        case nil: break
        }
        // Un curseur, une carte ou une liste qui défile de côté garde son geste.
        var view: UIView? = host.hitTest(point, with: nil)
        touched = view
        while let current = view, current !== host {
            if current is UISlider || current is UISwitch || String(describing: type(of: current)).contains("MKMapView") { return false }
            if let scroll = current as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1, scroll.contentOffset.x > 1 { return false }
            view = current.superview
        }
        return true
    }

    /// Le défilement et le recul d'iOS attendent que ces gestes renoncent, ce qu'ils font dès le premier mouvement vertical.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        if popsAtEnd && recognizer === backPan { return false }
        if other === areaPan { return false }
        return other is UIPanGestureRecognizer
    }

    /// Le recul au lever laisse vivre les autres gestes.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        return popsAtEnd && recognizer === backPan && other !== areaPan
    }

    // MARK: Zones

    @objc private func moved(_ pan: UIPanGestureRecognizer) {
        guard let host = nav?.view, let area = active else { return }
        let distance: CGFloat = pan.translation(in: host).x
        let velocity: CGFloat = pan.velocity(in: host).x
        let isOver: Bool = pan.state == .ended || pan.state == .cancelled || pan.state == .failed
        switch area.sense {
        case .blocked: break
        case .step(let step):
            if pan.state == .ended, let delta = SwipeRules.step(distance: distance, velocity: velocity) { step(delta) }
        case .reveal(_, let move):
            move(distance, isOver ? velocity : nil)
        }
        if isOver { active = nil }
    }
}

/// Trouve la pile d'écrans et y pose les gestes. Dans le fond de chaque écran de l'app.
struct SwipeSupport: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { return }
            // La pile n'est pas toujours prête quand la vue arrive.
            DispatchQueue.main.async { [weak self] in
                var next: UIResponder? = self
                while let current = next {
                    if let nav = current as? UINavigationController { return SwipeDirector.install(on: nav) }
                    next = current.next
                }
            }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let view: Probe = Probe()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: Probe, context: Context) { }
}

// MARK: Une ligne et ses actions

struct PLTSwipeAction {
    let title: String
    let symbol: String
    var isDestructive: Bool = false
    let action: () -> Void
}

private struct PLTSwipeable: ViewModifier {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let actions: [PLTSwipeAction]

    @State private var id: UUID = UUID()
    @State private var x: CGFloat = 0
    @State private var base: CGFloat? = nil
    @State private var isOpen: Bool = false

    private static let opened: Notification.Name = Notification.Name("plt.swipe.opened")

    private var width: CGFloat { return SwipeRules.buttonWidth * CGFloat(actions.count) }

    func body(content: Content) -> some View {
        content
            .overlay {
                // Une ligne ouverte se referme d'un toucher, au lieu d'ouvrir son écran.
                if isOpen { Color.clear.contentShape(Rectangle()).onTapGesture { settle(false) } }
            }
            .offset(x: x)
            .background(alignment: .trailing) { if x < 0 { buttons } }
            .background(SwipeArea(sense: actions.isEmpty ? .blocked : .reveal(isOpen: { isOpen }, move: move)))
            .clipped()
            .sensoryFeedback(.selection, trigger: isOpen) { (_: Bool, new: Bool) in new }
            .onReceive(NotificationCenter.default.publisher(for: PLTSwipeable.opened)) { (note: Notification) in
                if isOpen, note.object as? UUID != id { settle(false) }
            }
            .modifier(PLTNamedActions(actions: actions))
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            ForEach(actions.indices, id: \.self) { (index: Int) in
                let item: PLTSwipeAction = actions[index]
                Button {
                    settle(false)
                    item.action()
                } label: {
                    VStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: item.symbol).font(.body.weight(.semibold))
                        Text(item.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(item.isDestructive ? palette.dangerOn : palette.accentOn)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(item.isDestructive ? palette.danger : palette.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: max(0, -x))
        .accessibilityHidden(true)
    }

    private func move(_ distance: CGFloat, _ velocity: CGFloat?) {
        let from: CGFloat = base ?? x
        if base == nil { base = x }
        let next: CGFloat = SwipeRules.offset(base: from, distance: distance, width: width)
        guard let speed = velocity else {
            x = next
            return
        }
        base = nil
        settle(SwipeRules.staysOpen(x: next, velocity: speed, width: width))
    }

    private func settle(_ open: Bool) {
        if open && !isOpen { NotificationCenter.default.post(name: PLTSwipeable.opened, object: id) }
        isOpen = open
        withAnimation(reducesMotion ? nil : .spring(duration: 0.3, bounce: 0.15)) { x = open ? -width : 0 }
    }
}

/// Les mêmes actions pour VoiceOver.
private struct PLTNamedActions: ViewModifier {
    let actions: [PLTSwipeAction]

    @ViewBuilder
    func body(content: Content) -> some View {
        // Une liste vide ajoute un bouton sans nom à la ligne.
        if actions.isEmpty {
            content
        } else {
            content.accessibilityActions {
                ForEach(actions.indices, id: \.self) { (index: Int) in
                    Button(actions[index].title, action: actions[index].action)
                }
            }
        }
    }
}

private struct PLTPeriodSwipe: ViewModifier {
    let canGoBack: Bool
    let canGoForward: Bool
    let move: (Int) -> Void
    @State private var steps: Int = 0

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .background(SwipeArea(sense: .step { (delta: Int) in
                guard delta < 0 ? canGoBack : canGoForward else { return }
                steps += 1
                move(delta)
            }))
            .sensoryFeedback(.selection, trigger: steps)
    }
}

extension View {
    /// Glisser vers la gauche découvre ces actions.
    func pltSwipeActions(_ actions: [PLTSwipeAction]) -> some View {
        return modifier(PLTSwipeable(actions: actions))
    }

    /// Glisser de côté change de période, comme les flèches.
    func pltPeriodSwipe(canGoBack: Bool = true, canGoForward: Bool = true, move: @escaping (Int) -> Void) -> some View {
        return modifier(PLTPeriodSwipe(canGoBack: canGoBack, canGoForward: canGoForward, move: move))
    }

    /// Ici, glisser de côté sert à autre chose que revenir en arrière.
    func pltKeepsSwipe() -> some View {
        return background(SwipeArea(sense: .blocked))
    }
}

// MARK: Toucher l'onglet déjà ouvert

/// Revient au premier écran de l'onglet, ou en haut s'il y est déjà.
@MainActor
enum TabTop {
    /// Vrai si l'onglet était déjà en haut de son premier écran.
    @discardableResult
    static func go() -> Bool {
        let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let root = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController,
              let tabs = find(UITabBarController.self, in: root), let shown = tabs.selectedViewController else { return false }
        let nav: UINavigationController? = find(UINavigationController.self, in: shown)
        if let nav = nav, nav.viewControllers.count > 1 {
            nav.popToRootViewController(animated: true)
            return false
        }
        guard let scroll = scrollView(in: nav?.topViewController?.view ?? shown.view) else { return false }
        let top: CGFloat = -scroll.adjustedContentInset.top
        let wasAtTop: Bool = scroll.contentOffset.y <= top + 1
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top), animated: true)
        return wasAtTop
    }

    private static func find<Kind: UIViewController>(_ kind: Kind.Type, in parent: UIViewController) -> Kind? {
        if let found = parent as? Kind { return found }
        for child in parent.children {
            if let found = find(kind, in: child) { return found }
        }
        return nil
    }

    /// Le premier grand défilement vertical, en partant du haut de l'arbre.
    private static func scrollView(in view: UIView) -> UIScrollView? {
        var level: [UIView] = [view]
        while !level.isEmpty {
            for item in level {
                if let scroll = item as? UIScrollView, !(scroll is UITextView), scroll.bounds.height > view.bounds.height / 2 { return scroll }
            }
            level = level.flatMap { $0.subviews }
        }
        return nil
    }
}
