import AppKit

func mark(_ id:Int,_ side:Int)->NSBitmapImageRep {
    let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:b)
    let c=NSGraphicsContext.current!.cgContext
    c.scaleBy(x:CGFloat(side)/18,y:CGFloat(side)/18)
    c.setLineCap(.round);c.setLineJoin(.round)
    func stroke(_ pts:[CGFloat],_ w:CGFloat=1.65){
        c.setLineWidth(w);c.move(to:.init(x:pts[0],y:pts[1]))
        for k in stride(from:2,to:pts.count,by:2){c.addLine(to:.init(x:pts[k],y:pts[k+1]))}
        c.strokePath()
    }
    func dot(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat){c.fillEllipse(in:CGRect(x:x-r,y:y-r,width:2*r,height:2*r))}
    func frame(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat,_ weight:CGFloat){
        c.setLineWidth(weight);c.addPath(CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil));c.strokePath()
    }
    switch id {
    case 0:
        c.setLineWidth(1.4)
        c.strokeEllipse(in:CGRect(x:5.8,y:5.2,width:11.4,height:11.4))
        c.strokeEllipse(in:CGRect(x:9,y:5.2,width:5,height:11.4))
        stroke([6,11,17,11],1.3)
        c.setBlendMode(.clear);c.fill(CGRect(x:0,y:0,width:13.5,height:11.7));c.setBlendMode(.normal)
        frame(0.9,1.6,10.9,8.5,1.9,1.5)
        stroke([3.5,7.5,5.4,5.8,3.5,4.1],1.35);stroke([7,4.1,9,4.1],1.35)
    case 1:
        stroke([1.5,13.4,6.1,9,1.5,4.6],2)
        stroke([8.3,4.6,11.2,4.6],1.85)
        c.setLineWidth(1.85);c.move(to:CGPoint(x:11.2,y:4.6));c.addCurve(to:CGPoint(x:14.6,y:11.6),control1:CGPoint(x:15.2,y:4.6),control2:CGPoint(x:12,y:10.7));c.strokePath()
        dot(14.8,12.7,2.5)
    case 2:
        stroke([1.4,13.2,5.8,9,1.4,4.8],2)
        stroke([8,4.8,14,4.8],1.8)
        for r:CGFloat in [3.2,6.5] {
            c.setLineWidth(1.65);c.addArc(center:CGPoint(x:11.9,y:8),radius:r,startAngle:0.83,endAngle:2.31,clockwise:false);c.strokePath()
        }
        dot(11.9,8,1.02)
    case 3:
        frame(1,2.5,16,13,3,1.65)
        stroke([4.2,11.7,7,9,4.2,6.3],1.6);stroke([9.5,6.3,12,6.3],1.5)
        dot(12.9,6.3,1.45)
    case 4:
        stroke([1.5,13.3,5.9,9,1.5,4.7],2)
        for y:CGFloat in [5.1,12.9]{
            c.setLineWidth(1.75);c.move(to:CGPoint(x:8.7,y:9));c.addCurve(to:CGPoint(x:15,y:y),control1:CGPoint(x:12,y:9),control2:CGPoint(x:11.3,y:y));c.strokePath()
            dot(15,y,2.05)
        }
    default:
        c.setLineWidth(1.55);c.strokeEllipse(in:CGRect(x:1,y:1,width:16,height:16))
        stroke([5.1,11.7,8,9,5.1,6.3],1.6);stroke([9.6,6.3,12.7,6.3],1.6)
    }
    NSGraphicsContext.restoreGraphicsState()
    return b
}
if CommandLine.arguments.contains("--install-a") {
    for scale in [1,2] {
        let file="build/BridgeTemplate\(scale==2 ? "@2x":"").png"
        try mark(0,18*scale).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:file))
    }
    exit(0)
}
let canvas=NSImage(size:NSSize(width:600,height:352))
canvas.lockFocus()
func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat,_ white:CGFloat){
    NSColor(white:white,alpha:1).setFill()
    NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r).fill()
}
rect(0,0,600,352,0,0.93)
for i in 0...5 {
    let x=CGFloat(i%3)*196+104,y=CGFloat(1-i/3)*172+8
    rect(x-92,y,184,164,15,0.99)
    func draw(_ size:CGFloat,_ mid:CGFloat,_ base:CGFloat,_ white:CGFloat){
        let rep=mark(i,Int(size*2))
        let c=NSGraphicsContext.current!.cgContext
        c.saveGState()
        let box=CGRect(x:mid-size/2,y:base,width:size,height:size)
        c.clip(to:box,mask:rep.cgImage!);c.setFillColor(gray:white,alpha:1);c.fill(box);c.restoreGState()
    }
    draw(56,x,y+98,0.17)
    let label=["A  终端与地球","B  接入节点","C  无线终端","D  终端窗口","E  分流","F  圆形终端"][i] as NSString
    let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:14,weight:.medium),.foregroundColor:NSColor(white:0.18,alpha:1)]
    label.draw(at:.init(x:x-label.size(withAttributes:attrs).width/2,y:y+66),withAttributes:attrs)
    for j in 0...1 {
        let mid=x+CGFloat(j*2-1)*40
        rect(mid-37,y+14,74,34,9,j==0 ? 0.90:0.16)
        draw(18,mid,y+22,j==0 ? 0.12:0.96)
    }
}
canvas.unlockFocus()
try NSBitmapImageRep(data:canvas.tiffRepresentation!)!.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Menu-Studies.png"))
