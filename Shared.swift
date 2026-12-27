import Foundation

let label = "me.yuxiao.ProxyBridge.agent"
let endpoint = "http://127.0.0.1:3128"
let pref = UserDefaults(suiteName:"me.yuxiao.ProxyBridge")!

@objc(BridgeControl) protocol BridgeControl {
    func snapshot(reply: @escaping (Data) -> Void)
    func refresh(reply: @escaping () -> Void)
}

struct Snapshot: Codable {
    var mode = "正在读取"
    var source = ""
    var updated: Date?
    var warning = ""
    var direct = 0
    var proxy = 0
    var failed = 0
    var active = 0
    var since = Date()
}

extension NSLock {
    func sync<T>(_ f: () -> T) -> T { lock(); defer {unlock()}; return f() }
}
