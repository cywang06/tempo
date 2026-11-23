// A distinct diagnostic icon drawn from scratch. The production Flow T asset is untouched.
import AppKit
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let sizes = [("icon_16x16",16),("icon_16x16@2x",32),("icon_32x32",32),("icon_32x32@2x",64),
             ("icon_128x128",128),("icon_128x128@2x",256),("icon_256x256",256),("icon_256x256@2x",512),
             ("icon_512x512",512),("icon_512x512@2x",1024)]
for (name,size) in sizes {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let side = CGFloat(size)
    NSColor(calibratedRed: 0.13, green: 0.23, blue: 0.25, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: side*0.06,y: side*0.06,width: side*0.88,height: side*0.88),
                 xRadius: side*0.18,yRadius: side*0.18).fill()
    let text: NSString = "QA"
    let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: side*0.40,weight:.bold),
                                                    .foregroundColor: NSColor(calibratedRed:0.78,green:0.92,blue:0.68,alpha:1)]
    let measured = text.size(withAttributes: attributes)
    text.draw(at: NSPoint(x:(side-measured.width)/2,y:(side-measured.height)/2),withAttributes:attributes)
    image.unlockFocus()
    let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using:.png,properties:[:])!
    try png.write(to: root.appendingPathComponent(name+".png"))
}
