import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
}
func gradient(_ rect: CGRect, _ colors: [Int]) {
    NSGradient(colors: colors.map(color))!.draw(in: rect, angle: -90)
}
func render(_ name: String, _ w: Int, _ h: Int, _ body: (CGContext) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.current = ctx
    body(ctx.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using:.png, properties:[:])!.write(to:URL(fileURLWithPath:name+".png"))
}
for s in [1,2] {
    let suffix = s == 1 ? "" : "@2x"
    render("Default"+suffix,320*s,480*s) { c in
        c.scaleBy(x:CGFloat(s),y:CGFloat(s))
        color(0xc5ccd4).setFill()
        NSRect(x:0,y:0,width:320,height:480).fill()
        color(0xcbd2d8).setFill()
        for x in stride(from:0,to:320,by:7) { NSRect(x:x,y:0,width:4,height:416).fill() }
        gradient(CGRect(x:0,y:416,width:320,height:44),[0xb1c0d2,0x8399b5,0x6d87a8,0x577293])
        color(0x2c425d).setFill()
        NSRect(x:0,y:416,width:320,height:1).fill()
    }
}

// SpringBoard draws this Cydia app without the App Store icon mask.
// Keep the master full bleed, and apply the same radius as the 57pt setup icon.
let master = NSImage(contentsOfFile: CommandLine.arguments[1])!
for (name, side) in [("DockIcon", 57), ("DockIcon@2x", 114),
                     ("DockIcon-Small", 29), ("DockIcon-Small@2x", 58)] {
    render(name,side,side) { c in
        let bounds = NSRect(x:0,y:0,width:side,height:side)
        let radius = CGFloat(side)*10/57
        c.clear(bounds)
        c.setShouldAntialias(true)
        c.interpolationQuality = .high
        c.addPath(CGPath(roundedRect:bounds,cornerWidth:radius,cornerHeight:radius,transform:nil))
        c.clip()
        master.draw(in:bounds)
    }
}
