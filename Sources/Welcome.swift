import AppKit

/// The one question at the first launch. Everything in it can be changed from the menu later.
enum Welcome {
    /// the name is from when this only covered the login item; whoever has it set has already started the app before
    private static let shownKey = "loginItemOffered"

    static func showOnce(appName: String, hook: ClaudeHook) {
        guard !UserDefaults.standard.bool(forKey: shownKey) else { return }
        let alert = NSAlert()
        // elsewhere (Downloads, for example) macOS may run a hidden copy, and starting at login would not last
        guard Bundle.main.bundlePath.hasPrefix("/Applications/") else {
            alert.messageText = text("응용 프로그램 폴더로 옮겨 주세요", "Please move \(appName) to Applications")
            alert.informativeText = text("\(appName)를 응용 프로그램 폴더로 옮긴 뒤 다시 열면 처음 설정을 할 수 있습니다.",
                                         "Move \(appName) to the Applications folder and open it again to finish setting up.")
            show(alert)
            return
        }
        alert.messageText = text("상태바와 바탕화면에 벚나무를 심었어요", "Your cherry tree is in the menu bar and on the desktop")
        let canConnect = hook.isInstalled && !hook.isConnected
        if canConnect {
            alert.informativeText = text("Claude Code에 연결하면 작업이 끝날 때 꽃이 켜집니다. ~/.claude/settings.json에 작업 완료 훅 하나를 추가합니다. 나중에 메뉴에서 연결하거나 끊을 수 있습니다.",
                                         "Connect Claude Code and the flowers light up when a task is done. This adds one Stop hook to ~/.claude/settings.json. You can connect or disconnect later from the menu.")
            alert.addButton(withTitle: text("연결하기", "Connect"))
            alert.addButton(withTitle: text("나중에", "Not now"))
        } else {
            alert.informativeText = text("설정과 종료는 상태바의 나무를 누르면 나옵니다.", "Click the tree in the menu bar for settings and to quit.")
        }
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = text("로그인할 때 자동 실행", "Start at login")
        let answer = show(alert)
        UserDefaults.standard.set(true, forKey: shownKey)
        if alert.suppressionButton?.state == .on, !LoginItem.isOn { attempt { try LoginItem.toggle() } }
        if canConnect, answer == .alertFirstButtonReturn { connect(hook) }
    }

    static func connect(_ hook: ClaudeHook) {
        do {
            try hook.connect()
            let alert = NSAlert()
            alert.messageText = text("Claude Code에 연결했습니다", "Claude Code is connected")
            alert.informativeText = text("다음 작업이 끝나면 꽃이 켜집니다. 이미 열려 있던 Claude Code에서 켜지지 않으면 껐다가 다시 켜 주세요.",
                                         "The flowers light up when the next task is done. If a Claude Code that was already open does not light them, restart it.")
            show(alert)
        } catch { explain(error) }
    }

    static func disconnect(_ hook: ClaudeHook) {
        do { try hook.disconnect() } catch { explain(error) }
    }

    static func attempt(_ work: () throws -> Void) {
        do { try work() } catch { show(NSAlert(error: error)) }
    }

    private static func explain(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch error {
        case ClaudeHook.Failure.notInstalled:
            alert.messageText = text("Claude Code를 찾지 못했습니다", "Claude Code was not found")
            alert.informativeText = text("홈 폴더에 .claude 폴더가 없습니다. Claude Code를 한 번 실행한 뒤 다시 연결해 주세요.",
                                         "There is no .claude folder in your home folder. Run Claude Code once, then connect again.")
        case ClaudeHook.Failure.changedByHand:
            alert.messageText = text("직접 넣은 훅은 지우지 않습니다", "This hook was added by hand")
            alert.informativeText = text("~/.claude/settings.json의 Stop 훅에서 \(ClaudeHook.signal)이 있는 명령을 직접 지워 주세요.",
                                         "To disconnect, remove the Stop hook that contains \(ClaudeHook.signal) from ~/.claude/settings.json.")
        case is ClaudeHook.Failure:
            alert.messageText = text("설정 파일을 고치지 않았습니다", "The settings file was not changed")
            alert.informativeText = text("~/.claude/settings.json의 내용이 예상과 달라서 그대로 두었습니다.",
                                         "~/.claude/settings.json is not in the expected form, so it was left as it is.")
        default:
            show(NSAlert(error: error))
            return
        }
        show(alert)
    }

    @discardableResult
    private static func show(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true) // an app without a Dock icon is not in front by itself
        return alert.runModal()
    }
}
