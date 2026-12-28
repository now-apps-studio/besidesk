import AppKit

/// Seconds between petals when nothing happens. Without a value, the character's own number (motion.json) is used.
/// Takes effect right away: defaults write local.besidesk petalIntervalSec -float 6
/// Back to the original:    defaults delete local.besidesk petalIntervalSec
let intervalKey = "petalIntervalSec"

/// Size of the desktop tree, in points per art cell: 1 (85x76, the default), 1.5 (128x114) or 2 (170x152, the original).
/// Takes effect right away: defaults write local.besidesk treeCellSize -float 1.5
let cellSizeKey = "treeCellSize"
let defaultCellSize: CGFloat = 1

/// true: the tree is only in the menu bar. Changed from the menu.
let desktopHiddenKey = "desktopTreeHidden"

/// Where AI work has just finished. The done signal carries no content, so the sender adds the app (and the Claude app's session) here first:
///   defaults write local.besidesk doneApps -array-add "${__CFBundleIdentifier:-unknown} ${CLAUDE_CODE_HOST_SESSION_ID:-}"; notifyutil -p app.leaflife.desk.done
let doneAppsKey = "doneApps"

/// When the sender did not say which app, the light goes out after this many seconds of the user being back.
let unknownAppLightSec: TimeInterval = 60

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var character: Character!
    /// nil while hidden
    private var desktop: DesktopTree?
    private var statusBar: StatusBarTree!
    private var timer: Timer?
    private var screenAsleep = false
    private var typing: TypingWatcher!
    private var pointer: PointerWatcher?
    private var done: DoneWatcher?
    private var lastBob = Date.distantPast
    /// apps with finished work the user has not looked at yet
    private var unseenApps: Set<String> = []
    /// the last place where work finished, seen or not
    private var lastDone: JumpTarget?
    /// work finished in an app we do not know; ends by time, counted from when the user is there
    private var unknownUnseen = false
    private var unknownTimer: Timer?
    private let notice = DoneNotice()
    private let hook = ClaudeHook()

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let resources = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
            character = try Character(folder: resources.appendingPathComponent("characters/cherry"))
            if !desktopHidden { desktop = try DesktopTree(character, cellSize: cellSize) }
            let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "App"
            let jump = NSMenuItem(title: text("끝난 작업으로 가기", "Go to Finished Task"), action: #selector(jumpToLastDone), keyEquivalent: "")
            let show = NSMenuItem(title: text("바탕화면에 나무 보이기", "Show Tree on Desktop"), action: #selector(toggleDesktop), keyEquivalent: "")
            let notify = NSMenuItem(title: text("AI 작업이 끝나면 알림 받기", "Notify When an AI Task Is Done"), action: #selector(toggleNotice), keyEquivalent: "")
            let connect = NSMenuItem(title: text("Claude Code에 연결", "Connect Claude Code"), action: #selector(toggleHook), keyEquivalent: "")
            let login = NSMenuItem(title: text("로그인할 때 자동 실행", "Start at Login"), action: #selector(toggleLoginItem), keyEquivalent: "")
            let items = [jump, .separator(), connect, show, notify, login]
            items.forEach { $0.target = self }
            statusBar = try StatusBarTree(character, appName: name, menuItems: items)
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
            return NSApp.terminate(nil)
        }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.desktop?.screensChanged()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenAsleep = true
            self?.timer?.invalidate()
            self?.typing.stop()
        }
        workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenAsleep = false
            self?.typing.start()
            self?.scheduleNextPetal()
        }
        for key in [intervalKey, cellSizeKey, desktopHiddenKey] {
            UserDefaults.standard.addObserver(self, forKeyPath: key, options: [], context: nil)
        }
        UserDefaults.standard.removeObject(forKey: doneAppsKey) // left while the app was not running
        setUpReactions()
        scheduleNextPetal()
        Welcome.showOnce(appName: Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "App", hook: hook)
    }

    private func setUpReactions() {
        notice.onClick = { [weak self] in self?.jumpToLastDone() }
        typing = TypingWatcher(stopAfter: character.motion.typing.stopAfterSec)
        typing.onChange = { [weak self] in self?.scheduleNextPetal() }
        typing.onKeys = { [weak self] in
            self?.userIsActive()
            guard let self, Date().timeIntervalSince(self.lastBob) >= self.character.motion.typing.bobEverySec else { return }
            self.lastBob = Date()
            self.desktop?.stage.bob()
            self.statusBar.stage.bob()
        }
        typing.start()
        pointer = PointerWatcher { [weak self] point in
            self?.desktop?.pointerMoved(to: point)
            self?.statusBar.pointerMoved(to: point)
            self?.userIsActive()
        }
        done = DoneWatcher { [weak self] in
            guard let self else { return }
            self.notice.post()
            // the menu bar keeps the light until the user has looked; nobody looks when nothing was touched for a while
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            self.takeDoneApps()
            if idle < 15 { self.markSeen() }
            self.statusBar.stage.celebrate(keepLight: self.hasUnseen)
            if !self.screenAsleep { self.desktop?.stage.celebrate() }
        }
        statusBar.onMenuOpen = { [weak self] in
            self?.unseenApps = []
            self?.forgetUnknown()
            self?.statusBar.stage.release()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.userIsActive()
        }
    }

    private var hasUnseen: Bool { !unseenApps.isEmpty || unknownUnseen }

    /// the user did something: what finished in the app in front has been seen
    private func userIsActive() {
        guard hasUnseen else { return }
        markSeen()
        if !hasUnseen { statusBar.stage.release() }
    }

    private func markSeen() {
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier { unseenApps.remove(front) }
        guard unknownUnseen, unknownTimer == nil else { return }
        unknownTimer = Timer.scheduledTimer(withTimeInterval: unknownAppLightSec, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.forgetUnknown()
            if !self.hasUnseen { self.statusBar.stage.release() }
        }
    }

    private func forgetUnknown() {
        unknownUnseen = false
        unknownTimer?.invalidate()
        unknownTimer = nil
    }

    /// reads and clears what the senders left
    private func takeDoneApps() {
        let left = UserDefaults.standard.stringArray(forKey: doneAppsKey) ?? []
        UserDefaults.standard.removeObject(forKey: doneAppsKey)
        let named = left.compactMap(JumpTarget.init)
        unseenApps.formUnion(named.map(\.app))
        lastDone = named.last ?? lastDone
        if left.isEmpty || named.count < left.count {
            forgetUnknown() // one more is done: the time starts again
            unknownUnseen = true
        }
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async {
            switch keyPath {
            case intervalKey: self.scheduleNextPetal()
            default: self.desktop = self.desktopHidden ? nil : try? DesktopTree(self.character, cellSize: self.cellSize)
            }
        }
    }

    private var desktopHidden: Bool { UserDefaults.standard.bool(forKey: desktopHiddenKey) }

    @objc private func toggleDesktop() {
        UserDefaults.standard.set(!desktopHidden, forKey: desktopHiddenKey) // the observer above does the rest
    }

    @objc private func jumpToLastDone() { lastDone?.open() }

    @objc private func toggleNotice() { notice.toggle() }

    @objc private func toggleHook() {
        if hook.isConnected { Welcome.disconnect(hook) } else { Welcome.connect(hook) }
    }

    @objc private func toggleLoginItem() { Welcome.attempt { try LoginItem.toggle() } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(jumpToLastDone): return lastDone != nil
        case #selector(toggleDesktop): item.state = desktopHidden ? .off : .on
        case #selector(toggleHook): item.state = hook.isConnected ? .on : .off
        case #selector(toggleNotice): item.state = notice.isOn ? .on : .off
        case #selector(toggleLoginItem): item.state = LoginItem.isOn ? .on : .off
        default: break
        }
        return true
    }

    private var cellSize: CGFloat {
        let saved = UserDefaults.standard.double(forKey: cellSizeKey) // 0 when missing or not a number
        return saved > 0 ? min(4, max(1, (saved * 2).rounded() / 2)) : defaultCellSize
    }

    private func scheduleNextPetal() {
        timer?.invalidate()
        guard !screenAsleep else { return }
        let petal = character.motion.petal
        let saved = UserDefaults.standard.double(forKey: intervalKey) // 0 when missing or not a number
        let idle = saved > 0 ? max(0.5, saved) : petal.idleIntervalSec
        let interval = typing.isTyping ? min(idle, petal.typingIntervalSec) : idle
        let jitter = Double.random(in: -petal.intervalJitter...petal.intervalJitter)
        timer = Timer.scheduledTimer(withTimeInterval: interval * (1 + jitter), repeats: false) { [weak self] _ in
            guard let self else { return }
            let isTyping = self.typing.isTyping
            if let desktop = self.desktop, desktop.isVisible { desktop.stage.petalIsDue(typing: isTyping, idleInterval: idle) }
            self.statusBar.stage.petalIsDue(typing: isTyping, idleInterval: idle)
            self.scheduleNextPetal()
        }
        timer?.tolerance = interval * 0.05
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // no Dock icon
app.run()
