import AppKit
import SwiftUI
import ServiceManagement
import CFNetwork
import Combine

private func localized(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: nil)
}

struct ProxyRow: Equatable {
    let label:String
    let value:String
    static func current() -> [ProxyRow] {
        guard let raw=CFNetworkCopySystemProxySettings()?.takeRetainedValue() else {
            return [ProxyRow(label:localized("系统代理"),value:localized("无法读取"))]
        }
        let d=raw as NSDictionary
        func enabled(_ key:String)->Bool {(d[key] as? NSNumber)?.boolValue == true}
        var rows=[ProxyRow]()
        if enabled("ProxyAutoConfigEnable") {
            var address=localized("未提供地址")
            if let text=d["ProxyAutoConfigURLString"] as? String,
               var url=URLComponents(string:text),let scheme=url.scheme?.lowercased() {
                if scheme=="file" {address=localized("本地文件 · ")+(url.path as NSString).lastPathComponent}
                else if ["http","https"].contains(scheme),url.host != nil {
                    let hasQuery=url.query != nil
                    url.user=nil;url.password=nil;url.query=nil;url.fragment=nil
                    address=(url.string ?? address)+(hasQuery ? "?…":"")
                }
            }
            rows.append(ProxyRow(label:localized("PAC 脚本"),value:address))
        }
        if enabled("ProxyAutoDiscoveryEnable") {rows.append(ProxyRow(label:localized("自动发现"),value:"WPAD"))}
        for kind in ["HTTP","HTTPS","SOCKS"] where enabled(kind+"Enable") {
            guard let host=d[kind+"Proxy"] as? String,let port=d[kind+"Port"] as? NSNumber else {
                rows.append(ProxyRow(label:kind,value:localized("地址不完整")));continue
            }
            let name=String(host.split(separator:"@").last ?? "")
            let address=name.contains(":") && !name.hasPrefix("[") ? "[\(name)]":name
            rows.append(ProxyRow(label:kind,value:"\(address):\(port)"))
        }
        return rows.isEmpty ? [ProxyRow(label:localized("系统代理"),value:localized("直连"))]:rows
    }
}

let appName=Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "Terminal Proxy"
let service=SMAppService.agent(plistName:label+".plist")

private enum ShellFlag {
    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/terminal-proxy/enabled")

    static func sync() throws {
        let fm = FileManager.default
        if service.status == .enabled {
            guard !fm.fileExists(atPath:file.path) else { return }
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data().write(to:file,options:.atomic)
        } else {
            // A second status notification may arrive after the marker is gone.
            // unlink is atomic and never removes a directory.
            if unlink(file.path) != 0 && errno != ENOENT {
                throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO)
            }
        }
    }

    static func stop() throws {
        if service.status != .notRegistered { try service.unregister() }
        try sync()
    }
}

// Only the menu process holds the write end. EOF without a clean shutdown
// means we must unregister the launchd socket on behalf of a crashed UI.
private final class ShutdownGuard {
    private let process = Process()
    private let pipe = Pipe()
    func start() throws {
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--watch-menu"]
        process.standardInput = pipe
        try process.run()
    }
    func finish() {
        try? pipe.fileHandleForWriting.write(contentsOf: Data([1]))
        try? pipe.fileHandleForWriting.close()
    }
}

