import Foundation
import CFNetwork

@main enum Tests {
    static func main() {
        let resolver=Routing()
        func check(_ url:String,_ settings:[String:Any],_ expected:[Next]){
            let result=resolver.routes(URL(string:url)!,using:settings as CFDictionary)
            precondition(result == expected,"\(url): \(result) != \(expected)")
            print("OK",url,result)
        }
        check("https://example.org",[:],[.direct])
        let proxy:[String:Any]=["HTTPEnable":1,"HTTPProxy":"web","HTTPPort":8000,
            "HTTPSEnable":1,"HTTPSProxy":"secure","HTTPSPort":8001,"ExceptionsList":["*.internal.test"]]
        check("http://example.org",proxy,[.http("web",8000)])
        check("https://example.org",proxy,[.http("secure",8001)])
        check("https://api.internal.test",proxy,[.direct])
        check("https://example.org",["SOCKSEnable":1,"SOCKSProxy":"sock","SOCKSPort":1080],[.socks("sock",1080)])
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".pac")
        defer {try? FileManager.default.removeItem(at:file)}
        try! "function FindProxyForURL(url,host){return 'PROXY test:1234; PROXY other:5678; DIRECT';}".write(to:file,atomically:true,encoding:.utf8)
        check("https://example.org",["ProxyAutoConfigEnable":1,"ProxyAutoConfigURLString":file.absoluteString],[.http("test",1234),.http("other",5678),.direct])
    }
}
