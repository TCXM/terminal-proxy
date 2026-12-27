import Foundation
import CoreGraphics

// Export the existing D1 geometry as unshaded vector shapes for Icon Composer.
let dir=URL(fileURLWithPath:"ProxyBridge.icon/Assets")
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
func export(_ name:String,_ color:String,_ path:CGPath) throws {
    var transform=CGAffineTransform(a:10.24,b:0,c:0,d:-10.24,tx:0,ty:1024)
    var commands=[String]()
    let shape=path.copy(using:&transform)!
    precondition(CGRect(x:0,y:0,width:1024,height:1024).contains(shape.boundingBoxOfPath))
    shape.applyWithBlock { element in
        let e=element.pointee
        let (op,n)=[("M",1),("L",1),("Q",2),("C",3),("Z",0)][Int(e.type.rawValue)]
        commands.append(op+(0..<n).map{String(format:"%.3f %.3f",e.points[$0].x,e.points[$0].y)}.joined(separator:" "))
    }
    let svg="""
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
      <path fill="#\(color)" fill-rule="evenodd" d="\(commands.joined(separator:" "))"/>
    </svg>
    """
    try svg.write(to:dir.appendingPathComponent(name+".svg"),atomically:true,encoding:.utf8)
}
let globe=CGPath(ellipseIn:CGRect(x:23,y:22,width:70,height:70),transform:nil)
try export("01-Globe","198CEB",globe)
let rotate=CGAffineTransform(translationX:58,y:57).rotated(by:-0.24)
let circle=CGPath(ellipseIn:CGRect(x:-16.8,y:-35,width:33.6,height:70),transform:nil)
var lines=circle.copy(strokingWithWidth:1.85,lineCap:.round,lineJoin:.round,miterLimit:1,transform:rotate)
for s:CGFloat in [-1,0,1] {
    let p=CGMutablePath()
    p.move(to:CGPoint(x:-38,y:18*s))
    p.addCurve(to:CGPoint(x:38,y:18*s),control1:CGPoint(x:-15,y:11*s),control2:CGPoint(x:15,y:11*s))
    lines=lines.union(p.copy(strokingWithWidth:1.85,lineCap:.round,lineJoin:.round,miterLimit:1,transform:rotate))
}
try export("02-Coordinates","F0FBFF",lines.intersection(globe))
try export("03-Terminal","142438",CGPath(roundedRect:CGRect(x:6,y:12,width:67,height:49),cornerWidth:11,cornerHeight:11,transform:nil))
let prompt=CGMutablePath()
prompt.move(to:CGPoint(x:21.5,y:47));prompt.addLine(to:CGPoint(x:33,y:36.5));prompt.addLine(to:CGPoint(x:21.5,y:26))
prompt.move(to:CGPoint(x:40.5,y:26));prompt.addLine(to:CGPoint(x:55.5,y:26))
try export("04-Prompt","F5FCFF",prompt.copy(strokingWithWidth:4.7,lineCap:.round,lineJoin:.round,miterLimit:1).normalized(using:.winding))
