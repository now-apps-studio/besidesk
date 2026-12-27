import AppKit

/// The small tree in the menu bar, with the app's menu.
final class StatusBarTree {
    private static let itemName = "tree"
    private let item: NSStatusItem
    private let view: TreeView
    let stage: Stage
    /// the tree with its outline, over the plain one while the pointer is on the icon
    private let outlined: PictureLayer
    /// golden, behind the tree while it is lit: at this size the lit flowers alone are easy to miss
    private let doneOutline: PictureLayer
    private let leans: [Int: Picture]
    private let upright: Picture
    private let motion: Motion
    var onMenuOpen: (() -> Void)?
    private var menuObserver: NSObjectProtocol?

    init(_ character: Character, appName: String, menuItems: [NSMenuItem]) throws {
        let motion = character.motion
        let bar = motion.statusbar
        let unit = 1 / bar.scale
        let padded = CGSize(width: bar.paddedSize[0] * unit, height: bar.paddedSize[1] * unit)
        self.motion = motion
        let offset = CGPoint(x: bar.treeOffset[0], y: bar.treeOffset[1])
        view = TreeView(padded: padded, origin: CGPoint(x: offset.x * unit, y: offset.y * unit))

        // the flower spots are given for the desktop tree; the small tree is the same picture, scaled
        let ratio = bar.size[0] / motion.desktop.size[0]
        let bobs = try character.cells("statusbar/bob@2x.png", offset: offset)
        stage = Stage(
            pictures: .init(
                rest: Picture(image: try character.image("statusbar/tree@2x.png")),
                bob: bobs[bobs.count - 1], // the sheet is: at rest, nodding
                lightOn: Array(try character.cells("statusbar/light_on@2x.png").prefix(motion.aiDone.onFrames)),
                lightOff: Array(try character.cells("statusbar/light_off@2x.png").prefix(motion.aiDone.offFrames))
            ),
            petals: view.petals,
            field: PetalField(
                images: [try character.image("statusbar/petal@2x.png")],
                unit: unit,
                starts: motion.desktop.flowerCenters.filter { $0[1] > motion.desktop.size[1] * 0.3 }.map {
                    CGPoint(x: $0[0] * ratio, y: $0[1] * ratio)
                },
                floor: bar.paddedSize[1] - offset.y - 3,
                drift: 5,
                sway: 1,
                fallSec: motion.petal.fallSec.statusbar,
                flipEverySec: motion.petal.flipEverySec.statusbar
            ),
            motion: motion
        )

        let hoverPath = "statusbar/hover@2x.png"
        leans = Dictionary(uniqueKeysWithValues: zip(motion.sheets[hoverPath]?.colsDx ?? [], try character.cells(hoverPath, offset: offset)))
        guard let upright = leans[0] else { throw character.unreadable(hoverPath) }
        self.upright = upright
        outlined = PictureLayer(unit: unit)
        outlined.show(upright)
        outlined.layer.opacity = 0
        doneOutline = PictureLayer(unit: unit)
        if let picture = stage.pictures.rest.outline(CGColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: 1), width: 2) { doneOutline.show(picture) }
        doneOutline.layer.opacity = 0
        view.tree.addSublayer(doneOutline.layer)
        view.tree.addSublayer(stage.tree.layer)
        view.tree.addSublayer(outlined.layer)

        // A new icon starts at the far left, where a crowded menu bar hides it behind the notch.
        // The first time, ask for a spot this far from the right edge; later the system keeps the user's own spot.
        let positionKey = "NSStatusItem Preferred Position \(Self.itemName)"
        if UserDefaults.standard.object(forKey: positionKey) == nil {
            UserDefaults.standard.set(560, forKey: positionKey)
        }
        item = NSStatusBar.system.statusItem(withLength: padded.width)
        item.autosaveName = Self.itemName
        if let button = item.button {
            view.frame = button.bounds
            view.autoresizingMask = [.width, .height]
            button.addSubview(view)
            button.setAccessibilityLabel(appName)
        }
        let menu = NSMenu()
        menuItems.forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: text("\(appName) 종료", "Quit \(appName)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        menuObserver = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: menu, queue: .main) { [weak self] _ in
            self?.onMenuOpen?()
        }
        stage.onLightChange = { [weak self] in self?.lightChanged() }
    }

    /// point: where the pointer is on the screen
    func pointerMoved(to point: NSPoint) {
        let frame = item.button?.window?.frame ?? .zero
        let hovered = frame.contains(point)
        if hovered == stage.isHovered { return }
        stage.isHovered = hovered
        if stage.isLit { return }
        if hovered { lean(away: point.x <= frame.midX ? 1 : -1) } else { straighten() }
    }

    /// the outline fades in, then the whole tree leans once and comes back
    private func lean(away: Int) {
        outlined.fade(to: 1, seconds: motion.hover.glowInSec)
        outlined.play([(upright, motion.hover.glowInSec)]) { [weak self] in
            guard let self else { return }
            self.showPlainTree(false) // or it would show behind the leaning one
            self.outlined.play(self.motion.hover.statusbarLeanFrames.compactMap { step in
                self.leans[step * away].map { ($0, self.motion.hover.frameSec) }
            }) { [weak self] in
                guard let self else { return }
                self.outlined.show(self.upright)
            }
        }
        stage.dropPetal()
    }

    private func straighten() {
        showPlainTree(true)
        outlined.show(upright)
        outlined.fade(to: 0, seconds: motion.hover.glowOutSec)
    }

    private func showPlainTree(_ visible: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.tree.layer.isHidden = !visible
        CATransaction.commit()
    }

    /// the light replaces the outline; afterwards the outline returns if the pointer is still there
    private func lightChanged() {
        doneOutline.fade(to: stage.isLit ? 1 : 0, seconds: 0.4)
        if stage.isLit { straighten() } else if stage.isHovered { outlined.fade(to: 1, seconds: motion.hover.glowInSec) }
    }
}

private final class TreeView: NSView {
    /// both have their origin at the tree's own top left corner; y grows down
    let tree = CALayer()
    let petals = CALayer()
    /// the padded picture area, centred in the button
    private let canvas = CALayer()

    init(padded: CGSize, origin: CGPoint) {
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        canvas.isGeometryFlipped = true
        canvas.anchorPoint = .zero
        canvas.bounds = CGRect(origin: .zero, size: padded)
        for part in [tree, petals] {
            part.anchorPoint = .zero
            part.position = origin
            canvas.addSublayer(part)
        }
        layer?.addSublayer(canvas)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // on a half point, so one art pixel stays one screen pixel
        canvas.position = CGPoint(x: ((bounds.width - canvas.bounds.width)).rounded() / 2,
                                  y: ((bounds.height - canvas.bounds.height)).rounded() / 2)
        CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil } // clicks belong to the button
}