final class Model:ObservableObject {
    static let shared=Model()
    var panelVisible = false
    @Published var info:Snapshot?
    @Published var rows=ProxyRow.current()
    @Published var message=""
    @Published var login=SMAppService.mainApp.status == .enabled
    @Published var enabled=service.status == .enabled
    @Published var approval=false
    @Published var copied=false
    private var watcher: ShutdownGuard?
    private func watch() throws {
        guard watcher == nil else { return }
        let guardProcess = ShutdownGuard()
        try guardProcess.start()
        watcher = guardProcess
    }
    func start() {
        let defaults = UserDefaults.standard
        let wanted = defaults.object(forKey:"proxyWanted") as? Bool ??
            (enabled || !defaults.bool(forKey:"initialized"))
        defaults.set(wanted,forKey:"proxyWanted")
        if wanted { enable() } else { stop() }
    }
    private var client:NSXPCConnection?
    private func api()->BridgeControl? {
        if client==nil {
            let c=NSXPCConnection(machServiceName:label)
            c.remoteObjectInterface=NSXPCInterface(with:BridgeControl.self)
            c.interruptionHandler = { [weak self, weak c] in
                DispatchQueue.main.async {
                    guard let self, let c, self.client === c else { return }
                    self.info = nil
                    self.reconcileService()
                }
            }
            c.resume()
            client=c
        }
        return client?.remoteObjectProxyWithErrorHandler{[weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.enabled else { return }
                self.client?.invalidate();self.client=nil;self.info=nil
                self.message=localized("后台未响应，请检查登录项与扩展")
            }
        } as? BridgeControl
    }
    func reconcileService() {
        let state = service.status
        let currentEnabled = state == .enabled
        if enabled != currentEnabled {
            enabled = currentEnabled
            do {
                if enabled { try watch() }
                try ShellFlag.sync()
            } catch { message=error.localizedDescription }
        }
        let main = SMAppService.mainApp.status
        if login != (main == .enabled) {login = main == .enabled}
        let needsApproval = state == .requiresApproval || main == .requiresApproval
        if approval != needsApproval {approval = needsApproval}
        if !enabled {
            client?.invalidate()
            client=nil
            if info != nil {info=nil}
        }
    }
    func update(){
        let current=ProxyRow.current()
        if current != rows {rows=current}
        reconcileService()
        guard enabled else {return}
        api()?.snapshot { data in
            DispatchQueue.main.async {
                guard self.enabled else {return}
                let next=try? JSONDecoder().decode(Snapshot.self,from:data)
                if self.info?.source != next?.source || self.info?.warning != next?.warning {
                    self.info=next
                }
                if self.message == localized("后台未响应，请检查登录项与扩展"){self.message=""}
            }
        }
    }
    func refresh(){
        api()?.refresh { DispatchQueue.main.async {self.update()} }
    }
    func enable(){
        do {
            try watch()
            if service.status != .enabled && service.status != .requiresApproval {try service.register()}
            UserDefaults.standard.set(true,forKey:"proxyWanted")
            try ShellFlag.sync()
            message=""
        } catch {message=error.localizedDescription}
        update()
    }
    @discardableResult func stop(quitting:Bool = false) -> Bool {
        do {
            try ShellFlag.stop()
            if !quitting {UserDefaults.standard.set(false,forKey:"proxyWanted")}
            watcher?.finish()
            watcher=nil
            message=""
            update()
            return !enabled
        } catch {
            message=error.localizedDescription
            update()
            return false
        }
    }
    func startAtLogin(_ on:Bool) {
        do {
            if on {try SMAppService.mainApp.register()}else{try SMAppService.mainApp.unregister()}
            message=""
        }catch{message=error.localizedDescription}
        update()
    }
    func copyAddress(){
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(endpoint,forType:.string)
        copied=true
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5){self.copied=false}
    }
}

private let bridgeMark: NSImage = {
    let image = Bundle.main.image(forResource:"BridgeTemplate")
        ?? NSImage(systemSymbolName:"arrow.triangle.branch",accessibilityDescription:appName)!
    image.isTemplate=true
    image.size=NSSize(width:18,height:18)
    return image
}()

private struct SettingsButton: NSViewRepresentable {
    @ObservedObject var model: Model

