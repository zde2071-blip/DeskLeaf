import Testing
import Foundation
@testable import LeafCore

private func browser(_ id: UInt32, _ urls: [String]) -> WindowRecord {
    WindowRecord(
        app: "com.microsoft.edgemac", name: "Edge", title: "Shared site",
        key: WindowID(pid: 321, launch: 1, number: id), pages: urls)
}

@Test func oneCommonHomepageCannotTakeTheOtherProjectsWindow() {
    let a = browser(11, ["https://example.org/a", "https://github.com/"])
    let b = browser(12, ["https://example.org/b", "https://github.com/"])
    #expect(WindowMatching.resolve([a], in: [b]) == [.open])
    #expect(WindowMatching.resolve([a], in: [b, a]) == [.use(a.key)])
    var stale = b
    stale.key = a.key
    #expect(WindowMatching.resolve([a], in: [stale]) == [.open])
}

@Test func ambiguousIdenticalTabsRequireAChoice() {
    let urls = ["https://example.org/"]
    #expect(
        WindowMatching.resolve([browser(11, urls)], in: [browser(12, urls), browser(13, urls)]) == [.uncertain])
}

@Test func inaccessibleTabsNeverLaunchASecondCopyOfTheSameWindow() {
    let saved = browser(21, ["https://example.org/"])
    var hidden = saved
    hidden.pages = []
    hidden.incomplete = true
    hidden.title = "Unknown tab"
    #expect(WindowMatching.resolve([saved], in: [hidden]) == [.uncertain])
    hidden.title = saved.title
    #expect(WindowMatching.resolve([saved], in: [hidden]) == [.use(saved.key)])
}

@Test func aPartialTabReadCannotOverrideAConflictingTabSet() {
    let saved = browser(30, ["https://example.org/a", "https://example.org/common"])
    var other = browser(30, ["https://example.org/b", "https://example.org/common"])
    other.incomplete = true
    #expect(WindowMatching.resolve([saved], in: [other]) == [.uncertain])
}
