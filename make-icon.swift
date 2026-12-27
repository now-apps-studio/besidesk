// Makes the app icon: a character's own picture, unchanged, on a plain light tile.
//   swift make-icon.swift characters/cherry/desktop/tree.png AppIcon.icns
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil),
      let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fatalError("usage: make-icon.swift picture.png AppIcon.icns") }

let side = 1024
let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Apple's icon grid: an 824 point tile in the middle of 1024
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
context.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
context.setFillColor(CGColor(srgbRed: 0.93, green: 0.95, blue: 0.96, alpha: 1)) // the light background of the previews
context.fillPath()
// whole multiples keep the pixels square
let scale = min(700 / picture.width, 700 / picture.height)
let size = CGSize(width: picture.width * scale, height: picture.height * scale)
context.interpolationQuality = .none
context.draw(picture, in: CGRect(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2, width: size.width, height: size.height))
let large = context.makeImage()!

let set = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = points * factor
        let small = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                              space: large.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        small.interpolationQuality = .high
        small.draw(large, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let name = "icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"
        try NSBitmapImageRep(cgImage: small.makeImage()!).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", args[2]]
try tool.run()
tool.waitUntilExit()
if tool.terminationStatus != 0 { fatalError("iconutil failed") }