    @MainActor final class Actions: NSObject {
        let model: Model
        init(_ model: Model) { self.model = model }
        @objc func network() {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Network-Settings.extension")!)
        }
        @objc func refresh() { model.refresh() }
        @objc func login() { model.startAtLogin(!model.login) }
        @objc func about() { Updates.shared.showAbout() }
        @objc func updates() { Updates.shared.check() }
        @objc func quit() { NSApp.terminate(nil) }
    }
    func makeCoordinator() -> Actions { Actions(model) }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.bezelStyle = .circular
        button.isBordered = true
        button.showsBorderOnlyWhileMouseInside = true
        button.toolTip = localized("设置")
        button.setAccessibilityLabel(localized("设置"))
        (button.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        button.imagePosition = .imageOnly
        let menu = NSMenu()
        let title = NSMenuItem()
        let gear = NSImage(systemSymbolName:"gearshape", accessibilityDescription:localized("设置"))
        title.image = gear?.withSymbolConfiguration(.init(pointSize: 9, weight: .regular))
        menu.addItem(title)
        func add(_ name: String, _ action: Selector, symbol: String? = nil) {
            let item = menu.addItem(withTitle:name, action:action, keyEquivalent:"")
            item.target = context.coordinator
            if let symbol {
                item.image = NSImage(systemSymbolName:symbol, accessibilityDescription:nil)
                #if compiler(>=6.4)
                if #available(macOS 27.0, *) { item.preferredImageVisibility = .visible }
                #endif
            }
        }
        add(localized("系统网络设置…"), #selector(Actions.network), symbol:"network")
        add(localized("重新加载 PAC"), #selector(Actions.refresh), symbol:"arrow.clockwise")
        menu.addItem(.separator())
        add(localized("登录时启动"), #selector(Actions.login))
        menu.addItem(.separator())
        add(String(format:localized("关于 %@…"),appName), #selector(Actions.about), symbol:"info.circle")
        add(localized("检查更新…"), #selector(Actions.updates), symbol:"arrow.down.circle")
        menu.addItem(.separator())
        add(String(format:localized("退出 %@"),appName), #selector(Actions.quit))
        menu.items.last?.keyEquivalent = "q"
        button.menu = menu
        return button
    }
    func updateNSView(_ button: NSPopUpButton, context: Context) {
        button.itemArray.first { $0.action == #selector(Actions.refresh) }?.isHidden = model.info?.source.isEmpty != false
        button.itemArray.first { $0.action == #selector(Actions.login) }?.state = model.login ? .on : .off
    }
}

private struct CopyButton: NSViewRepresentable {
    @ObservedObject var model: Model
    final class Action: NSObject {
        let model: Model
        init(_ model: Model) { self.model = model }
        @objc func copyAddress() { model.copyAddress() }
    }
    func makeCoordinator() -> Action { Action(model) }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title:"", target:context.coordinator, action:#selector(Action.copyAddress))
        button.bezelStyle = .texturedRounded
        button.isBordered = true
        button.showsBorderOnlyWhileMouseInside = true
        button.imagePosition = .imageTrailing
        button.toolTip = localized("复制本地 HTTP 代理地址")
        button.setAccessibilityLabel(localized("复制本地 HTTP 代理地址"))
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {
        button.title = model.copied ? localized("已复制") : "127.0.0.1:3128"
        button.image = NSImage(systemSymbolName:model.copied ? "checkmark":"doc.on.doc", accessibilityDescription:nil)
    }
}

struct Panel:View {
    @ObservedObject var model:Model
    var body:some View {
        VStack(alignment:.leading,spacing:8){
            HStack(spacing:8){
                Image(nsImage:bridgeMark).renderingMode(.template).foregroundStyle(.primary)
                Text(appName).font(.title3.weight(.semibold))
                Spacer()
                SettingsButton(model:model).fixedSize().scaleEffect(1.5).frame(width:30,height:30)
            }
            VStack(alignment:.leading,spacing:7){
                HStack {
                    Text("代理服务")
                    Spacer()
                    Toggle("代理服务",isOn:Binding(get:{model.enabled},set:{ on in
                        if on {model.enable()} else {model.stop()}
                    })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                Divider()
                ForEach(model.enabled ? model.rows : [],id:\.label) { row in
                    HStack(alignment:.firstTextBaseline,spacing:8){
                        Text(row.label).foregroundStyle(.secondary).fixedSize()
                        Text(row.value).font(.callout).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth:224,alignment:.trailing)
                            .frame(maxWidth:.infinity,alignment:.trailing)
                            .textSelection(.enabled).help(row.value)
                    }
                }
                if !model.enabled || model.info == nil {
                    Text(model.enabled ? localized("正在连接后台…"):localized("代理已停止。新终端不再使用本地代理。"))
                        .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                if model.enabled {
                    Divider()
                    HStack {
                        Text("本地代理").foregroundStyle(.secondary)
                        Spacer()
                        CopyButton(model:model).fixedSize()
                    }
                }
            }.padding(.horizontal,11).padding(.vertical,9)
                .background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:12))
            if let s=model.info,!s.warning.isEmpty {Text(localized(s.warning)).foregroundStyle(.orange)}
            if !model.message.isEmpty {Text(model.message).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)}
            if model.approval {
                Button("在登录项与扩展中批准后台服务…"){SMAppService.openSystemSettingsLoginItems()}.foregroundStyle(.blue)
            }
        }.padding(12).frame(width:332)
        .task { @MainActor in
            while !Task.isCancelled {
                model.update()
                do {try await Task.sleep(for:.seconds(2))} catch {return}
            }
        }
    }
}

final class Controller:NSObject,NSApplicationDelegate {
    private var status: AnyCancellable?
    private var monitor: Any?
    private var wakeObserver: AnyCancellable?
    func applicationDidFinishLaunching(_ n:Notification){
        status = Model.shared.$enabled.removeDuplicates().sink { [weak self] enabled in
            DispatchQueue.main.async {
                let button = self?.menuButton()
                button?.alphaValue = enabled ? 1 : 0.48
                button?.toolTip = appName + " · " + localized(enabled ? "代理已开启":"代理已停止")
            }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { event in
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               event.charactersIgnoringModifiers == "q" {
                NSApp.terminate(nil)
                return nil
            }
            return event
        }
        Model.shared.start()
        wakeObserver = NSWorkspace.shared.notificationCenter
            .publisher(for:NSWorkspace.didWakeNotification)
            .receive(on:DispatchQueue.main)
            .sink { _ in Model.shared.reconcileService() }
        _ = Updates.shared
    }
    private func menuButton() -> NSStatusBarButton? {
        func find(_ view: NSView) -> NSStatusBarButton? {
            if let button = view as? NSStatusBarButton { return button }
            for child in view.subviews {
                if let button = find(child) { return button }
            }
            return nil
        }
        for window in NSApp.windows {
            if let content = window.contentView, let button = find(content) {return button}
        }
        return nil
    }
    private func showPanel() {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15) {
            if !Model.shared.panelVisible { self.menuButton()?.performClick(nil) }
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        if UserDefaults.standard.bool(forKey:"proxyWanted") && service.status == .notRegistered {
            Model.shared.enable()
        }
        showPanel()
        return false
    }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if Model.shared.stop(quitting:true) { return .terminateNow }
        showPanel()
        return .terminateCancel
    }
}

private struct MenuApp: SwiftUI.App {
    @NSApplicationDelegateAdaptor(Controller.self) var controller
    var body: some Scene {
        MenuBarExtra {
            Panel(model:Model.shared).fixedSize(horizontal:false,vertical:true)
                .onAppear {Model.shared.panelVisible = true}
                .onDisappear {Model.shared.panelVisible = false}
        } label: {
            Image(nsImage:bridgeMark).renderingMode(.template).accessibilityLabel(Text(appName))
        }.menuBarExtraStyle(.window)
    }
}

@main enum App {
    @MainActor static func main(){
        let args=CommandLine.arguments
        if args.contains("--watch-menu") {
            if FileHandle.standardInput.readData(ofLength:1).isEmpty {
                do { try ShellFlag.stop() } catch { exit(1) }
            }
            return
        }
        if args.contains("--register") || args.contains("--remove") || args.contains("--status"){
            do {
                if args.contains("--remove"){
                    if SMAppService.mainApp.status == .enabled {try SMAppService.mainApp.unregister()}
                    try ShellFlag.stop()
                    UserDefaults.standard.set(false,forKey:"proxyWanted")
                    return
                }
                if args.contains("--register"){
                    UserDefaults.standard.set(true,forKey:"proxyWanted")
                    if SMAppService.mainApp.status == .notRegistered {try SMAppService.mainApp.register()}
                    UserDefaults.standard.synchronize()
                    NSWorkspace.shared.open(Bundle.main.bundleURL)
                    return
                }
                print("agent=\(service.status.rawValue) menu=\(SMAppService.mainApp.status.rawValue)")
                guard service.status == .enabled else{exit(2)}
                if args.contains("--status"){
                    let c=NSXPCConnection(machServiceName:label)
                    c.remoteObjectInterface=NSXPCInterface(with:BridgeControl.self);c.resume()
                    let gate=DispatchSemaphore(value:0)
                    let server=c.remoteObjectProxyWithErrorHandler{_ in exit(3)} as? BridgeControl
                    server?.snapshot{data in print(String(decoding:data,as:UTF8.self));gate.signal()}
                    if gate.wait(timeout:.now()+8) == .timedOut {exit(4)}
                    c.invalidate()
                }
            } catch {print(error);exit(1)}
            return
        }
        MenuApp.main()
    }
}
