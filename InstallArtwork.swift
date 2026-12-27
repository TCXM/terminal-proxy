import AppKit

// ICNS gets its own background from macOS. Keep the Composer pixels inside
// the original globe and window silhouettes so the tile is applied only once.
let root=URL(fileURLWithPath:"build")
let source=NSImage(contentsOf:root.appendingPathComponent("Composer-D1.png"))!
let masks=["01-Globe","03-Terminal"].map {
    NSImage(contentsOfFile:"ProxyBridge.icon/Assets/\($0).svg")!
}
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        let size=n*scale
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        NSGraphicsContext.current!.imageInterpolation = .high
        let r=NSRect(x:0,y:0,width:size,height:size)
        for mask in masks {mask.draw(in:r)}
        source.draw(in:r,from:.zero,operation:.sourceIn,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        let file="ProxyBridge.iconset/icon_\(n)x\(n)\(scale==2 ? "@2x":"").png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(file))
    }
}
