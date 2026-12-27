import AppKit
import SwiftUI
import ServiceManagement
import CFNetwork

struct ProxyRow: Equatable {
    let label:String
    let value:String
    static func current() -> [ProxyRow] {
        guard let raw=CFNetworkCopySystemProxySettings()?.takeRetainedValue() else {
            return [ProxyRow(label:"系统代理",value:"无法读取")]
        }
        let d=raw as NSDictionary
        func enabled(_ key:String)->Bool {(d[key] as? NSNumber)?.boolValue == true}
        var rows=[ProxyRow]()
        if enabled("ProxyAutoConfigEnable") {
            var address="未提供地址"
            if let text=d["ProxyAutoConfigURLString"] as? String,
               var url=URLComponents(string:text),let scheme=url.scheme?.lowercased() {
                if scheme=="file" {address="本地文件 · "+(url.path as NSString).lastPathComponent}
                else if ["http","https"].contains(scheme),url.host != nil {
                    let hasQuery=url.query != nil
                    url.user=nil;url.password=nil;url.query=nil;url.fragment=nil
                    address=(url.string ?? address)+(hasQuery ? "?…":"")
                }
            }
            rows.append(ProxyRow(label:"PAC 脚本",value:address))
        }
        if enabled("ProxyAutoDiscoveryEnable") {rows.append(ProxyRow(label:"自动发现",value:"WPAD"))}
        for kind in ["HTTP","HTTPS","SOCKS"] where enabled(kind+"Enable") {
            guard let host=d[kind+"Proxy"] as? String,let port=d[kind+"Port"] as? NSNumber else {
                rows.append(ProxyRow(label:kind,value:"地址不完整"));continue
            }
            let name=String(host.split(separator:"@").last ?? "")
            let address=name.contains(":") && !name.hasPrefix("[") ? "[\(name)]":name
            rows.append(ProxyRow(label:kind,value:"\(address):\(port)"))
        }
        return rows.isEmpty ? [ProxyRow(label:"系统代理",value:"直连")]:rows
    }
}

let appName=Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "Terminal Proxy"
let service=SMAppService.agent(plistName:label+".plist")

