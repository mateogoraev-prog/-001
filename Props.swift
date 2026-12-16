import SceneKit
import UIKit

enum Cat {
    static let wall = 1
    static let prop = 2
    static let player = 4
}

extension SCNVector3 {
    static func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 {
        return SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z)
    }
    static func - (a: SCNVector3, b: SCNVector3) -> SCNVector3 {
        return SCNVector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }
    static func * (a: SCNVector3, s: Float) -> SCNVector3 {
        return SCNVector3(a.x * s, a.y * s, a.z * s)
    }
    var len: Float { return (x * x + y * y + z * z).squareRoot() }
}

/// Ящик, который можно увеличивать, уменьшать и носить.
/// Масса растёт как куб масштаба: ×2 по размеру = ×8 по массе.
final class PropNode: SCNNode {
    static let levels: [CGFloat] = [0.4, 0.7, 1.0, 1.5, 2.0]

    let baseSize: CGFloat
    let baseMass: CGFloat
    private(set) var level = 2
    private let mat = SCNMaterial()

    var held = false {
        didSet { applyMasks() }
    }

    var factor: CGFloat { return PropNode.levels[level] }
    var size: CGFloat { return baseSize * factor }
    var mass: CGFloat { return baseMass * factor * factor * factor }

    init(baseSize: CGFloat, baseMass: CGFloat, color: UIColor) {
        self.baseSize = baseSize
        self.baseMass = baseMass
        super.init()
        mat.diffuse.contents = color
        mat.specular.contents = UIColor(white: 0.2, alpha: 1)
        mat.lightingModel = .blinn
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func rebuild() {
        let s = size
        let box = SCNBox(width: s, height: s, length: s, chamferRadius: s * 0.05)
        box.materials = [mat]
        geometry = box
        let body = SCNPhysicsBody(type: .dynamic, shape: SCNPhysicsShape(geometry: box, options: nil))
        body.mass = mass
        body.friction = 0.9
        body.restitution = 0.05
        body.damping = 0.15
        body.angularDamping = 0.5
        body.angularVelocityFactor = SCNVector3(0, 1, 0)   // ящик не опрокидывается
        body.categoryBitMask = Cat.prop
        physicsBody = body
        applyMasks()
    }

    private func applyMasks() {
        guard let b = physicsBody else { return }
        if held {
            b.isAffectedByGravity = false
            b.collisionBitMask = Cat.wall | Cat.prop
        } else {
            b.isAffectedByGravity = true
            b.collisionBitMask = Cat.wall | Cat.prop | Cat.player
        }
    }

    /// Меняет размер, сохраняя нижнюю грань на месте.
    func setLevel(_ newLevel: Int) {
        let clamped = max(0, min(PropNode.levels.count - 1, newLevel))
        if clamped == level { return }
        var tr = presentation.transform
        let bottom = tr.m42 - Float(size) / 2
        level = clamped
        rebuild()
        tr.m42 = bottom + Float(size) / 2 + 0.01
        transform = tr
        physicsBody?.resetTransform()
    }
}

/// Нажимная плита: срабатывает, когда суммарная масса на ней в заданном диапазоне.
final class Plate {
    let node: SCNNode
    let x: Float
    let z: Float
    let halfW: Float
    let halfD: Float
    let minMass: Float
    let maxMass: Float
    let door: Int
    let onSuccess: () -> Void
    var triggered = false
    var current: Float = 0

    init(node: SCNNode, x: Float, z: Float, halfW: Float, halfD: Float,
         minMass: Float, maxMass: Float, door: Int, onSuccess: @escaping () -> Void) {
        self.node = node
        self.x = x
        self.z = z
        self.halfW = halfW
        self.halfD = halfD
        self.minMass = minMass
        self.maxMass = maxMass
        self.door = door
        self.onSuccess = onSuccess
    }

    var material: SCNMaterial? { return node.geometry?.firstMaterial }
}
