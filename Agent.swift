import Foundation
import CFNetwork
import Darwin

let routing=Routing()
let delimiter=Data("\r\n\r\n".utf8)
func sendBytes(_ fd:Int32,_ bytes:Data)->Bool {
    bytes.withUnsafeBytes {send_all(fd,$0.baseAddress,$0.count)==0}
}
func writeText(_ fd:Int32,_ value:String)->Bool {sendBytes(fd,Data(value.utf8))}
func readBytes(_ fd:Int32,_ count:Int)->[UInt8]? {
    var a=[UInt8](repeating:0,count:count)
    return recv(fd,&a,count,MSG_WAITALL)==count ? a:nil
}
func header(_ fd:Int32)->(String,Data)? {
    var packet=Data(), buf=[UInt8](repeating:0,count:8192)
    while packet.count<65536 {
        let n=recv(fd,&buf,8192,0)
        guard n>0 else{return nil}
        let offset=max(0,packet.count-3)
        packet.append(contentsOf:buf.prefix(n))
        if let split=packet.range(of:delimiter,in:offset..<packet.count) {
            guard let h=String(data:packet[..<split.lowerBound],encoding:.utf8) else{return nil}
            return (h,Data(packet[split.upperBound...]))
        }
    }
    return nil
}
func socks(_ fd:Int32,_ host:String,_ port:UInt16)->Bool {
    let name=Array(host.utf8)
    guard name.count<256,sendBytes(fd,Data([5,1,0])),readBytes(fd,2)==[5,0] else{return false}
    var request=Data([5,1,0,3,UInt8(name.count)])
    request.append(contentsOf:name);request.append(UInt8(port>>8));request.append(UInt8(port&255))
    guard sendBytes(fd,request),let response=readBytes(fd,4),response[0]==5,response[1]==0 else{return false}
    let length:Int
    switch response[3] {
    case 1:length=4
    case 4:length=16
    case 3:guard let n=readBytes(fd,1)?.first else{return false};length=Int(n)
    default:return false
    }
    return readBytes(fd,length+2) != nil
}
func serve(_ fd:Int32)->Bool {
    guard let (h,left)=header(fd) else{return false}
    var lines=h.components(separatedBy:"\r\n")
    let start=lines.removeFirst().split(separator:" ")
    guard start.count==3,["HTTP/1.0","HTTP/1.1"].contains(start[2]),!h.contains("\0") else{return false}
    let tunnel=start[0]=="CONNECT"
    guard let url=URL(string:(tunnel ? "https://":"")+start[1]),
          url.scheme==(tunnel ? "https":"http"),url.user==nil,url.password==nil,
          let authority=url.host,!authority.isEmpty,!authority.contains("%"),
          let port=UInt16(exactly:url.port ?? (tunnel ? 443:80)),port>0 else{return false}
    let host=authority.trimmingCharacters(in:CharacterSet(charactersIn:"[]"))
    let target="\(authority):\(port)"
    let path=url.path(percentEncoded:true)
    let origin=(path.isEmpty ? "/":path)+(url.query(percentEncoded:true).map{"?"+$0} ?? "")
    var fields=[String]()
    var length:Int?
    if !tunnel {
        for line in lines {
            guard let i=line.firstIndex(of:":"),!line.contains("\n"),!line.contains("\r") else{return false}
            let key=line[..<i].lowercased()
            guard !key.isEmpty,!key.contains(where:{$0.isWhitespace}) else{return false}
            if ["host","proxy-authorization","proxy-connection","connection","keep-alive"].contains(key){continue}
            if key=="transfer-encoding" {return false}
            if key=="content-length" {
                guard length==nil,let n=Int(line[line.index(after:i)...].trimmingCharacters(in:.whitespaces)),n>=0 else{return false}
                length=n
            }
            fields.append(line)
        }
        guard left.count<=length ?? 0 else{return false}
    }
    for route in routing.routes(url) {
        let upstream:Int32, viaHTTP:Bool
        switch route {
        case .direct:upstream=dial_peer(host,port);viaHTTP=false
        case .http(let h,let p):upstream=dial_peer(h,p);viaHTTP=true
        case .socks(let h,let p):upstream=dial_peer(h,p);viaHTTP=false
        }
        guard upstream>=0 else{continue}
        defer{close(upstream)}
        if case .socks=route,!socks(upstream,host,port){continue}
        var extra=Data()
        if tunnel && viaHTTP {
            guard writeText(upstream,"CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n\r\n"),
                  let (reply,bytes)=header(upstream),reply.split(separator:" ").dropFirst().first=="200" else{continue}
            extra=bytes
        }
        routing.lock.sync {
            if route == .direct {routing.state.direct+=1}else{routing.state.proxy+=1}
        }
        if tunnel {
            guard writeText(fd,"HTTP/1.1 200 Connection Established\r\n\r\n"),
                  sendBytes(fd,extra),sendBytes(upstream,left) else{return true}
            relay_pair(fd,upstream,1)
        } else {
            let requestTarget=viaHTTP ? "http://\(target)\(origin)":origin
            let output=["\(start[0]) \(requestTarget) HTTP/1.1","Host: "+(port==80 ? authority:target),"Connection: close"]+fields
            guard writeText(upstream,output.joined(separator:"\r\n")+"\r\n\r\n"),sendBytes(upstream,left) else{return false}
            var remaining=(length ?? 0)-left.count
            if remaining>0 && fields.contains(where:{$0.lowercased().hasPrefix("expect:")}) {
                _=writeText(fd,"HTTP/1.1 100 Continue\r\n\r\n")
            }
            while remaining>0 {
                guard let piece=readBytes(fd,min(remaining,16384)),sendBytes(upstream,Data(piece)) else{return false}
                remaining-=piece.count
            }
            relay_pair(fd,upstream,0)
        }
        return true
    }
    return false
}

@main enum Agent {
    static func main(){
        if CommandLine.arguments.contains("--check") {
            for v in CommandLine.arguments.dropFirst(2) {
                if let url=URL(string:v){print(v,routing.routes(url))}
            }
            return
        }
        signal(SIGPIPE,SIG_IGN)
        let fd=activated_fd()
        guard fd>=0 else{exit(78)}
        routing.watch()
        let rpc=NSXPCListener(machServiceName:label)
        rpc.delegate=routing;rpc.resume()
        let source=DispatchSource.makeReadSource(fileDescriptor:fd,queue:.main)
        let limit=DispatchSemaphore(value:96)
        source.setEventHandler {
            while true {
                let client=accept(fd,nil,nil)
                if client<0 {break}
                guard limit.wait(timeout:.now()) == .success else{close(client);continue}
                DispatchQueue.global(qos:.userInitiated).async {
                    _=setup_fd(client)
                    routing.lock.sync {routing.state.active+=1}
                    if !serve(client) {
                        routing.lock.sync {routing.state.failed+=1}
                        _=writeText(client,"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                    }
                    close(client)
                    routing.lock.sync {routing.state.active-=1}
                    limit.signal()
                }
            }
        }
        source.resume()
        withExtendedLifetime((source,rpc)){dispatchMain()}
    }
}
