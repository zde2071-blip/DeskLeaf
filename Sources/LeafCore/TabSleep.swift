import Foundation
import Darwin
import CryptoKit

package enum TabSleep {
    package static let host = "io.deskleaf.tabs"
    package static let origin = "chrome-extension://jdcolpdmcnacifdfpkanfaafgaokngpe/"
    package static let locations = [
        "com.microsoft.edgemac": "Microsoft Edge", "com.google.Chrome": "Google/Chrome",
        "com.brave.Browser": "BraveSoftware/Brave-Browser",
    ]
    package struct Target: Codable {
        let window: Int
        let count: Int
        let selected: Int
        let fingerprint: String
        init?(_ record: WindowRecord, salt: String) {
            guard let identifier = record.browserSession, let number = Int(identifier), number > 0,
                Destinations.chromium.contains(record.app), record.canOpen, record.pages.count > 1
            else { return nil }
            window = number
            count = record.pages.count
            selected = record.selected
            let input = ([salt] + record.pages).joined(separator: "\n")
            fingerprint = SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
        }
    }
    package struct Request: Codable {
        let id: String
        let action: String
        let until: Double
        let targets: [Target]
        package init(_ windows: [WindowRecord]) {
            let salt = UUID().uuidString
            id = salt
            action = "sleep"
            until = Date().addingTimeInterval(18).timeIntervalSince1970 * 1000
            targets = windows.prefix(64).compactMap { Target($0, salt: salt) }
        }
    }
    struct Reply: Codable {
        let id: String
        let released: Int
    }

    static func directory(_ root: URL, app: String) -> URL {
        root.appendingPathComponent("BrowserLinks", isDirectory: true).appendingPathComponent(
            app, isDirectory: true)
    }

    package static func connections(_ app: String, root: URL = LibraryFile.defaultFolder) -> [URL] {
        guard locations[app] != nil else { return [] }
        let manager = FileManager.default
        let base = directory(root, app: app)
        let entries =
            (try? manager.contentsOfDirectory(
                at: base, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? []
        return entries.filter { item in
            guard UUID(uuidString: item.lastPathComponent) != nil,
                let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                values.isDirectory == true, values.isSymbolicLink == false
            else { return false }
            let lock = Darwin.open(item.appendingPathComponent(".live").path, O_RDWR | O_NOFOLLOW)
            guard lock >= 0 else { return false }
            defer { close(lock) }
            return flock(lock, LOCK_EX | LOCK_NB) != 0 && errno == EWOULDBLOCK
        }
    }

    package static func send(_ records: [WindowRecord], root: URL = LibraryFile.defaultFolder) async throws -> Int {
        let groups = Dictionary(grouping: records, by: \.app)
        var plans: [(URL, Request)] = []
        for (app, windows) in groups {
            let links = connections(app, root: root)
            guard links.count <= 1 else {
                throw LeafFailure(
                    text("同一浏览器有多个配置连接了扩展。请只在一个配置中启用。", "Use the extension in just one profile of each browser."))
            }
            let request = Request(windows)
            if let link = links.first, !request.targets.isEmpty { plans.append((link, request)) }
        }
        guard !plans.isEmpty else {
            throw LeafFailure(
                text("未找到可核对的浏览器连接。请检查设置里的「标签休眠」。", "No verified browser link. Check Tab sleep in Settings."))
        }
        var outstanding = plans
        defer {
            for (link, request) in plans {
                for suffix in ["request", "sent", "reply"] {
                    try? FileManager.default.removeItem(at: link.appendingPathComponent(request.id + "." + suffix))
                }
            }
        }
        for (link, request) in plans {
            try LibraryFile.privateWrite(
                JSONEncoder().encode(request), to: link.appendingPathComponent(request.id + ".request"))
        }
        var released = 0
        let deadline = ContinuousClock.now + .seconds(20)
        while !outstanding.isEmpty && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(55))
            outstanding.removeAll { link, request in
                let url = link.appendingPathComponent(request.id + ".reply")
                guard let data = try? Data(contentsOf: url), data.count < 4096,
                    let response = try? JSONDecoder().decode(Reply.self, from: data), response.id == request.id,
                    (0...request.targets.reduce(0) { $0 + $1.count - 1 }).contains(response.released)
                else { return false }
                released += response.released
                return true
            }
        }
        if released == 0 && !outstanding.isEmpty {
            throw LeafFailure(
                text("浏览器没有及时回复，场景保持待命。", "No confirmation from the browser. The scene stays on standby."))
        }
        return released
    }
}
