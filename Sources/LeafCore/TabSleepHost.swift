import Darwin
import Foundation

package enum TabSleepHost {
    private struct Greeting: Decodable {
        let version: Int
        let browser: String
    }

    private static func read(_ count: Int) throws -> Data? {
        var data = Data()
        while data.count < count {
            guard let next = try FileHandle.standardInput.read(upToCount: count - data.count), !next.isEmpty else {
                return nil
            }
            data.append(next)
        }
        return data
    }
    private static func packet() throws -> Data? {
        guard let header = try read(4) else { return nil }
        let count = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian)
        guard (1...4096).contains(count) else { throw LeafFailure("Invalid browser packet.") }
        return try read(count)
    }
    private static func post(_ data: Data) throws {
        var size = UInt32(data.count).littleEndian
        var output = Data(bytes: &size, count: 4)
        output.append(data)
        try FileHandle.standardOutput.write(contentsOf: output)
    }

    private static func receive(_ folder: URL) {
        let manager = FileManager.default
        for name in (try? manager.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasSuffix(".request") {
            let id = String(name.dropLast(8))
            let file = folder.appendingPathComponent(name)
            let sent = folder.appendingPathComponent(id + ".sent")
            let now = Date().timeIntervalSince1970 * 1000
            guard UUID(uuidString: id) != nil,
                let attrs = try? manager.attributesOfItem(atPath: file.path),
                attrs[.type] as? FileAttributeType == .typeRegular, (attrs[.size] as? Int ?? Int.max) < 32_768,
                let data = try? Data(contentsOf: file),
                let job = try? JSONDecoder().decode(TabSleep.Request.self, from: data),
                job.id == id, job.action == "sleep", job.until > now, job.until < now + 21_000,
                (1...64).contains(job.targets.count),
                job.targets.allSatisfy({ $0.fingerprint.count == 64 && (2...128).contains($0.count) }),
                (try? manager.moveItem(at: file, to: sent)) != nil
            else { continue }
            if let packet = try? JSONEncoder().encode(job) { try? post(packet) }
        }
    }

    package static func run(root: URL) throws {
        guard let hello = try packet(),
            let greeting = try? JSONDecoder().decode(Greeting.self, from: hello), greeting.version == 1,
            TabSleep.locations[greeting.browser] != nil
        else { throw LeafFailure("Unexpected browser.") }
        let folder = TabSleep.directory(root, app: greeting.browser).appendingPathComponent(UUID().uuidString)
        try LibraryFile.secureDirectory(folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let lock = Darwin.open(
            folder.appendingPathComponent(".live").path, O_CREAT | O_RDWR | O_EXCL | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw LeafFailure("No browser link.") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw LeafFailure("Browser link in use.") }
        let directory = Darwin.open(folder.path, O_EVTONLY)
        guard directory >= 0 else { throw LeafFailure("Cannot watch browser link.") }
        let queue = DispatchQueue(label: "io.deskleaf.tab-sleep")
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: directory, eventMask: .write, queue: queue)
        source.setEventHandler { receive(folder) }
        source.setCancelHandler { close(directory) }
        try post(Data(#"{"ready":true}"#.utf8))
        source.resume()
        defer { source.cancel() }
        queue.async { receive(folder) }
        while let message = try packet() {
            guard let reply = try? JSONDecoder().decode(TabSleep.Reply.self, from: message),
                UUID(uuidString: reply.id) != nil, (0...8192).contains(reply.released),
                FileManager.default.fileExists(atPath: folder.appendingPathComponent(reply.id + ".sent").path)
            else { continue }
            try LibraryFile.privateWrite(
                JSONEncoder().encode(reply), to: folder.appendingPathComponent(reply.id + ".reply"))
        }
    }
}
