import Foundation

/// Connects Claude Code: a Stop hook in its settings file tells this app that a task is done.
/// The file belongs to the user, so only the needed lines go in or out; everything else keeps its exact text.
struct ClaudeHook {
    enum Failure: Error { case notInstalled, unreadable, unexpected, changedByHand }

    static let signal = "app.leaflife.desk.done"

    let file: URL
    let command: String
    /// what version 0.1 put in: it still works, without the session, and can be taken out
    private let oldCommand: String

    init(file: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json"),
         appID: String = Bundle.main.bundleIdentifier ?? "local.besidesk") {
        self.file = file.resolvingSymlinksInPath() // some people keep it elsewhere and link to it
        let command = { (entry: String) in "defaults write \(appID) doneApps -array-add \"\(entry)\"; notifyutil -p \(Self.signal)" }
        self.command = command("${__CFBundleIdentifier:-unknown} ${CLAUDE_CODE_HOST_SESSION_ID:-}")
        oldCommand = command("${__CFBundleIdentifier:-unknown}")
    }

    var isInstalled: Bool { FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) }

    /// true also for a hook the user wrote, as long as it sends the signal
    var isConnected: Bool {
        guard let data = try? Data(contentsOf: file), let root = try? parse(data) else { return false }
        return stopGroups(root).contains { group in commands(group).contains { $0.contains(Self.signal) } }
    }

    func connect() throws {
        if isConnected { return }
        guard isInstalled else { throw Failure.notInstalled }
        let group: [String: Any] = ["hooks": [["type": "command", "command": command]]]
        guard FileManager.default.fileExists(atPath: file.path) else {
            return try write(Data("{\n  \"hooks\": {\n    \"Stop\": [\n      \(groupText(indent: 6))\n    ]\n  }\n}\n".utf8), expecting: ["hooks": ["Stop": [group]]])
        }
        let (data, root) = try read()
        var expected = root
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        hooks["Stop"] = stopGroups(root) + [group]
        expected["hooks"] = hooks

        let json = JSONSource(data)
        let top = json.start
        let result: Data
        if let hooksAt = json.member("hooks", of: top) {
            if let stopAt = json.member("Stop", of: hooksAt) {
                result = json.appending(groupText(indent: 6), to: stopAt, indent: 6)
            } else {
                result = json.appending("\"Stop\": [\n      \(groupText(indent: 6))\n    ]", to: hooksAt, indent: 4)
            }
        } else {
            result = json.appending("\"hooks\": {\n    \"Stop\": [\n      \(groupText(indent: 6))\n    ]\n  }", to: top, indent: 2)
        }
        try write(result, expecting: expected)
    }

    /// takes out exactly what `connect` put in
    func disconnect() throws {
        guard isConnected else { return }
        let (data, root) = try read()
        let groups = stopGroups(root)
        let json = JSONSource(data)
        guard let index = groups.firstIndex(where: { [[command], [oldCommand]].contains(commands($0)) && ($0["hooks"] as? [Any])?.count == 1 }),
              let hooksAt = json.member("hooks", of: json.start), let stopAt = json.member("Stop", of: hooksAt) else { throw Failure.changedByHand }
        var expected = root
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        hooks["Stop"] = groups.enumerated().filter { $0.offset != index }.map(\.element)
        expected["hooks"] = hooks
        try write(json.removing(item: index, of: stopAt), expecting: expected)
    }

    private func groupText(indent: Int) -> String {
        let pad = String(repeating: " ", count: indent)
        let quoted = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return ["{", "  \"hooks\": [", "    {", "      \"type\": \"command\",", "      \"command\": \"\(quoted)\"", "    }", "  ]", "}"]
            .joined(separator: "\n" + pad)
    }

    private func stopGroups(_ root: [String: Any]) -> [[String: Any]] { (root["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]] ?? [] }

    private func commands(_ group: [String: Any]) -> [String] { (group["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } }

    private func parse(_ data: Data) throws -> [String: Any] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadable }
        return root
    }

    private func read() throws -> (Data, [String: Any]) {
        guard let data = try? Data(contentsOf: file) else { throw Failure.unreadable }
        return (data, try parse(data))
    }

    /// writes only when the new text means exactly what was intended
    private func write(_ data: Data, expecting expected: [String: Any]) throws {
        guard let result = try? parse(data), NSDictionary(dictionary: result).isEqual(to: expected) else { throw Failure.unexpected }
        let mode = try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]
        try data.write(to: file, options: .atomic)
        if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path) }
    }
}

