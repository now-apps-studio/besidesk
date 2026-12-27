import AppKit

/// The numbers that come with a character (characters/<name>/motion.json). Only the parts in use are read.
struct Motion: Decodable {
    struct Desktop: Decodable { let size: [CGFloat]; let flowerCenters: [[CGFloat]]; let flowerHitRadius: CGFloat }
    struct StatusBar: Decodable { let size: [CGFloat]; let scale: CGFloat; let paddedSize: [CGFloat]; let treeOffset: [CGFloat] }
    struct BySurface: Decodable { let desktop: Double; let statusbar: Double }
    struct Petal: Decodable {
        let idleIntervalSec: Double
        let typingIntervalSec: Double
        let intervalJitter: Double
        let fallSec: BySurface
        let flipEverySec: BySurface
    }
    struct Typing: Decodable { let bobEverySec: Double; let bobSec: Double; let stopAfterSec: Double }
    struct Hover: Decodable {
        let pushFrames: [Int]
        let frameSec: Double
        let glowInSec: Double
        let glowOutSec: Double
        let statusbarLeanFrames: [Int]
    }
    struct AIDone: Decodable {
        let onFrames: Int
        let offFrames: Int
        let holdSec: Double
        let petals: Int
        let onFrameSec: Double
        let offFrameSec: Double
    }
    struct Sheet: Decodable { let cols: Int?; let cell: [Int]?; let pad: CGFloat?; let colsDx: [Int]? }

    let desktop: Desktop
    let statusbar: StatusBar
    let petal: Petal
    let typing: Typing
    let hover: Hover
    let aiDone: AIDone
    let sheets: [String: Sheet]
}

/// One drawing of the tree. `offset`: where the tree's own top left corner is inside the image, in art pixels.
struct Picture {
    let image: CGImage
    var offset = CGPoint.zero

    /// this picture's silhouette in one colour, `width` art pixels larger on every side; goes behind the picture
    func outline(_ color: CGColor, width: Int) -> Picture? {
        let area = CGRect(x: 0, y: 0, width: image.width + width * 2, height: image.height + width * 2)
        guard let context = CGContext(data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for dx in -width...width {
            for dy in -width...width where abs(dx) + abs(dy) < width * 2 { // without the far corners, so it looks round
                context.draw(image, in: CGRect(x: width + dx, y: width + dy, width: image.width, height: image.height))
            }
        }
        context.setBlendMode(.sourceIn)
        context.setFillColor(color)
        context.fill(area)
        return context.makeImage().map { Picture(image: $0, offset: CGPoint(x: offset.x + CGFloat(width), y: offset.y + CGFloat(width))) }
    }
}

/// A character's files, used exactly as delivered.
struct Character {
    let folder: URL
    let motion: Motion

    init(folder: URL) throws {
        self.folder = folder
        motion = try JSONDecoder().decode(Motion.self, from: Data(contentsOf: folder.appendingPathComponent("motion.json")))
    }

    func image(_ path: String) throws -> CGImage {
        let url = folder.appendingPathComponent(path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw unreadable(path) }
        return image
    }

    /// the cells of a sprite sheet, left to right, then down
    func cells(_ path: String, offset: CGPoint = .zero) throws -> [Picture] {
        let sheet = try image(path)
        guard let layout = motion.sheets[path], let cols = layout.cols, let cell = layout.cell, cell.count == 2 else { throw unreadable(path) }
        return try (0..<(sheet.height / cell[1]) * cols).map { i in
            let area = CGRect(x: i % cols * cell[0], y: i / cols * cell[1], width: cell[0], height: cell[1])
            guard let image = sheet.cropping(to: area) else { throw unreadable(path) }
            return Picture(image: image, offset: offset)
        }
    }

    func unreadable(_ path: String) -> Error {
        CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: folder.appendingPathComponent(path).path])
    }
}