final class Model:ObservableObject {
    static let shared=Model()
    @Published var info:Snapshot?
    @Published var rows=ProxyRow.current()
    @Published var message=""
    @Published var login=SMAppService.mainApp.status == .enabled
    @Published var enabled=service.status == .enabled
    @Published var approval=false
    @Published var copied=false
    @Published var confirmHide=false
    private var client:NSXPCConnection?
    private func api()->BridgeControl? {
        if client==nil {
            let c=NSXPCConnection(machServiceName:label)
            c.remoteObjectInterface=NSXPCInterface(with:BridgeControl.self)
            c.resume()
            client=c
        }
        return client?.remoteObjectProxyWithErrorHandler{[weak self] _ in
            DispatchQueue.main.async {
                self?.client?.invalidate();self?.client=nil;self?.info=nil
                self?.message="后台未响应，请检查登录项与扩展"
            }
        } as? BridgeControl
    }
    func update(){
        let current=ProxyRow.current()
        if current != rows {rows=current}
        enabled=service.status == .enabled
        login=SMAppService.mainApp.status == .enabled
        approval=service.status == .requiresApproval || SMAppService.mainApp.status == .requiresApproval
        guard enabled else {info=nil;return}
        api()?.snapshot { data in
            DispatchQueue.main.async {
                self.info=try? JSONDecoder().decode(Snapshot.self,from:data)
                if self.message.hasPrefix("后台未响应"){self.message=""}
            }
        }
    }
    func refresh(){
        api()?.refresh { DispatchQueue.main.async {self.update()} }
    }
    func enable(){
        do {try service.register();message=""}catch{message=error.localizedDescription}
        update()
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

struct Panel:View {
    @ObservedObject var model:Model
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            HStack(spacing:10){
                Image(nsImage:bridgeMark).renderingMode(.template).foregroundStyle(.primary)
                Text(appName).font(.title3.weight(.semibold))
                Spacer()
                Menu {
                    Button("系统网络设置…") {
                        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Network-Settings.extension")!)
                    }
                    if model.info?.source.isEmpty == false {
                        Button("重新加载 PAC",action:model.refresh)
                    }
                    Divider()
                    Toggle("登录时显示菜单栏图标",isOn:Binding(get:{model.login},set:model.startAtLogin))
                    Button("登录项与扩展…"){SMAppService.openSystemSettingsLoginItems()}
                    Divider()
                    Button("关于 \(appName)…"){Updates.shared.showAbout()}
                    Button("检查更新…"){Updates.shared.check()}
                    Divider()
                    Button("隐藏图标"){model.confirmHide=true}
                    Button("退出界面（保留后台代理）"){NSApp.terminate(nil)}
                } label:{Image(systemName:"gearshape").font(.title3)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("设置")
            }
            VStack(alignment:.leading,spacing:9){
                ForEach(model.rows,id:\.label) { row in
                    HStack(alignment:.firstTextBaseline,spacing:12){
                        Text(row.label).foregroundStyle(.secondary).fixedSize()
                        Spacer(minLength:0)
                        Text(row.value).font(.callout).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth:224,alignment:.trailing)
                            .textSelection(.enabled).help(row.value)
                    }
                }
                if !model.enabled || model.info == nil {
                    Text(model.enabled ? "正在连接后台…":"后台代理未启用").foregroundStyle(.secondary)
                }
                Divider()
                Button(action:model.copyAddress){
                    HStack {
                        Text("本地代理").foregroundStyle(.secondary)
                        Spacer()
                        Text(model.copied ? "已复制":"127.0.0.1:3128").font(.system(.callout,design:.monospaced))
                        Image(systemName:model.copied ? "checkmark":"doc.on.doc")
                    }.contentShape(Rectangle())
                }.help("复制本地 HTTP 代理地址")
            }.padding(13).background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:12))
            if let s=model.info,!s.warning.isEmpty {Text(s.warning).foregroundStyle(.orange)}
            if !model.message.isEmpty {Text(model.message).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)}
            if model.approval {
                Button("在登录项与扩展中批准后台服务…"){SMAppService.openSystemSettingsLoginItems()}.foregroundStyle(.blue)
            } else if !model.enabled {
                Button("启用后台代理",action:model.enable).buttonStyle(.borderedProminent)
            }
        }.buttonStyle(.plain).padding(16).frame(width:364)
        .alert("隐藏菜单栏图标？",isPresented:$model.confirmHide){
            Button("隐藏"){IconState.shared.set(false)}
            Button("取消",role:.cancel){}
        } message:{Text("本次登录期间隐藏。再次打开 \(appName) 即可恢复。")}
        .task { @MainActor in
            while !Task.isCancelled {
                model.update()
                do {try await Task.sleep(for:.seconds(2))} catch {return}
            }
        }
    }
}

final class IconState:ObservableObject {
    static let shared=IconState()
    @Published private(set) var visible=true
    func set(_ on:Bool){
        DispatchQueue.main.async {if self.visible != on {self.visible=on}}
    }
}
final class Controller:NSObject,NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n:Notification){
        _ = Updates.shared
        if service.status == .notRegistered && !UserDefaults.standard.bool(forKey:"initialized") {
            Model.shared.enable()
            if service.status == .enabled {UserDefaults.standard.set(true,forKey:"initialized")}
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        IconState.shared.set(true)
        return true
    }
}

struct MenuApp:SwiftUI.App {
    @NSApplicationDelegateAdaptor(Controller.self) var controller
    @ObservedObject var icon=IconState.shared
    var body:some Scene {
        MenuBarExtra(isInserted:Binding(get:{icon.visible},set:icon.set)) {
            Panel(model:Model.shared).fixedSize(horizontal:false,vertical:true)
        } label: {
            Image(nsImage:bridgeMark).renderingMode(.template).accessibilityLabel(Text(appName))
        }.menuBarExtraStyle(.window)
    }
}

@main enum App {
    @MainActor static func main(){
        let args=CommandLine.arguments
        if args.contains("--register") || args.contains("--remove") || args.contains("--status"){
            do {
                if args.contains("--remove"){
                    if SMAppService.mainApp.status == .enabled {try SMAppService.mainApp.unregister()}
                    if service.status != .notRegistered {try service.unregister()}
                    UserDefaults.standard.set(true,forKey:"initialized")
                    return
                }
                if args.contains("--register"){
                    if service.status != .enabled {try service.register()}
                    if service.status == .enabled {
                        UserDefaults.standard.set(true,forKey:"initialized")
                        if SMAppService.mainApp.status == .notRegistered {try SMAppService.mainApp.register()}
                    }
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
