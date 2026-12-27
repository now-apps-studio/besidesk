import AppKit

/// The tree on the desktop. Two transparent windows:
/// - the tree itself, which can be dragged; it takes the mouse only while the pointer is on the picture,
///   so clicks on the see-through parts reach the windows behind
/// - a wider one in front for the petals, which never takes the mouse
final class DesktopTree {
    private static let originKey = "treeOrigin"
    /// how far around the picture (in cells) still counts as pointing at it, so gaps between branches do not flicker
    private static let hoverMargin = 2
    let stage: Stage
    private let window: NSPanel
    private let petalWindow: NSPanel
    private let glow: PictureLayer
    private let pushes: [[Int: Picture]]
    private let flowers: [CGPoint]
    private let motion: Motion
    private let shape: Shape
    private let unit: CGFloat
    /// size of the tree itself in points
    private let size: NSSize
    /// room around the tree inside its window for the glow and the pushed flowers, in points
    private let pad: CGFloat
    private var touched: Int?

    var isVisible: Bool { window.occlusionState.contains(.visible) }

    /// cellSize: points per art cell. Halves only, so a cell is a whole number of pixels on a Retina screen.
    init(_ character: Character, cellSize unit: CGFloat) throws {
        let motion = character.motion
        self.motion = motion
        self.unit = unit
        size = NSSize(width: motion.desktop.size[0] * unit, height: motion.desktop.size[1] * unit)
        flowers = motion.desktop.flowerCenters.map { CGPoint(x: $0[0], y: $0[1]) }

        let rest = Picture(image: try character.image("desktop/tree.png"))
        shape = Shape(rest.image)
        let glowPad = motion.sheets["desktop/hover_glow.png"]?.pad ?? 0
        glow = PictureLayer(unit: unit)
        glow.show(Picture(image: try character.image("desktop/hover_glow.png"), offset: CGPoint(x: glowPad, y: glowPad)))
        glow.layer.opacity = 0

        // one row per flower, one column per sideways shift
        let pushPath = "desktop/hover_push.png"
        let pushPad = motion.sheets[pushPath]?.pad ?? 0
        let shifts = motion.sheets[pushPath]?.colsDx ?? []
        let cells = try character.cells(pushPath, offset: CGPoint(x: pushPad, y: pushPad))
        guard !shifts.isEmpty, cells.count == flowers.count * shifts.count else { throw character.unreadable(pushPath) }
        pushes = flowers.indices.map { row in
            Dictionary(uniqueKeysWithValues: shifts.enumerated().map { ($1, cells[row * shifts.count + $0]) })
        }

        // windows sit on whole points
        pad = ceil(max(glowPad, pushPad) * unit)
        let side = 16 * unit // room for petals that drift past the tree
        window = Self.panel(size: NSSize(width: ceil(size.width) + pad * 2, height: ceil(size.height) + pad * 2))
        petalWindow = Self.panel(size: NSSize(width: ceil(size.width + side * 2), height: ceil(size.height)))
        petalWindow.ignoresMouseEvents = true

        let petals = Self.canvas(in: petalWindow, view: NSView(), at: CGPoint(x: side, y: 0), size: size)
        stage = Stage(
            pictures: .init(
                rest: rest,
                bob: Picture(image: try character.image("desktop/tree_bob.png")),
                lightOn: Array(try character.cells("desktop/light_on.png").prefix(motion.aiDone.onFrames)),
                lightOff: Array(try character.cells("desktop/light_off.png").prefix(motion.aiDone.offFrames))
            ),
            petals: petals,
            field: PetalField(
                images: try ["desktop/petal_a.png", "desktop/petal_b.png"].map(character.image),
                unit: unit,
                starts: flowers.filter { $0.y > motion.desktop.size[1] * 0.3 }, // the lower flowers, as in the preview
                floor: motion.desktop.size[1] - 5,
                drift: 10,
                sway: 2,
                fallSec: motion.petal.fallSec.desktop,
                flipEverySec: motion.petal.flipEverySec.desktop
            ),
            motion: motion
        )
        let view = DragView()
        let canvas = Self.canvas(in: window, view: view, at: CGPoint(x: pad, y: pad), size: size)
        canvas.addSublayer(glow.layer)
        canvas.addSublayer(stage.tree.layer)
        stage.onLightChange = { [weak self] in self?.updateGlow() }

        moveTree(to: savedOrigin() ?? defaultOrigin())
        petalWindow.setFrameOrigin(NSPoint(x: treeOrigin.x - side, y: treeOrigin.y))
        window.ignoresMouseEvents = true // until the pointer is on the picture
        window.acceptsMouseMovedEvents = true
        window.addChildWindow(petalWindow, ordered: .above) // follows the tree when it moves
        window.orderFrontRegardless()
        view.onDrop = { [weak self] in self?.saveOrigin() }
    }

    deinit {
        window.removeChildWindow(petalWindow)
        petalWindow.close()
        window.close()
    }

