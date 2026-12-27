import AppKit

/// One place where petals fall (the desktop or the menu bar). All lengths are in art pixels, y grows down.
struct PetalField {
    let images: [CGImage]
    /// points per art pixel
    let unit: CGFloat
    /// where a petal may let go
    let starts: [CGPoint]
    /// how far down a petal goes
    let floor: CGFloat
    /// how far sideways a petal may end up
    let drift: CGFloat
    /// size of the side-to-side sway
    let sway: CGFloat
    let fallSec: Double
    let flipEverySec: Double
}

extension CALayer {
    /// a layer that shows pixel art without smoothing
    static func pixelArt(_ image: CGImage, unit: CGFloat) -> CALayer {
        let layer = CALayer()
        layer.contents = image
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
        layer.bounds = CGRect(x: 0, y: 0, width: CGFloat(image.width) * unit, height: CGFloat(image.height) * unit)
        return layer
    }

    /// Drops one petal, from `spot` or from any of the field's starts. The whole fall is handed to the system at once, so the app itself sleeps meanwhile.
    func dropPetal(in field: PetalField, from spot: CGPoint? = nil) {
        guard let image = field.images.randomElement(), let start = spot ?? field.starts.randomElement() else { return }
        let petal = CALayer.pixelArt(image, unit: field.unit)
        petal.opacity = 0 // invisible before the first and after the last step

        // whole art pixels at a low rate: looks like the rest of the pixel art and redraws less
        let stepsPerSec = 10.0
        let steps = Int((field.fallSec * stepsPerSec).rounded())
        let drift = CGFloat.random(in: -field.drift...field.drift)
        var positions: [CGPoint] = []
        var flips: [CGFloat] = []
        var opacities: [Float] = []
        for step in 0..<steps {
            let t = Double(step) / Double(steps - 1)
            let sec = Double(step) / stepsPerSec
            let x = start.x + drift * t + field.sway * sin(.pi * sec / field.flipEverySec)
            let y = start.y + (field.floor - start.y) * t
            positions.append(CGPoint(x: x.rounded() * field.unit, y: y.rounded() * field.unit))
            flips.append(Int(sec / field.flipEverySec) % 2 == 0 ? 1 : -1)
            opacities.append(Float(min(1, (t + 0.05) / 0.12, (1.05 - t) / 0.15)))
        }

        let times = (0...steps).map { NSNumber(value: Double($0) / Double(steps)) }
        func track(_ keyPath: String, _ values: [Any]) -> CAAnimation {
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.calculationMode = .discrete // needs one more time than values
            animation.values = values
            animation.keyTimes = times
            return animation
        }
        let fall = CAAnimationGroup()
        fall.animations = [track("position", positions), track("transform.scale.x", flips), track("opacity", opacities)]
        fall.duration = field.fallSec
        let rate = Float(stepsPerSec)
        fall.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate * 2, preferred: rate)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { petal.removeFromSuperlayer() }
        addSublayer(petal)
        petal.add(fall, forKey: "fall")
        CATransaction.commit()
    }
}
