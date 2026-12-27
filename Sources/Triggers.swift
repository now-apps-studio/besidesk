import AppKit

/// Notices that keys are being pressed on this Mac, never which ones: it only compares the system's running count.
/// That needs no permission. There is no key monitor or event tap here, and there must not be one.
final class TypingWatcher {
    private(set) var isTyping = false
    /// typing started or stopped
    var onChange: (() -> Void)?
    /// keys were pressed since the last look
    var onKeys: (() -> Void)?
    private let stopAfter: Double
    private var count: UInt32 = 0
    private var lastKeys = Date.distantPast
    private var timer: Timer?

    init(stopAfter: Double) { self.stopAfter = stopAfter }

    func start() {
        stop()
        count = pressedKeys()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.look() }
        timer?.tolerance = 0.1
    }

    func stop() {
        timer?.invalidate()
        isTyping = false
    }

    private func look() {
        let now = pressedKeys()
        let pressed = now != count
        count = now
        if pressed { lastKeys = Date() }
        let typing = Date().timeIntervalSince(lastKeys) < stopAfter
        if typing != isTyping {
            isTyping = typing
            onChange?()
        }
        if pressed { onKeys?() }
    }

    private func pressedKeys() -> UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }
}

/// Mouse moves only, which needs no permission. Global: over other apps. Local: over this app's own windows.
final class PointerWatcher {
    private var monitors: [Any] = []

    init(_ moved: @escaping (NSPoint) -> Void) {
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in moved(NSEvent.mouseLocation) },
            NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { moved(NSEvent.mouseLocation); return $0 },
        ].compactMap { $0 }
    }

    deinit { monitors.forEach(NSEvent.removeMonitor) }
}

/// A tool on this Mac finished its work. Sent by the tool's own hook, and without any content:
///   notifyutil -p app.leaflife.desk.done
/// It is LeafDesk's signal on purpose, so one hook serves both apps.
final class DoneWatcher {
    private static let signal = "app.leaflife.desk.done" as CFString
    private let done: () -> Void

    init(_ done: @escaping () -> Void) {
        self.done = done
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let me = Unmanaged<DoneWatcher>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.main.async { me.done() }
            },
            Self.signal, nil, .deliverImmediately
        )
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }
}