    /// brings the tree back when its monitor is gone; the saved spot stays for when the monitor returns
    func screensChanged() {
        moveTree(to: savedOrigin() ?? defaultOrigin())
    }

    /// point: where the pointer is on the screen
    func pointerMoved(to point: NSPoint) {
        let cell = CGPoint(x: (point.x - treeOrigin.x) / unit, y: (treeOrigin.y + size.height - point.y) / unit)
        let onPicture = shape.contains(cell)
        if window.ignoresMouseEvents == onPicture { window.ignoresMouseEvents = !onPicture }

        let hovered = shape.contains(cell, margin: Self.hoverMargin)
        if hovered != stage.isHovered {
            stage.isHovered = hovered
            updateGlow()
        }
        touch(hovered ? cell : nil)
    }

    private func updateGlow() {
        let on = stage.isHovered && !stage.isLit
        glow.fade(to: on ? 1 : 0, seconds: on ? motion.hover.glowInSec : motion.hover.glowOutSec)
    }

    /// pushes the flower under the pointer once; it can be pushed again after the pointer has left it
    private func touch(_ cell: CGPoint?) {
        func distance(_ i: Int) -> CGFloat { cell.map { hypot(flowers[i].x - $0.x, flowers[i].y - $0.y) } ?? .infinity }
        let radius = motion.desktop.flowerHitRadius
        if let touched, distance(touched) <= radius { return }
        touched = flowers.indices.filter { distance($0) <= radius }.min { distance($0) < distance($1) }
        guard let touched, let cell, !stage.isLit else { return }
        let away = cell.x <= flowers[touched].x ? 1 : -1
        stage.play(motion.hover.pushFrames.compactMap { step in
            pushes[touched][step * away].map { ($0, motion.hover.frameSec) }
        })
        if Int.random(in: 0..<3) == 0 { stage.dropPetal(from: flowers[touched]) } // now and then
    }

    /// the tree's own bottom left corner on the screen
    private var treeOrigin: NSPoint { NSPoint(x: window.frame.minX + pad, y: window.frame.minY + pad) }

    private func moveTree(to origin: NSPoint) {
        window.setFrameOrigin(NSPoint(x: origin.x - pad, y: origin.y - pad))
    }

    /// a layer the size of the tree inside a window; y grows down from the tree's top left corner
    private static func canvas(in window: NSWindow, view: NSView, at origin: CGPoint, size: NSSize) -> CALayer {
        view.layer = CALayer()
        view.wantsLayer = true
        let canvas = CALayer()
        canvas.isGeometryFlipped = true
        canvas.anchorPoint = .zero
        canvas.bounds = CGRect(origin: .zero, size: size)
        canvas.position = origin
        view.layer?.addSublayer(canvas)
        window.contentView = view
        return canvas
    }

    private static func panel(size: NSSize) -> NSPanel {
        let panel = FreePanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }

    private func saveOrigin() {
        UserDefaults.standard.set(NSStringFromPoint(treeOrigin), forKey: Self.originKey)
    }

    private func savedOrigin() -> NSPoint? {
        guard let text = UserDefaults.standard.string(forKey: Self.originKey) else { return nil }
        let origin = NSPointFromString(text)
        // enough of the tree must be on a screen to grab it again
        let grip = NSRect(origin: origin, size: size).insetBy(dx: size.width / 4, dy: size.height / 4)
        return NSScreen.screens.contains { $0.frame.intersects(grip) } ? origin : nil
    }

    /// bottom right, left of where LeafDesk starts, so the two do not overlap
    private func defaultOrigin() -> NSPoint {
        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: area.maxX - ceil(size.width) - 320, y: area.minY + 24)
    }
}

/// which art cells of a picture are drawn
private struct Shape {
    private let width: Int
    private let height: Int
    private var alpha: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        alpha = [UInt8](repeating: 0, count: width * height)
        let area = CGRect(x: 0, y: 0, width: width, height: height)
        alpha.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)?.draw(image, in: area)
        }
    }

    /// cell: x from the left, y from the top; margin: also true this many cells away from the picture
    func contains(_ cell: CGPoint, margin: Int = 0) -> Bool {
        let reach = CGFloat(margin)
        guard cell.x >= -reach, cell.y >= -reach, cell.x < CGFloat(width) + reach, cell.y < CGFloat(height) + reach else { return false }
        let column = Int(floor(cell.x)), row = Int(floor(cell.y))
        for y in max(0, row - margin)..<max(0, min(height, row + margin + 1)) {
            for x in max(0, column - margin)..<max(0, min(width, column + margin + 1)) where alpha[y * width + x] > 0 { return true }
        }
        return false
    }
}

/// AppKit keeps windows below the menu bar; the tree may go anywhere
private final class FreePanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// moves its window with the pointer
private final class DragView: NSView {
    var onDrop: (() -> Void)?
    private var grab: NSPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { grab = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        guard let grab, let window else { return }
        let mouse = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x: mouse.x - grab.x, y: mouse.y - grab.y))
    }

    override func mouseUp(with event: NSEvent) {
        grab = nil
        onDrop?()
    }
}
