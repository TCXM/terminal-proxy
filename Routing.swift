import Foundation
import CFNetwork
import SystemConfiguration

enum Next: Equatable {
    case direct, http(String,UInt16), socks(String,UInt16)
}

final class Routing: NSObject, NSXPCListenerDelegate, BridgeControl {
    let lock = NSLock()
    var state = Snapshot()
    private let serial = DispatchQueue(label:"bridge.policy")
    private var store: SCDynamicStore?
    private var cache: (URL,String,Date)?
    private var retry = Date.distantPast
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = ["HTTPEnable":0,"HTTPSEnable":0,"SOCKSEnable":0,
            "ProxyAutoConfigEnable":0,"ProxyAutoDiscoveryEnable":0]
        c.timeoutIntervalForResource = 10
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration:c)
    }()

    func watch(){
        var ctx = SCDynamicStoreContext(version:0,info:Unmanaged.passUnretained(self).toOpaque(),retain:nil,release:nil,copyDescription:nil)
        store=SCDynamicStoreCreate(nil,label as CFString,{_,_,raw in
            if let raw {Unmanaged<Routing>.fromOpaque(raw).takeUnretainedValue().invalidate()}
        },&ctx)
        if let store {
            SCDynamicStoreSetNotificationKeys(store,["State:/Network/Global/Proxies","State:/Network/Global/IPv4",
                "State:/Network/Global/IPv6","State:/Network/Global/DNS"] as CFArray,nil)
            SCDynamicStoreSetDispatchQueue(store,serial)
        }
        serial.sync {invalidate()}
    }
    private func invalidate(){
        cache=nil;retry = .distantPast
        lock.sync {state.updated=nil;state.warning=""}
        _ = settings()
    }
    private func settings()->CFDictionary? {
        guard let raw=CFNetworkCopySystemProxySettings()?.takeRetainedValue() else{return nil}
        let d=raw as NSDictionary
        let modes=[("ProxyAutoConfigEnable","自动 PAC"),("ProxyAutoDiscoveryEnable","自动发现"),
                   ("HTTPEnable","HTTP"),("HTTPSEnable","HTTPS"),("SOCKSEnable","SOCKS")]
            .filter{(d[$0.0] as? NSNumber)?.boolValue==true}.map{$0.1}
        let host=(d["ProxyAutoConfigURLString"] as? String).flatMap{URL(string:$0)?.host}
        lock.sync {
            state.mode=modes.isEmpty ? "直连":modes.joined(separator:" · ")
            state.source=modes.contains("自动 PAC") ? (host ?? "本地脚本"):""
        }
        return raw
    }
    private final class Download {var data:Data?}
    private func pac(_ url:URL)->String? {
        let old=cache?.0==url ? cache:nil
        if let old,Date().timeIntervalSince(old.2)<300{return old.1}
        if Date()<retry {return old?.1}
        let box=Download()
        if url.isFileURL {box.data=try? Data(contentsOf:url)}
        else if ["http","https"].contains(url.scheme) {
            let gate=DispatchSemaphore(value:0)
            session.dataTask(with:url){data,response,_ in
                if (response as? HTTPURLResponse)?.statusCode==200 {box.data=data}
                gate.signal()
            }.resume()
            gate.wait()
        }
        if let data=box.data,data.count<=2097152,let text=String(data:data,encoding:.utf8),
           CFNetworkCopyProxiesForAutoConfigurationScript(text as CFString,URL(string:"https://example.com/")! as CFURL,nil)?.takeRetainedValue() != nil {
            cache=(url,text,Date())
            lock.sync {state.updated=cache?.2;state.warning=""}
            return text
        }
        retry=Date().addingTimeInterval(20)
        lock.sync {state.warning=old == nil ? "PAC 加载失败，未自动直连":"PAC 更新失败，沿用缓存"}
        return old?.1
    }
    func routes(_ url:URL, using supplied:CFDictionary?=nil)->[Next] {
        serial.sync {
            guard let raw=supplied ?? settings(),
                  let list=CFNetworkCopyProxiesForURL(url as CFURL,raw).takeRetainedValue() as? [NSDictionary] else{return []}
            for item in list {
                let kind=item[kCFProxyTypeKey] as? String
                if kind==kCFProxyTypeAutoConfigurationURL as String || kind==kCFProxyTypeAutoConfigurationJavaScript as String {
                    let text:String?
                    if let location=item[kCFProxyAutoConfigurationURLKey] as? URL {text=pac(location)}
                    else if let s=item[kCFProxyAutoConfigurationURLKey] as? String,let location=URL(string:s){text=pac(location)}
                    else{text=item[kCFProxyAutoConfigurationJavaScriptKey] as? String}
                    guard let text,let a=CFNetworkCopyProxiesForAutoConfigurationScript(text as CFString,url as CFURL,nil)?.takeRetainedValue() as? [NSDictionary] else{return []}
                    return decode(a)
                }
                if let first=decode([item]).first {return [first]}
                return []
            }
            return []
        }
    }
    private func decode(_ items:[NSDictionary])->[Next] {
        var result=[Next]()
        for d in items {
            let kind=d[kCFProxyTypeKey] as? String
            if kind==kCFProxyTypeNone as String {result.append(.direct);continue}
            guard let h=d[kCFProxyHostNameKey] as? String,let n=d[kCFProxyPortNumberKey] as? Int,
                  let p=UInt16(exactly:n),p>0 else{continue}
            if kind==kCFProxyTypeHTTP as String || kind==kCFProxyTypeHTTPS as String {result.append(.http(h,p))}
            else if kind==kCFProxyTypeSOCKS as String {result.append(.socks(h,p))}
        }
        return result
    }
    func listener(_ listener:NSXPCListener,shouldAcceptNewConnection c:NSXPCConnection)->Bool{
        guard c.effectiveUserIdentifier==getuid() else{return false}
        c.exportedInterface=NSXPCInterface(with:BridgeControl.self)
        c.exportedObject=self;c.resume();return true
    }
    func snapshot(reply:@escaping(Data)->Void){reply(lock.sync{(try? JSONEncoder().encode(state)) ?? Data()})}
    func refresh(reply:@escaping()->Void){
        serial.async {self.invalidate();reply()}
    }
}
