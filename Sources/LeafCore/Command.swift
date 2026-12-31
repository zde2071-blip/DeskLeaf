import Foundation

package struct SceneCommand: Codable {
    package enum Action: String, Codable { case activate, picker, status, manage }
    package let action: Action
    package let scene: UUID?
    package let fromOrca: Bool
    package let id: UUID
    package let time: Date
    package init(action: Action, scene: UUID? = nil, fromOrca: Bool = false) {
        self.id = UUID()
        self.time = Date()
        self.action = action
        self.scene = scene
        self.fromOrca = fromOrca
    }
}

package struct CommandReply: Codable {
    package let ok: Bool
    package let message: String
    package init(ok: Bool, message: String) {
        self.ok = ok
        self.message = message
    }
}

package struct CommandFolder {
    package let url: URL

    package init(root: URL) throws {
        url = root.appendingPathComponent("Commands", isDirectory: true)
        try LibraryFile.secureDirectory(url)
    }
    package func request(_ id: UUID) -> URL { url.appendingPathComponent(id.uuidString + ".request") }
    package func response(_ id: UUID) -> URL { url.appendingPathComponent(id.uuidString + ".reply") }

    package func send(_ command: SceneCommand, timeout: Double = 40) throws -> CommandReply {
        let request = request(command.id)
        let reply = response(command.id)
        defer {
            try? FileManager.default.removeItem(at: request)
            try? FileManager.default.removeItem(at: reply)
        }
        try LibraryFile.privateWrite(JSONEncoder().encode(command), to: request)
        let start = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - start < timeout {
            if let data = try? Data(contentsOf: reply) {
                return try JSONDecoder().decode(CommandReply.self, from: data)
            }
            Thread.sleep(forTimeInterval: 0.045)
        }
        throw LeafFailure(
            text("一页未及时响应。请在菜单栏查看当前状态。", "DeskLeaf timed out. Check the menu bar for its current state."))
    }

    package func pending() -> [SceneCommand] {
        let manager = FileManager.default
        let files =
            (try? manager.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey]))
            ?? []
        var result: [SceneCommand] = []
        for file in files {
            guard ["request", "reply"].contains(file.pathExtension),
                let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                let info = try? file.resourceValues(forKeys: [
                    .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey,
                ]),
                info.isSymbolicLink == false, let count = info.fileSize, count < 4096
            else { continue }
            if let date = info.contentModificationDate, date.timeIntervalSinceNow < -90 {
                try? manager.removeItem(at: file)
                continue
            }
            guard file.pathExtension == "request", let data = try? Data(contentsOf: file),
                let command = try? JSONDecoder().decode(SceneCommand.self, from: data), command.id == id,
                abs(command.time.timeIntervalSinceNow) <= 35
            else { continue }
            do { try manager.removeItem(at: file) } catch { continue }
            result.append(command)
        }
        return result.sorted { $0.time < $1.time }
    }
}
