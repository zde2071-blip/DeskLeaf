import Foundation
import Testing
@testable import LeafCore

@Test func sessionFallbackRequiresTheEntireLiveStripAndItsSelection() throws {
    // A Chromium v3 fixture with two UTF-16 titles, two tabs, second selected.
    let bytes = try #require(
        Data(
            base64Encoded:
                "U05TUwMAAAAJAAACAAAAAQAAAAkAAAIAAAADAAAACQACAQAAAAAAAAAJAAIDAAAAAQAAADEABiwAAAABAAAAAAAAABUAAABodHRwczovL2V4YW1wbGUub3JnL2EAAAABAAAAQQAAADEABiwAAAADAAAAAAAAABUAAABodHRwczovL2V4YW1wbGUub3JnL2IAAAABAAAAdZgAAAkACAIAAAABAAAA"
        ))
    let windows = ChromiumSession.parse(bytes, profile: "Profile 4")
    let row = try #require(windows.first)
    #expect(windows.count == 1)
    #expect(row.urls == ["https://example.org/a", "https://example.org/b"])
    #expect(row.titles == ["A", "页"])
    #expect(row.selected == 1)
    let record = WindowRecord(
        app: "com.google.Chrome", name: "Chrome", title: "页",
        key: .init(pid: 1, launch: 1, number: 2), pages: ["https://example.org/b"])
    #expect(row.score(record: record, bounds: [], tabTitles: ["A", "页"], selected: 1) != nil)
    #expect(row.score(record: record, bounds: [], tabTitles: ["Other", "页"], selected: 1) == nil)
    #expect(row.score(record: record, bounds: [], tabTitles: ["A", "页"], selected: 0) == nil)
    #expect(ChromiumSession.parse(bytes, profile: "../Default").isEmpty)
    let closed = bytes + Data([5, 0, 17, 2, 0, 0, 0])
    #expect(ChromiumSession.parse(closed, profile: "Default").isEmpty)
    #expect(ChromiumSession.parse(bytes.prefix(63), profile: "Default").isEmpty)
}

@Test func onlyUnambiguousWebAndLocalFileDestinationsCanReopen() throws {
    for item in [
        "file:///tmp/file", "javascript:alert(1)", "https://name:secret@example.org",
        "https://example.org\\@other.example", "https://example.org/\n", "--no-sandbox", "about:blank",
    ] {
        #expect(Destinations.web(item) == nil)
    }
    #expect(Destinations.web("HTTPS://EXAMPLE.ORG") == "https://example.org/")
    #expect(Destinations.document("file://server/share/test", app: "com.apple.Preview") == nil)
    #expect(Destinations.document("file:///tmp/example%00.pdf", app: "com.apple.Preview") == nil)
    #expect(Destinations.document("/tmp/报告.pdf", app: "com.apple.Preview") == "file:///tmp/%E6%8A%A5%E5%91%8A.pdf")
    #expect(Destinations.document("obsidian://advanced-uri?vault=A", app: "md.obsidian") == nil)
    #expect(Destinations.obsidianLink(title: "Plan - A+B - Obsidian 1.0") == "obsidian://open?vault=A%2BB")
}

@Test func disconnectedDisplayRestoresInsideAvailableWorkArea() {
    let screen = CGRect(x: -1440, y: 30, width: 1440, height: 900)
    let saved = SceneGeometry.relative(CGRect(x: -720, y: 30, width: 720, height: 450), to: screen)
    let newScreen = CGRect(x: 0, y: 24, width: 1080, height: 720)
    #expect(
        SceneGeometry.destination(frame: saved, placement: nil, current: .zero, display: newScreen)
            == CGRect(x: 540, y: 24, width: 540, height: 360))
    #expect(
        SceneGeometry.destination(frame: [-1, -1, 2, 2], placement: nil, current: .zero, display: newScreen)
            == newScreen)
    #expect(!SceneGeometry.valid([.nan, 0, 1, 1]))
}

@Test func browserEvidenceRequiresOneUncontestedWindowAndKeepsOriginalIndices() {
    #expect(BrowserTabs.assignments([[16, 16], [64, 8]]) == [1: 0])
    #expect(BrowserTabs.assignments([[8], [8]]) == [:])
    #expect(BrowserTabs.assignments([[8, 2], [nil, 16]]) == [0: 0, 1: 1])
    var record = WindowRecord(
        app: "com.google.Chrome", name: "Chrome", title: "Guide",
        key: .init(pid: 1, launch: 1, number: 3))
    let tabs = BrowserTabs(
        urls: ["chrome://settings/", "https://a.example", "about:blank", "https://b.example"],
        titles: ["Settings", "Index", "Blank", "Guide"], selected: 3)
    #expect(tabs.score(record: record, bounds: [], tabTitles: [], selected: nil) == nil)
    tabs.apply(to: &record)
    #expect(record.tabOrder == [1, 3])
    #expect(record.tabTitles == ["Index", "Guide"])
    #expect(record.selected == 1)
    #expect(record.missingTabCount == 2)
    #expect(!record.canOpen)
    var selection = CaptureSelection(Snapshot([record]))
    selection.select(record, false)
    selection.select(record, tab: 0, true)
    selection.select(record, tab: 1, true)
    #expect(selection.records.first?.separate == true)
    #expect(selection.records.first?.canOpen == true)
}

@Test func versionOneLibraryIsPreservedBeforeWritingVersionTwo() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try LibraryFile.secureDirectory(root)
    let file = LibraryFile(folder: root)
    let legacy = Data(
        #"{"version":1,"pages":[{"id":"AE4E0403-A8CA-44C5-9E14-C440E5A63490","name":"Study","symbol":"book","group":"","initial":{"windows":[],"date":777},"latest":{"windows":[],"date":800}}],"pins":[],"parked":[],"captureTabs":true,"sessionFallback":false,"shortcut":1}"#
            .utf8)
    try legacy.write(to: file.url)
    var state = try file.load()
    #expect(try Data(contentsOf: file.url) == legacy)
    #expect(state.version == 2)
    #expect(state.pages.first?.initial.date.timeIntervalSinceReferenceDate == 777)
    try file.save(state)
    state.commandDigits = true
    try file.save(state)
    #expect(try Data(contentsOf: root.appendingPathComponent("library.v1.json")) == legacy)
    #expect(try LibraryFile(folder: root).load() == state)
}
