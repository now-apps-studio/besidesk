import AppKit

/// A layer that shows one drawing of the tree at a time, or a short run of them.
/// It sits in a parent whose origin is the tree's own top left corner and whose y grows down.
final class PictureLayer {
    let layer = CALayer()
    private let unit: CGFloat
    private var timer: Timer?

    init(unit: CGFloat) {
        self.unit = unit
        layer.anchorPoint = .zero
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
    }

    deinit { timer?.invalidate() }

    /// shows one picture and stops a run in progress
    func show(_ picture: Picture) {
        timer?.invalidate()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = picture.image
        layer.bounds = CGRect(x: 0, y: 0, width: CGFloat(picture.image.width) * unit, height: CGFloat(picture.image.height) * unit)
        layer.position = CGPoint(x: -picture.offset.x * unit, y: -picture.offset.y * unit)
        CATransaction.commit()
    }

    /// shows the pictures one after the other, then calls `done` (not when something else is shown meanwhile)
    func play(_ steps: [(Picture, Double)], then done: @escaping () -> Void) {
        guard let (picture, seconds) = steps.first else { return done() }
        show(picture)
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.play(Array(steps.dropFirst()), then: done)
        }
    }

    func fade(to opacity: Float, seconds: Double) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(seconds)
        layer.opacity = opacity
        CATransaction.commit()
    }
}

/// What the desktop tree and the menu bar tree have in common: petals, the nod while typing, the golden light.
/// When things happen together: finished AI task > pointer > typing > nothing.
final class Stage {
    struct Pictures { let rest: Picture; let bob: Picture; let lightOn: [Picture]; let lightOff: [Picture] }
    private enum Light { case off, on, waiting, turningOff }

    let tree: PictureLayer
    let pictures: Pictures
    /// where petals are drawn; same coordinates as the tree
    let petals: CALayer
    let field: PetalField
    private let motion: Motion
    private var light = Light.off
    private var lightAgain = false
    private var lastPetal = Date.distantPast

    var isHovered = false
    var isLit: Bool { light != .off }
    /// the light stays on until `release`, instead of going out by itself
    private(set) var keepsLight = false
    /// the light came on or went out
    var onLightChange: (() -> Void)?

    init(pictures: Pictures, petals: CALayer, field: PetalField, motion: Motion) {
        self.pictures = pictures
        self.petals = petals
        self.field = field
        self.motion = motion
        tree = PictureLayer(unit: field.unit)
        tree.show(pictures.rest)
    }

    func dropPetal(from spot: CGPoint? = nil) {
        lastPetal = Date()
        petals.dropPetal(in: field, from: spot)
    }

    /// a petal is due; while the pointer is on the tree, typing does not make them more frequent
    func petalIsDue(typing: Bool, idleInterval: Double) {
        if isLit && light != .waiting { return }
        if typing, isHovered, Date().timeIntervalSince(lastPetal) < idleInterval { return }
        dropPetal()
    }

    /// one small nod
    func bob() {
        if isLit || isHovered { return }
        play([(pictures.bob, motion.typing.bobSec)])
    }

    /// a run of pictures that ends with the tree at rest
    func play(_ steps: [(Picture, Double)]) {
        tree.play(steps) { [weak self] in
            guard let self else { return }
            self.tree.show(self.pictures.rest)
        }
    }

    /// the flowers light up one by one, stay lit while petals scatter, and go out one by one
    /// keepLight: do not go out before `release`
    func celebrate(keepLight: Bool = false) {
        keepsLight = keepLight
        switch light {
        case .off: break
        case .on: return // that already says "done"
        case .waiting: return scatter(over: motion.aiDone.holdSec * 0.6) // one more is done
        case .turningOff:
            lightAgain = true
            return
        }
        light = .on
        onLightChange?()
        let done = motion.aiDone
        tree.play(pictures.lightOn.map { ($0, done.onFrameSec) }) { [weak self] in
            guard let self, let lit = self.pictures.lightOn.last else { return }
            self.scatter(over: done.holdSec * 0.6)
            self.tree.play([(lit, done.holdSec)]) { [weak self] in
                guard let self else { return }
                if self.keepsLight { self.light = .waiting } else { self.goOut() }
            }
        }
    }

    /// the user has seen it: a light that waits goes out, one that is still coming on just ends as usual
    func release() {
        keepsLight = false
        if light == .waiting { goOut() }
    }

    private func goOut() {
        light = .turningOff
        tree.play(pictures.lightOff.map { ($0, motion.aiDone.offFrameSec) }) { [weak self] in
            guard let self else { return }
            self.tree.show(self.pictures.rest)
            self.light = .off
            self.onLightChange?()
            if self.lightAgain {
                self.lightAgain = false
                self.celebrate(keepLight: self.keepsLight)
            }
        }
    }

    /// drops the petals of a finished task, each from another flower
    private func scatter(over seconds: Double) {
        let spots = field.starts.shuffled().prefix(motion.aiDone.petals)
        for (i, spot) in spots.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds * Double(i) / Double(max(1, spots.count - 1))) { [weak self] in
                self?.dropPetal(from: spot)
            }
        }
    }
}
