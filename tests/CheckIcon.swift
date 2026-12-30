import AppKit

// Check rasterized alpha in the packaged icons, not just PNG dimensions.
for path in CommandLine.arguments.dropFirst() {
    let rep = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath:path)))!
    let size = rep.pixelsWide
    precondition(size == rep.pixelsHigh && rep.hasAlpha)
    func alpha(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x:x, y:y)!.alphaComponent }
    let last = size-1
    for x in [0,last] {
        for y in [0,last] {
            precondition(alpha(x,y)==0, "Opaque corner in \(path)")
            precondition(alpha(x==0 ? 1 : last-1, y==0 ? 1 : last-1)<0.75, "Incomplete clipping")
        }
        precondition(alpha(x,size/2)>0.95 && alpha(size/2,x)>0.95)
    }
    precondition(alpha(size/2,size/2) == 1)
    let curve = (0..<size/2).first { alpha($0,0)>0.5 }!
    precondition(curve >= size/12 && curve<=size/5, "Wrong radius")
}
