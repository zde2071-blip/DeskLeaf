import AppKit
import Carbon
import LeafCore

@MainActor func openSafariWindow(_ urls: [String], selected: Int) throws {
    let script = NSAppleScript(
        source: """
            on openPages(pageURLs, selectedTab)
                with timeout of 3 seconds
                    tell application id "com.apple.Safari"
                        set previousIDs to id of every window
                        make new document with properties {URL:(item 1 of pageURLs)}
                        set createdIDs to {}
                        repeat with wid in (id of every window)
                            if (contents of wid) is not in previousIDs then set end of createdIDs to contents of wid
                        end repeat
                        if (count createdIDs) is not 1 then error "无法确定新建的 Safari 窗口。"
                        set wid to item 1 of createdIDs
                        repeat with i from 2 to count of pageURLs
                            make new tab at end of tabs of window id wid with properties {URL:(item i of pageURLs)}
                        end repeat
                        set current tab of window id wid to tab selectedTab of window id wid
                    end tell
                end timeout
            end openPages
            """)
    let event = NSAppleEventDescriptor(
        eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
        targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
        transactionID: AETransactionID(kAnyTransactionID))
    event.setParam(NSAppleEventDescriptor(string: "openpages"), forKeyword: AEKeyword(keyASSubroutineName))
    let pages = NSAppleEventDescriptor.list()
    for (index, url) in urls.enumerated() { pages.insert(NSAppleEventDescriptor(string: url), at: index + 1) }
    let args = NSAppleEventDescriptor.list()
    args.insert(pages, at: 1)
    args.insert(NSAppleEventDescriptor(int32: Int32(selected + 1)), at: 2)
    event.setParam(args, forKeyword: AEKeyword(keyDirectObject))
    var error: NSDictionary?
    guard script?.executeAppleEvent(event, error: &error) != nil, error == nil else {
        throw LeafFailure(text("无法在 Safari 新窗口中打开网页。", "Safari could not open a new window."))
    }
}
