import AppKit

/// Where the pointer is, reported as it moves (#370).
protocol CompanionPointerSource: AnyObject {
    /// Called on the main thread with the pointer's place in screen
    /// coordinates (origin at the bottom left of the main display).
    var onMove: ((CGPoint) -> Void)? { get set }
    /// The pointer's place now.
    var location: CGPoint { get }
    var isRunning: Bool { get }
    func start()
    func stop()
}

/// Follows the pointer with public API and no permission, also in the sandbox.
///
/// - **Another app in front:** movement arrives as events through a global
///   `NSEvent` monitor. Mouse events need no Accessibility or Input
///   Monitoring permission. Nothing runs while the pointer rests.
/// - **Wallnetic in front:** an app is not sent, through that monitor, the
///   movement that goes to its own windows, so the position is read
///   `pollsPerSecond` times a second for as long as Wallnetic is active.
///
/// Stopped, it holds no monitor, no timer and no observer.
final class CompanionPointerMonitor: CompanionPointerSource {
    static let pollsPerSecond: Double = 30

    var onMove: ((CGPoint) -> Void)?

    private let readLocation: () -> CGPoint
    private let isActive: () -> Bool
    private let center: NotificationCenter
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var poll: Timer?
    private var lastPolled: CGPoint?

    init(readLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation },
         isActive: @escaping () -> Bool = { NSApp?.isActive ?? false },
         center: NotificationCenter = .default) {
        self.readLocation = readLocation
        self.isActive = isActive
        self.center = center
    }

    deinit { stop() }

    var location: CGPoint { readLocation() }
    var isRunning: Bool { !observers.isEmpty }
    var isPolling: Bool { poll != nil }

    func start() {
        guard !isRunning else { return }
        let moved: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: moved) { [weak self] _ in
            guard let self else { return }
            self.onMove?(self.readLocation())
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updatePolling()
            })
        }
        updatePolling()
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
        poll?.invalidate()
        poll = nil
        lastPolled = nil
    }

    private func updatePolling() {
        guard isRunning, isActive() else {
            poll?.invalidate()
            poll = nil
            lastPolled = nil
            return
        }
        guard poll == nil else { return }
        let timer = Timer(timeInterval: 1 / Self.pollsPerSecond, repeats: true) { [weak self] _ in self?.polled() }
        timer.tolerance = 0.25 / Self.pollsPerSecond
        // Common modes: the eyes keep following while a menu or a slider tracks.
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    private func polled() {
        let location = readLocation()
        guard location != lastPolled else { return }
        lastPolled = location
        onMove?(location)
    }
}