/// Finds places in JSON text that is already known to be valid. Positions are byte offsets.
private struct JSONSource {
    private let bytes: [UInt8]

    init(_ data: Data) { bytes = [UInt8](data) }

    /// where the outermost value starts
    var start: Int { bytes.firstIndex(of: UInt8(ascii: "{")) ?? 0 }

    /// where the value of `key` starts, in the object at `object`
    func member(_ key: String, of object: Int) -> Int? {
        for item in items(of: object) where bytes[item.lowerBound..<endOfValue(item.lowerBound)].elementsEqual("\"\(key)\"".utf8) {
            return skipSpace(skipSpace(endOfValue(item.lowerBound)) + 1) // past the colon
        }
        return nil
    }

    func appending(_ item: String, to container: Int, indent: Int) -> Data {
        let pad = "\n" + String(repeating: " ", count: indent)
        if let last = items(of: container).last { return replacing(last.upperBound..<last.upperBound, with: "," + pad + item) }
        let closing = "\n" + String(repeating: " ", count: max(0, indent - 2))
        return replacing(container + 1..<endOfValue(container) - 1, with: pad + item + closing)
    }

    func removing(item index: Int, of container: Int) -> Data {
        let all = items(of: container)
        if index > 0 { return replacing(all[index - 1].upperBound..<all[index].upperBound, with: "") }
        if all.count > 1 { return replacing(all[0].lowerBound..<all[1].lowerBound, with: "") }
        return replacing(container + 1..<endOfValue(container) - 1, with: "")
    }

    private func replacing(_ range: Range<Int>, with text: String) -> Data { Data(bytes[..<range.lowerBound] + Array(text.utf8) + bytes[range.upperBound...]) }

    /// the elements of an array, or the "key: value" pairs of an object
    private func items(of container: Int) -> [Range<Int>] {
        var found: [Range<Int>] = []
        var i = skipSpace(container + 1)
        while i < bytes.count, bytes[i] != UInt8(ascii: "]"), bytes[i] != UInt8(ascii: "}") {
            var end = endOfValue(i)
            let next = skipSpace(end)
            if next < bytes.count, bytes[next] == UInt8(ascii: ":") { end = endOfValue(skipSpace(next + 1)) }
            found.append(i..<end)
            i = skipSpace(end)
            if i < bytes.count, bytes[i] == UInt8(ascii: ",") { i = skipSpace(i + 1) }
        }
        return found
    }

    private func skipSpace(_ from: Int) -> Int {
        var i = from
        while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
        return i
    }

    private func endOfValue(_ from: Int) -> Int {
        var i = from
        var depth = 0
        while i < bytes.count {
            switch bytes[i] {
            case UInt8(ascii: "\""):
                i += 1
                while i < bytes.count, bytes[i] != UInt8(ascii: "\"") { i += bytes[i] == UInt8(ascii: "\\") ? 2 : 1 }
                i += 1
                if depth == 0 { return min(i, bytes.count) }
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
                i += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                if depth == 0 { return i } // the end of a number or word that closes its container
                depth -= 1
                i += 1
                if depth == 0 { return i }
            case UInt8(ascii: ","), UInt8(ascii: ":"), 0x20, 0x09, 0x0A, 0x0D:
                if depth == 0 { return i }
                i += 1
            default: i += 1
            }
        }
        return bytes.count
    }
}
