import MetalKit
import SwiftUI

/// Où se pose le doigt, lu par le dessin à chaque image sans redessiner l'écran.
final class RetroTouch {
    var finger: CGPoint? = nil
}

/// Les lignes d'une page, sur tout l'écran. Fixes quand les animations sont réduites ou sans carte graphique.
struct RetroCanvas: View {
    let plate: RetroPlate
    let page: Int
    let isStill: Bool
    let isRunning: Bool
    let touch: RetroTouch

    private enum Source {
        case waiting
        case live(RetroPress)
        case missing
    }

    @State private var source: Source = .waiting

    var body: some View {
        ZStack {
            if isStill {
                RetroStillCanvas(plate: plate)
            } else {
                switch source {
                case .waiting: RetroStroke.color(plate.background)
                case .live(let press): RetroLiveCanvas(press: press, plate: plate, page: page, isRunning: isRunning, touch: touch)
                case .missing: RetroStillCanvas(plate: plate)
                }
            }
        }
        .accessibilityHidden(true)
        .task {
            guard !isStill, case .waiting = source else { return }
            // La compilation prend un instant : hors de l'écran, une seule fois par lancement.
            let press: RetroPress? = await Task.detached(priority: .userInitiated) { RetroPress.shared }.value
            source = press.map { Source.live($0) } ?? .missing
        }
    }
}

/// Le tracé des lignes et leurs couleurs. Hors d'une vue : le ticket se dessine en arrière-plan.
enum RetroStroke {
    static func color(_ c: SIMD3<Float>) -> Color {
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    /// Les trente lignes d'un groupe.
    static func path(_ plate: RetroPlate, group: Int, width: CGFloat, steps: Int) -> CGPath {
        let path: CGMutablePath = CGMutablePath()
        for line in 0..<RetroArtMath.linesPerGroup {
            let u: Float = Float(line) / Float(RetroArtMath.linesPerGroup)
            for step in 0...steps {
                let p: SIMD2<Float> = RetroArtMath.point(plate, group: group, u: u, t: Float(step) / Float(steps), time: 0, width: Float(width))
                let point: CGPoint = CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }
}

/// Les mêmes lignes, immobiles.
struct RetroStillCanvas: View {
    let plate: RetroPlate
    var steps: Int = 320

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RetroStroke.color(plate.background)))
            for group in 0..<RetroArtMath.groups where !plate.shapes[group].isHidden {
                let path: Path = Path(RetroStroke.path(plate, group: group, width: size.width, steps: steps))
                context.stroke(path, with: .color(RetroStroke.color(plate.colors[group])), lineWidth: CGFloat(plate.lineWidth))
            }
        }
    }
}

/// La carte graphique et ses deux tracés : le papier, puis les lignes.
final class RetroPress: @unchecked Sendable {
    static let shared: RetroPress? = RetroPress()
    static let format: MTLPixelFormat = .bgra8Unorm

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let paper: MTLRenderPipelineState
    private let ink: MTLRenderPipelineState

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        guard let library = try? device.makeLibrary(source: RetroShader.source, options: nil) else { return nil }

        func pipeline(_ vertex: String, _ fragment: String, blends: Bool) -> MTLRenderPipelineState? {
            let d: MTLRenderPipelineDescriptor = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            guard let color = d.colorAttachments[0] else { return nil }
            color.pixelFormat = RetroPress.format
            if blends {
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .one
                color.sourceAlphaBlendFactor = .one
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: d)
        }

        guard let paper = pipeline("retroSheet", "retroPaper", blends: false), let ink = pipeline("retroLine", "retroInk", blends: true) else { return nil }
        self.device = device
        self.queue = queue
        self.paper = paper
        self.ink = ink
    }

    func draw(_ slots: [SIMD4<Float>], pass: MTLRenderPassDescriptor, buffer: MTLCommandBuffer) {
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let length: Int = slots.count * MemoryLayout<SIMD4<Float>>.stride
        encoder.setVertexBytes(slots, length: length, index: 0)
        encoder.setFragmentBytes(slots, length: length, index: 0)
        encoder.setRenderPipelineState(paper)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(ink)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (RetroShader.segments + 1) * 2,
                               instanceCount: RetroArtMath.groups * RetroArtMath.linesPerGroup)
        encoder.endEncoding()
    }
}

private struct RetroLiveCanvas: UIViewRepresentable {
    let press: RetroPress
    let plate: RetroPlate
    let page: Int
    let isRunning: Bool
    let touch: RetroTouch

    func makeCoordinator() -> RetroInk { return RetroInk(press: press, touch: touch) }

    func makeUIView(context: Context) -> MTKView {
        let view: MTKView = MTKView(frame: .zero, device: press.device)
        view.colorPixelFormat = RetroPress.format
        view.preferredFramesPerSecond = 60
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        context.coordinator.show(plate, page: page)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        view.isPaused = !isRunning
        context.coordinator.show(plate, page: page)
    }
}

/// Dessine une image : le passage d'une page à l'autre, le mouvement lent et le doigt qui repousse les lignes.
@MainActor
private final class RetroInk: NSObject, MTKViewDelegate {
    private static let passage: Double = 1.15
    private static let roll: Double = 0.62

    private let press: RetroPress
    private let touch: RetroTouch
    private var before: RetroPlate? = nil
    private var after: RetroPlate? = nil
    private var page: Int = -1
    private var startedAt: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var clock: Double = 0
    private var force: Float = 0
    private var finger: SIMD2<Float> = SIMD2<Float>(0, 0)

    init(press: RetroPress, touch: RetroTouch) {
        self.press = press
        self.touch = touch
    }

    func show(_ plate: RetroPlate, page: Int) {
        // Même page : la place libre vient d'être mesurée, le passage continue.
        if page == self.page {
            after = plate
            return
        }
        var start: RetroPlate = after ?? plate
        if after == nil { start.shapes = Array(repeating: RetroShape.hidden, count: RetroArtMath.groups) }
        before = start
        after = plate
        self.page = page
        startedAt = CACurrentMediaTime()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let size: CGSize = view.bounds.size
        guard let before = before, let after = after, size.width > 0, size.height > 0, let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable, let buffer = press.queue.makeCommandBuffer() else { return }
        let now: CFTimeInterval = CACurrentMediaTime()
        clock += min(0.06, last > 0 ? now - last : 0.016)
        last = now
        force += ((touch.finger == nil ? 0 : 1) - force) * 0.12
        if let point = touch.finger {
            let target: SIMD2<Float> = SIMD2<Float>(Float(point.x), Float(point.y))
            finger = force < 0.15 ? target : finger + (target - finger) * 0.22
        }
        let elapsed: Double = now - startedAt
        let rolled: Double = min(1, elapsed / RetroInk.roll)
        let eased: Double = rolled < 0.5 ? 4 * rolled * rolled * rolled : 1 - pow(-2 * rolled + 2, 3) / 2
        let slots: [SIMD4<Float>] = RetroShader.slots(from: before, to: after, width: Float(size.width), height: Float(size.height),
                                                      scale: Float(view.drawableSize.width / size.width), clock: Float(clock),
                                                      progress: Float(min(1, elapsed / RetroInk.passage)), edge: Float(size.height * 1.02 * eased),
                                                      force: force, finger: finger)
        press.draw(slots, pass: pass, buffer: buffer)
        buffer.present(drawable)
        buffer.commit()
    }
}
