import Foundation

@main struct BrowserSleepProbe {
    static func main() async throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let root = ProcessInfo.processInfo.environment["DESKLEAF_TEST_HOME"], args.count >= 4,
            args.dropFirst(2).allSatisfy({ $0.hasPrefix("http://127.0.0.1:") })
        else { exit(2) }
        let folder = URL(fileURLWithPath: root)
        var record = WindowRecord(
            app: "com.google.Chrome", name: "Chrome", title: "Browser QA",
            key: WindowID(pid: 5, launch: 10, number: 35), pages: Array(args.dropFirst(2)), selected: Int(args[1])!)
        record.browserSession = args[0]
        print(try await TabSleep.send([record], root: folder))
    }
}
