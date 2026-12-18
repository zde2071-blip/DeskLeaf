import Darwin
import Foundation
import LeafCore

@MainActor
final class CommandReceiver {
    private let lock: Int32
    private let channel: CommandFolder
    private let source: DispatchSourceFileSystemObject
    private let handle: (SceneCommand) async throws -> String
    private var processing = false

    init(root: URL, handle: @escaping (SceneCommand) async throws -> String) throws {
        self.handle = handle
        let channel = try CommandFolder(root: root)
        self.channel = channel
        let fd = Darwin.open(root.appendingPathComponent(".running").path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if fd >= 0 { close(fd) }
            throw LeafFailure("DeskLeaf is already running or its storage is unavailable.")
        }
        lock = fd
        let directory = Darwin.open(channel.url.path, O_EVTONLY)
        guard directory >= 0 else { close(fd); throw LeafFailure("Cannot monitor commands.") }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: directory, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.receive() }
        source.setCancelHandler { close(directory) }
        source.resume()
        receive()
    }

    deinit {
        source.cancel()
        close(lock)
    }

    private func receive() {
        guard !processing else { return }
        processing = true
        Task { @MainActor in
            defer { processing = false }
            while true {
                let commands = channel.pending()
                guard !commands.isEmpty else { break }
                for command in commands {
                    let response: CommandReply
                    do {
                        if abs(command.time.timeIntervalSinceNow) > 35 { throw LeafFailure("Command expired.") }
                        response = CommandReply(ok: true, message: try await handle(command))
                    } catch {
                        response = CommandReply(ok: false, message: error.localizedDescription)
                    }
                    if let data = try? JSONEncoder().encode(response) {
                        try? LibraryFile.privateWrite(data, to: channel.response(command.id))
                    }
                }
            }
        }
    }
}
