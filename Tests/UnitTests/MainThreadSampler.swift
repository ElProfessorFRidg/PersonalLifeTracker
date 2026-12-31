import Darwin
import Foundation

@_silgen_name("swift_demangle")
private func swiftDemangle(_ name: UnsafePointer<CChar>?, _ length: UInt, _ buffer: UnsafeMutablePointer<CChar>?,
                           _ size: UnsafeMutablePointer<UInt>?, _ flags: UInt32) -> UnsafeMutablePointer<CChar>?

/// Regarde mille fois par seconde ce que fait le fil principal, puis dit quelles fonctions de l'app prennent le temps. Tests seulement.
final class MainThreadSampler {
    private static let depth: Int = 400
    private static let maximum: Int = 6000

    private let target: thread_t
    private let stackTop: UInt
    private let stackBottom: UInt
    private let frames: UnsafeMutablePointer<UInt>
    private var taken: Int = 0
    private var isOn: Bool = false
    private let done: DispatchSemaphore = DispatchSemaphore(value: 0)

    /// À créer sur le fil principal.
    init() {
        target = pthread_mach_thread_np(pthread_self())
        stackTop = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        stackBottom = stackTop - UInt(pthread_get_stacksize_np(pthread_self()))
        frames = UnsafeMutablePointer<UInt>.allocate(capacity: MainThreadSampler.depth * MainThreadSampler.maximum)
        frames.initialize(repeating: 0, count: MainThreadSampler.depth * MainThreadSampler.maximum)
    }

    deinit { frames.deallocate() }

    func start() {
        isOn = true
        let thread: Thread = Thread { [self] in
            // Un premier passage à vide : rien ne doit réserver de mémoire quand le fil principal est arrêté.
            shoot(suspends: false)
            taken = 0
            while isOn && taken < MainThreadSampler.maximum {
                shoot(suspends: true)
                usleep(1000)
            }
            done.signal()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() {
        isOn = false
        done.wait()
    }

    private func shoot(suspends: Bool) {
        #if arch(arm64)
        let line: UnsafeMutablePointer<UInt> = frames + taken * MainThreadSampler.depth
        var state: arm_thread_state64_t = arm_thread_state64_t()
        var count: mach_msg_type_number_t = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<UInt32>.size)
        if suspends { guard thread_suspend(target) == KERN_SUCCESS else { return } }
        let result: kern_return_t = withUnsafeMutablePointer(to: &state) { (pointer: UnsafeMutablePointer<arm_thread_state64_t>) -> kern_return_t in
            return pointer.withMemoryRebound(to: natural_t.self, capacity: Int(count)) { (raw: UnsafeMutablePointer<natural_t>) -> kern_return_t in
                return thread_get_state(target, thread_state_flavor_t(ARM_THREAD_STATE64), raw, &count)
            }
        }
        var index: Int = 0
        if result == KERN_SUCCESS {
            line[0] = UInt(state.__pc) & 0x7fff_ffff_ffff
            index = 1
            var frame: UInt = UInt(state.__fp)
            while index < MainThreadSampler.depth - 1 && frame > stackBottom && frame < stackTop - 16 && frame % 8 == 0 {
                guard let place = UnsafePointer<UInt>(bitPattern: frame) else { break }
                line[index] = place[1] & 0x7fff_ffff_ffff
                index += 1
                if place[0] <= frame { break }
                frame = place[0]
            }
        }
        if suspends { thread_resume(target) }
        line[index] = 0
        if index > 0 { taken += 1 }
        #endif
    }

    // MARK: Lecture

    /// Part du temps passée dans chaque fonction de l'app, appels compris, puis dans chaque bibliothèque au bout de la pile.
    func report(_ title: String, top: Int = 45) -> String {
        guard taken > 0 else { return "\(title) : rien\n" }
        var known: [UInt: (name: String, image: String)] = [:]
        var inside: [String: Int] = [:]
        var ends: [String: Int] = [:]
        var system: [String: Int] = [:]
        for sample in 0..<taken {
            var seen: Set<String> = []
            var others: Set<String> = []
            for level in 0..<MainThreadSampler.depth {
                let address: UInt = frames[sample * MainThreadSampler.depth + level]
                if address == 0 { break }
                let place: (name: String, image: String) = known[address] ?? MainThreadSampler.resolve(address)
                known[address] = place
                if level == 0 { ends[place.image, default: 0] += 1 }
                if place.image.hasPrefix("PersonalLifeTracker") { seen.insert(place.name) } else { others.insert("\(place.image) \(place.name)") }
            }
            for name in seen { inside[name, default: 0] += 1 }
            for name in others { system[name, default: 0] += 1 }
        }
        func lines(_ list: [String: Int], _ limit: Int) -> [String] {
            return list.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit).map { "\($0.value * 100 / taken) %  \($0.key)" }
        }
        // Ce qui est partout dans la pile n'apprend rien.
        let useful: [String: Int] = system.filter { $0.value * 100 / taken < 70 }
        return (["== \(title), \(taken) relevés", "-- app"] + lines(inside, top) + ["-- au bout"] + lines(ends, 8) + ["-- système"] + lines(useful, 40)).joined(separator: "\n") + "\n\n"
    }

    private static func resolve(_ address: UInt) -> (name: String, image: String) {
        var info: Dl_info = Dl_info()
        guard let pointer = UnsafeRawPointer(bitPattern: address), dladdr(pointer, &info) != 0 else { return ("?", "?") }
        let image: String = info.dli_fname.map { URL(fileURLWithPath: String(cString: $0)).lastPathComponent } ?? "?"
        guard let raw = info.dli_sname else { return ("?", image) }
        var name: String = String(cString: raw)
        if let plain = swiftDemangle(raw, UInt(strlen(raw)), nil, nil, 0) {
            name = String(cString: plain)
            free(plain)
        }
        name = name.replacingOccurrences(of: "PersonalLifeTracker.", with: "").replacingOccurrences(of: "Swift.", with: "")
            .replacingOccurrences(of: "SwiftUI.", with: "").replacingOccurrences(of: "Foundation.", with: "")
        return (String(name.prefix(170)), image)
    }
}
