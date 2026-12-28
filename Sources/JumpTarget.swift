import AppKit

/// Where a task finished: the app and, for the Claude app, the session in it.
struct JumpTarget {
    private static let claudeApp = "com.anthropic.claudefordesktop"

    let app: String
    let session: String?

    /// entry: what the hook left, "<app> <session>"; the session is missing outside the Claude app and in hooks from before 0.2
    init?(_ entry: String) {
        let parts = entry.split(separator: " ")
        guard let app = parts.first, app.contains(".") else { return nil }
        self.app = String(app)
        session = parts.count == 2 && self.app == Self.claudeApp && Self.isValid(parts[1]) ? String(parts[1]) : nil
    }

    /// Anything on this Mac can write the entry, so only a well-formed session number goes into a link.
    private static func isValid(_ session: Substring) -> Bool {
        session.hasPrefix("local_") && UUID(uuidString: String(session.dropFirst("local_".count))) != nil
    }

    func open() {
        guard let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        guard let session, let link = URL(string: "claude://claude.ai/epitaxy/\(session)") else { return bringToFront(place) }
        NSWorkspace.shared.open([link], withApplicationAt: place, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if error != nil { bringToFront(place) }
        }
    }

    private func bringToFront(_ place: URL) {
        NSWorkspace.shared.openApplication(at: place, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { NSLog("jump: \(error.localizedDescription)") }
        }
    }
}
