import AppKit

// The same 9 by 9 mark is used in the sidebar and the app icon.
let rows=[252,254,198,198,254,252,192,192,192]
func render(_ size:Int, _ path:String) throws {
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx=NSGraphicsContext(bitmapImageRep:bitmap)!.cgContext
    let scale=CGFloat(size)/1024
    ctx.scaleBy(x:scale,y:scale)
    let tile=CGPath(roundedRect:CGRect(x:100,y:100,width:824,height:824),cornerWidth:185,cornerHeight:185,transform:nil)
    ctx.addPath(tile)
    ctx.setShadow(offset:CGSize(width:0,height:-12),blur:20,color:CGColor(gray:0,alpha:0.32))
    ctx.setFillColor(CGColor(gray:0.045,alpha:1))
    ctx.fillPath()
    ctx.setShadow(offset:.zero,blur:0,color:nil)
    ctx.addPath(tile)
    ctx.setStrokeColor(CGColor(gray:0.32,alpha:1))
    ctx.setLineWidth(6)
    ctx.strokePath()
    ctx.setShouldAntialias(false)
    ctx.setFillColor(CGColor(gray:1,alpha:1))
    for (y,bits) in rows.enumerated() {
        for x in 0..<9 where bits & (1 << (8-x)) != 0 {
            ctx.fill(CGRect(x:224+x*64,y:736-y*64,width:64,height:64))
        }
    }
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
}
try render(1024,"Artwork/Pixel.png")
for n in [16,32,128,256,512] {
    for k in 1...2 {
        try render(n*k,"build/Pixel.iconset/icon_\(n)x\(n)"+(k==2 ? "@2x":"")+".png")
    }
}
