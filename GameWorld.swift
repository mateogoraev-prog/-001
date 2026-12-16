import SceneKit
import UIKit

/// Весь игровой мир: комнаты, игрок, физика, головоломки, сценарий.
final class GameWorld: NSObject, SCNSceneRendererDelegate {

    // MARK: - События для интерфейса (вызываются на главном потоке)
    var onHint: ((String) -> Void)?
    var onPlateInfo: ((String?) -> Void)?
    var onToolsUnlocked: (() -> Void)?
    var onDemoEnd: (() -> Void)?
    var onFlash: ((Bool) -> Void)?
    var onToast: ((String) -> Void)?
    var moveProvider: () -> CGVector = { return .zero }

    /// +1 — увеличивать, -1 — уменьшать.
    var scaleDirection = 1

    // MARK: - Сцена
    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let playerNode = SCNNode()
    private let yawNode = SCNNode()
    private let pitchNode = SCNNode()

    // MARK: - Размеры комнат
    private let W: Float = 8
    private let H: Float = 3.2
    private let L: Float = 12
    private let roomCount = 6
    private let maxGrabMass: CGFloat = 30

    // MARK: - Состояние
    private var playerScale: Float = 1
    private var yaw: Float = 0
    private var pitch: Float = 0
    private var lookTarget: (yaw: Float, pitch: Float)?
    private var controlsLocked = false
    private var hasDevice = false
    private var deviceNode: SCNNode?
    private var heldProp: PropNode?
    private var props: [PropNode] = []
    private var plates: [Plate] = []
    private var doors = [SCNNode?](repeating: nil, count: 6)
    private var doorLamps = [SCNMaterial?](repeating: nil, count: 6)
    private var lights: [SCNLight] = []
    private let ambient = SCNLight()
    private var lastTime: TimeInterval = 0
    private var currentRoom = -1
    private var horrorDone = false
    private var endDone = false
    private var lastPlateText: String?

    private var wantJump = false
    private var wantFire = false
    private var wantGrab = false
    private var wantSelf = false

    // Текстуры
    private let floorImg: UIImage
    private let wallImg: UIImage
    private let ceilImg: UIImage
    private let doorImg: UIImage

    // MARK: - Инициализация
    override init() {
        floorImg = GameWorld.tile(UIColor(white: 0.16, alpha: 1), UIColor(white: 0.28, alpha: 1))
        wallImg = GameWorld.tile(UIColor(red: 0.22, green: 0.24, blue: 0.27, alpha: 1), UIColor(white: 0.34, alpha: 1))
        ceilImg = GameWorld.tile(UIColor(white: 0.12, alpha: 1), UIColor(white: 0.2, alpha: 1))
        doorImg = GameWorld.tile(UIColor(red: 0.45, green: 0.12, blue: 0.1, alpha: 1), UIColor(white: 0.6, alpha: 1))
        super.init()

        scene.background.contents = UIColor.black
        scene.fogColor = UIColor.black
        scene.fogStartDistance = 6
        scene.fogEndDistance = 28
        scene.fogDensityExponent = 1
        scene.physicsWorld.gravity = SCNVector3(0, -9.8, 0)

        ambient.type = .ambient
        ambient.color = UIColor(white: 0.5, alpha: 1)
        ambient.intensity = 70
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        setupPlayer()
        for i in 0..<roomCount { buildRoom(i) }
    }

    // MARK: - Старт сценария
    func begin() {
        Sound.shared.start()
        Dialogue.shared.glitch = 0
        main { self.onHint?("Подойди к светящемуся предмету") }
        after(1.0) {
            Dialogue.shared.say("Доброе утро, Лёва. Не бойся, ты в безопасности. Я Мира. Я здесь, чтобы тебе помогать.")
        }
        after(8.0) {
            if !self.hasDevice {
                Dialogue.shared.say("Видишь светящийся предмет на постаменте? Подойди и возьми его.")
            }
        }
    }

    // MARK: - Ввод от интерфейса
    func addLook(_ dx: CGFloat, _ dy: CGFloat) {
        if controlsLocked { return }
        yaw -= Float(dx) * 0.006
        pitch -= Float(dy) * 0.005
        pitch = max(-1.35, min(1.35, pitch))
    }

    func requestJump() { wantJump = true }
    func requestFire() { wantFire = true }
    func requestGrab() { wantGrab = true }
    func requestSelf() { wantSelf = true }

    // MARK: - Игрок
    private func setupPlayer() {
        playerNode.position = SCNVector3(0, 0.87, -1.2)
        playerNode.physicsBody = makePlayerBody(playerScale)
        yawNode.position = SCNVector3(0, 0.7, 0)
        playerNode.addChildNode(yawNode)
        yawNode.addChildNode(pitchNode)
        let cam = SCNCamera()
        cam.fieldOfView = 75
        cam.zNear = 0.02
        cam.zFar = 60
        cameraNode.camera = cam
        pitchNode.addChildNode(cameraNode)
        scene.rootNode.addChildNode(playerNode)
    }

    private func makePlayerBody(_ s: Float) -> SCNPhysicsBody {
        let cap = SCNCapsule(capRadius: CGFloat(0.3 * s), height: CGFloat(1.7 * s))
        let body = SCNPhysicsBody(type: .dynamic, shape: SCNPhysicsShape(geometry: cap, options: nil))
        body.mass = CGFloat(max(0.5, 8 * s * s * s))
        body.friction = 0
        body.restitution = 0
        body.damping = 0
        body.angularVelocityFactor = SCNVector3(0, 0, 0)
        body.allowsResting = false
        body.categoryBitMask = Cat.player
        body.collisionBitMask = Cat.wall | Cat.prop
        return body
    }

    private func setPlayerScale(_ s: Float) {
        let p = playerNode.presentation.position
        let feet = p.y - 0.85 * playerScale
        playerScale = s
        playerNode.physicsBody = makePlayerBody(s)
        playerNode.position = SCNVector3(p.x, feet + 0.85 * s + 0.02, p.z)
        playerNode.physicsBody?.resetTransform()
        yawNode.position = SCNVector3(0, 0.7 * s, 0)
    }

    // MARK: - Построение комнат
    private static func tile(_ base: UIColor, _ line: UIColor) -> UIImage {
        let s: CGFloat = 128
        return UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { ctx in
            base.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
            line.setStroke()
            let p = UIBezierPath(rect: CGRect(x: 3, y: 3, width: s - 6, height: s - 6))
            p.lineWidth = 3
            p.stroke()
            UIColor(white: 0, alpha: 0.14).setFill()
            for k in 0..<30 {
                let x = CGFloat((k * 47) % 118) + 5
                let y = CGFloat((k * 71) % 118) + 5
                ctx.fill(CGRect(x: x, y: y, width: 3, height: 3))
            }
        }
    }

    private func makeMat(_ img: UIImage, _ rx: Float, _ ry: Float) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = img
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .repeat
        m.diffuse.contentsTransform = SCNMatrix4MakeScale(rx, ry, 1)
        m.specular.contents = UIColor(white: 0.12, alpha: 1)
        m.lightingModel = .blinn
        return m
    }

    @discardableResult
    private func addBox(_ x: Float, _ y: Float, _ z: Float,
                        _ w: Float, _ h: Float, _ d: Float,
                        _ material: SCNMaterial,
                        type: SCNPhysicsBodyType = .static) -> SCNNode {
        let box = SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: 0)
        box.materials = [material]
        let n = SCNNode(geometry: box)
        n.position = SCNVector3(x, y, z)
        let body = SCNPhysicsBody(type: type, shape: SCNPhysicsShape(geometry: box, options: nil))
        body.categoryBitMask = Cat.wall
        body.collisionBitMask = Cat.prop | Cat.player
        body.friction = 0.6
        n.physicsBody = body
        scene.rootNode.addChildNode(n)
        return n
    }

    private func addVisual(_ geometry: SCNGeometry, _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
        let n = SCNNode(geometry: geometry)
        n.position = SCNVector3(x, y, z)
        scene.rootNode.addChildNode(n)
        return n
    }

    private func solid(_ color: UIColor, emission: UIColor? = nil) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = color
        m.lightingModel = .blinn
        if let e = emission { m.emission.contents = e }
        return m
    }

    private func buildRoom(_ i: Int) {
        let z0 = -L * Float(i)
        let cz = z0 - L / 2
        let endZ = z0 - L
        let isLast = (i == roomCount - 1)

        // пол, потолок, стены
        addBox(0, -0.2, cz, W + 0.8, 0.4, L + 0.04, makeMat(floorImg, 4, 6))
        addBox(0, H + 0.2, cz, W + 0.8, 0.4, L + 0.04, makeMat(ceilImg, 4, 6))
        addBox(-W / 2 - 0.2, H / 2, cz, 0.4, H, L + 0.04, makeMat(wallImg, 6, 1.6))
        addBox(W / 2 + 0.2, H / 2, cz, 0.4, H, L + 0.04, makeMat(wallImg, 6, 1.6))
        if i == 0 {
            addBox(0, H / 2, z0 + 0.2, W + 0.8, H, 0.4, makeMat(wallImg, 4, 1.6))
        }

        // торцевая стена с проёмом
        if isLast {
            addBox(0, H / 2, endZ, W + 0.8, H, 0.4, makeMat(wallImg, 4, 1.6))
        } else {
            addBox(-2.5, H / 2, endZ, 3, H, 0.4, makeMat(wallImg, 2, 1.6))
            addBox(2.5, H / 2, endZ, 3, H, 0.4, makeMat(wallImg, 2, 1.6))
            addBox(0, 2.8, endZ, 2, 0.8, 0.4, makeMat(wallImg, 1, 0.5))
            let door = addBox(0, 1.2, endZ, 2.02, 2.4, 0.3, makeMat(doorImg, 1, 1), type: .kinematic)
            doors[i] = door
            let lamp = solid(UIColor(red: 0.3, green: 0, blue: 0, alpha: 1),
                             emission: UIColor(red: 1, green: 0.1, blue: 0.05, alpha: 1))
            let strip = SCNBox(width: 1.4, height: 0.08, length: 0.05, chamferRadius: 0)
            strip.materials = [lamp]
            _ = addVisual(strip, 0, 2.62, endZ + 0.22)
            doorLamps[i] = lamp
        }

        // свет
        let light = SCNLight()
        light.type = .omni
        light.color = UIColor(red: 1.0, green: 0.92, blue: 0.8, alpha: 1)
        light.intensity = 650
        light.attenuationStartDistance = 3
        light.attenuationEndDistance = 16
        let lightNode = SCNNode()
        lightNode.light = light
        lightNode.position = SCNVector3(0, H - 0.3, cz)
        scene.rootNode.addChildNode(lightNode)
        lights.append(light)

        let fixture = SCNBox(width: 1.4, height: 0.06, length: 0.4, chamferRadius: 0)
        fixture.materials = [solid(UIColor.white, emission: UIColor(white: 0.9, alpha: 1))]
        _ = addVisual(fixture, 0, H - 0.04, cz)

        // труба вдоль потолка
        let pipe = SCNCylinder(radius: 0.12, height: CGFloat(L))
        pipe.materials = [solid(UIColor(white: 0.3, alpha: 1))]
        let pipeNode = addVisual(pipe, 3.3, H - 0.25, cz)
        pipeNode.eulerAngles.x = Float.pi / 2

        // камеры наблюдения
        for sx: Float in [-1, 1] {
            addSurveillanceCamera(x: sx * 3.7, y: H - 0.35, z: z0 - 0.9)
        }

        buildRoomContents(i, z0: z0)
    }

    private func addSurveillanceCamera(x: Float, y: Float, z: Float) {
        let body = SCNBox(width: 0.22, height: 0.22, length: 0.36, chamferRadius: 0.02)
        body.materials = [solid(UIColor(white: 0.25, alpha: 1))]
        let node = SCNNode(geometry: body)
        node.position = SCNVector3(x, y, z)
        let lens = SCNSphere(radius: 0.05)
        lens.materials = [solid(UIColor(red: 0.3, green: 0, blue: 0, alpha: 1),
                                emission: UIColor(red: 1, green: 0.1, blue: 0.1, alpha: 1))]
        let lensNode = SCNNode(geometry: lens)
        lensNode.position = SCNVector3(0, 0, -0.18)
        node.addChildNode(lensNode)
        let look = SCNLookAtConstraint(target: playerNode)
        look.isGimbalLockEnabled = true
        node.constraints = [look]
        scene.rootNode.addChildNode(node)
    }

    private func addProp(size: CGFloat, mass: CGFloat, color: UIColor, x: Float, z: Float) {
        let p = PropNode(baseSize: size, baseMass: mass, color: color)
        p.position = SCNVector3(x, Float(size) / 2 + 0.02, z)
        scene.rootNode.addChildNode(p)
        props.append(p)
    }

    private func addPlate(x: Float, z: Float, w: Float, d: Float,
                          minMass: Float, maxMass: Float, door: Int,
                          onSuccess: @escaping () -> Void) {
        let box = SCNBox(width: CGFloat(w), height: 0.04, length: CGFloat(d), chamferRadius: 0)
        box.materials = [solid(UIColor(white: 0.2, alpha: 1), emission: UIColor(red: 0.5, green: 0.05, blue: 0.05, alpha: 1))]
        let n = addVisual(box, x, 0.02, z)
        plates.append(Plate(node: n, x: x, z: z, halfW: w / 2, halfD: d / 2,
                            minMass: minMass, maxMass: maxMass, door: door, onSuccess: onSuccess))
    }

    private func buildRoomContents(_ i: Int, z0: Float) {
        switch i {
        case 0:
            // постамент с Масштабатором
            let ped = SCNCylinder(radius: 0.35, height: 0.9)
            ped.materials = [solid(UIColor(white: 0.3, alpha: 1))]
            let pedNode = addVisual(ped, 0, 0.45, z0 - 7)
            pedNode.physicsBody = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: ped, options: nil))
            pedNode.physicsBody?.categoryBitMask = Cat.wall
            let dev = SCNBox(width: 0.3, height: 0.3, length: 0.3, chamferRadius: 0.04)
            dev.materials = [solid(UIColor(red: 0, green: 0.4, blue: 0.5, alpha: 1),
                                   emission: UIColor(red: 0.1, green: 0.9, blue: 1, alpha: 1))]
            let devNode = addVisual(dev, 0, 1.3, z0 - 7)
            devNode.runAction(SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 4)))
            let glow = SCNLight()
            glow.type = .omni
            glow.color = UIColor(red: 0.2, green: 0.9, blue: 1, alpha: 1)
            glow.intensity = 300
            glow.attenuationEndDistance = 5
            devNode.light = glow
            deviceNode = devNode
            // кресло, в котором очнулся Лёва
            let seat = SCNBox(width: 0.7, height: 0.1, length: 0.7, chamferRadius: 0)
            seat.materials = [solid(UIColor(white: 0.35, alpha: 1))]
            _ = addVisual(seat, 0, 0.5, z0 - 0.5)
            let back = SCNBox(width: 0.7, height: 0.8, length: 0.1, chamferRadius: 0)
            back.materials = [solid(UIColor(white: 0.35, alpha: 1))]
            _ = addVisual(back, 0, 0.95, z0 - 0.15)

        case 1:
            addPlate(x: 0, z: z0 - 8.5, w: 2, d: 2, minMass: 10, maxMass: 999, door: 1) {
                Dialogue.shared.say("Умница, Лёва. Мой умный мальчик.")
            }
            addProp(size: 0.8, mass: 6, color: UIColor(red: 0.85, green: 0.5, blue: 0.15, alpha: 1), x: -2, z: z0 - 3)

        case 2:
            // перегородка с лазом: проход только для уменьшенного Лёвы
            let wallMat = makeMat(wallImg, 4, 1.6)
            addBox(-2.25, H / 2, z0 - 6.5, 3.5, H, 0.4, wallMat)
            addBox(2.25, H / 2, z0 - 6.5, 3.5, H, 0.4, wallMat)
            addBox(0, 0.7 + (H - 0.7) / 2, z0 - 6.5, 1, H - 0.7, 0.4, wallMat)
            let grate = SCNBox(width: 1.0, height: 0.05, length: 0.05, chamferRadius: 0)
            grate.materials = [solid(UIColor(red: 0.3, green: 0.3, blue: 0, alpha: 1),
                                     emission: UIColor(red: 0.9, green: 0.8, blue: 0.1, alpha: 1))]
            _ = addVisual(grate, 0, 0.74, z0 - 6.28)
            addPlate(x: 0, z: z0 - 9, w: 1.6, d: 1.6, minMass: 0.3, maxMass: 999, door: 2) {
                Dialogue.shared.say("Ты такой маленький... и такой храбрый.")
            }

        case 3:
            addPlate(x: 0, z: z0 - 9, w: 2.4, d: 2.4, minMass: 15, maxMass: 40, door: 3) {
                Dialogue.shared.glitch = 0.35
                Dialogue.shared.say("Ты быстрый. Быстрее остальных. Остальных? Каких остальных?", mood: .broken)
            }
            addProp(size: 0.8, mass: 6, color: UIColor(red: 0.85, green: 0.5, blue: 0.15, alpha: 1), x: -2.5, z: z0 - 3)
            addProp(size: 0.8, mass: 6, color: UIColor(red: 0.2, green: 0.6, blue: 0.85, alpha: 1), x: 2.5, z: z0 - 3.5)

        case 4:
            addProp(size: 0.7, mass: 5, color: UIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1), x: -3, z: z0 - 8)
            addProp(size: 0.6, mass: 4, color: UIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1), x: 3, z: z0 - 9)

        default:
            break
        }
    }

    // MARK: - Помощники
    private func main(_ f: @escaping () -> Void) {
        DispatchQueue.main.async(execute: f)
    }

    private func after(_ seconds: Double, _ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: f)
    }

    private func toast(_ text: String) {
        main { self.onToast?(text) }
    }

    private func fadeLight(_ light: SCNLight, to target: CGFloat, over d: TimeInterval) {
        let start = light.intensity
        scene.rootNode.runAction(SCNAction.customAction(duration: d) { _, t in
            let k = d > 0 ? t / CGFloat(d) : 1
            light.intensity = start + (target - start) * k
        })
    }

    private func openDoor(_ index: Int) {
        guard index >= 0, index < doors.count, let door = doors[index] else { return }
        door.runAction(SCNAction.moveBy(x: 0, y: 2.5, z: 0, duration: 1.4))
        doorLamps[index]?.emission.contents = UIColor(red: 0.1, green: 1, blue: 0.2, alpha: 1)
        Sound.shared.play(.creak)
    }

    private func prop(for node: SCNNode) -> PropNode? {
        var n: SCNNode? = node
        while let c = n {
            if let p = c as? PropNode { return p }
            n = c.parent
        }
        return nil
    }

    private func cameraRay(_ length: Float) -> (SCNVector3, SCNVector3) {
        let cam = cameraNode.presentation
        let from = cam.worldPosition
        let to = from + cam.worldFront * length
        return (from, to)
    }

    // MARK: - Цикл обновления
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt = lastTime == 0 ? 1.0 / 60.0 : min(1.0 / 20.0, time - lastTime)
        lastTime = time

        processRequests()
        updateLook(Float(dt))
        movePlayer()
        updateHeld()
        updatePlates()
        updateDevicePickup()
        updateRoom()
    }

    private func processRequests() {
        if wantFire { wantFire = false; doFire() }
        if wantGrab { wantGrab = false; doGrab() }
        if wantSelf { wantSelf = false; doSelf() }
    }

    private func updateLook(_ dt: Float) {
        if let t = lookTarget {
            let dy = atan2f(sinf(t.yaw - yaw), cosf(t.yaw - yaw))
            let k = min(1, 3 * dt)
            yaw += dy * k
            pitch += (t.pitch - pitch) * k
        }
        yawNode.eulerAngles.y = yaw
        pitchNode.eulerAngles.x = pitch
    }

    private func isGrounded() -> Bool {
        let p = playerNode.presentation.position
        let reach = 0.85 * playerScale + 0.12
        let hits = scene.rootNode.hitTestWithSegment(from: p,
                                                     to: SCNVector3(p.x, p.y - reach, p.z),
                                                     options: nil)
        return !hits.isEmpty
    }

    private func movePlayer() {
        guard let body = playerNode.physicsBody else { return }
        var vx: Float = 0
        var vz: Float = 0
        if !controlsLocked {
            let m = moveProvider()
            let fwd = Float(-m.dy)
            let rgt = Float(m.dx)
            let speed: Float = 3.4 * max(0.75, playerScale)
            let sy = sinf(yaw)
            let cy = cosf(yaw)
            // вперёд = (-sin, 0, -cos), вправо = (cos, 0, -sin)
            vx = (rgt * cy - fwd * sy) * speed
            vz = (-rgt * sy - fwd * cy) * speed
        }
        var vy = body.velocity.y
        if wantJump {
            wantJump = false
            if !controlsLocked && isGrounded() { vy = 4.6 * max(0.7, playerScale) }
        }
        body.velocity = SCNVector3(vx, vy, vz)
    }

    private func updateHeld() {
        guard let p = heldProp else { return }
        if p.mass > maxGrabMass {
            release(p)
            toast("Слишком тяжело!")
            return
        }
        let cam = cameraNode.presentation
        let dist = Float(max(1.3, p.size * 0.5 + 1.0))
        let target = cam.worldPosition + cam.worldFront * dist
        let d = target - p.presentation.position
        let dl = d.len
        if dl > 3.5 { release(p); return }
        let maxSpeed = Float(max(3, 12 - p.mass * 0.3))
        let speed = min(dl * 9, maxSpeed)
        if dl > 0.001 {
            p.physicsBody?.velocity = d * (speed / dl)
        }
        p.physicsBody?.angularVelocity = SCNVector4Zero
    }

    // MARK: - Действия Масштабатора
    private func doFire() {
        guard hasDevice, !controlsLocked else { return }
        let (from, to) = cameraRay(12)
        let hits = scene.rootNode.hitTestWithSegment(from: from, to: to, options: nil)
        guard let hit = hits.first, let p = prop(for: hit.node) else {
            main { self.onFlash?(false) }
            return
        }
        let before = p.level
        p.setLevel(before + scaleDirection)
        if p.level != before {
            Sound.shared.play(.chime)
            main { self.onFlash?(true) }
            if p === heldProp && p.mass > maxGrabMass {
                release(p)
                toast("Слишком тяжело!")
            }
        } else {
            toast(scaleDirection > 0 ? "Больше нельзя" : "Меньше нельзя")
            main { self.onFlash?(false) }
        }
    }

    private func doGrab() {
        guard hasDevice, !controlsLocked else { return }
        if let p = heldProp {
            release(p)
            return
        }
        let (from, to) = cameraRay(4)
        let hits = scene.rootNode.hitTestWithSegment(from: from, to: to, options: nil)
        guard let hit = hits.first, let p = prop(for: hit.node) else { return }
        if p.mass > maxGrabMass {
            toast("Слишком тяжело!")
            Sound.shared.play(.thud)
            return
        }
        p.held = true
        heldProp = p
    }

    private func release(_ p: PropNode) {
        p.held = false
        if let v = p.physicsBody?.velocity {
            p.physicsBody?.velocity = v * 0.4
        }
        if heldProp === p { heldProp = nil }
    }

    private func doSelf() {
        guard hasDevice, !controlsLocked else { return }
        if playerScale < 1 {
            let p = playerNode.presentation.position
            let feet = p.y - 0.85 * playerScale
            let head = feet + 1.7 + 0.05
            let hits = scene.rootNode.hitTestWithSegment(from: p, to: SCNVector3(p.x, head, p.z), options: nil)
            if !hits.isEmpty {
                toast("Недостаточно места, чтобы вернуться")
                return
            }
            setPlayerScale(1)
        } else {
            setPlayerScale(0.4)
        }
        Sound.shared.play(.chime)
    }

    // MARK: - Плиты и двери
    private func updatePlates() {
        let pp = playerNode.presentation.position
        let feet = pp.y - 0.85 * playerScale
        let playerMass = max(0.3, 8 * playerScale * playerScale * playerScale)

        var info: String?
        var bestDist: Float = 7

        for plate in plates {
            var total: Float = 0
            if abs(pp.x - plate.x) < plate.halfW && abs(pp.z - plate.z) < plate.halfD && abs(feet - 0.04) < 0.35 {
                total += playerMass
            }
            for p in props {
                let q = p.presentation.position
                let bottom = q.y - Float(p.size) / 2
                if abs(q.x - plate.x) < plate.halfW && abs(q.z - plate.z) < plate.halfD && abs(bottom - 0.04) < 0.35 {
                    total += Float(p.mass)
                }
            }
            plate.current = total

            let ok = total >= plate.minMass && total <= plate.maxMass
            if ok && !plate.triggered {
                plate.triggered = true
                openDoor(plate.door)
                Sound.shared.play(.chime)
                main { plate.onSuccess() }
            }

            let color: UIColor
            if plate.triggered {
                color = UIColor(red: 0.1, green: 0.9, blue: 0.2, alpha: 1)
            } else if total > plate.maxMass {
                color = UIColor(red: 1, green: 0.1, blue: 0.1, alpha: 1)
            } else if total > 0 {
                color = UIColor(red: 1, green: 0.8, blue: 0.1, alpha: 1)
            } else {
                color = UIColor(red: 0.5, green: 0.05, blue: 0.05, alpha: 1)
            }
            plate.material?.emission.contents = color

            if !plate.triggered {
                let dx = pp.x - plate.x
                let dz = pp.z - plate.z
                let dist = (dx * dx + dz * dz).squareRoot()
                if dist < bestDist {
                    bestDist = dist
                    let need: String
                    if plate.maxMass >= 900 {
                        need = String(format: "нужно от %.0f", plate.minMass)
                    } else {
                        need = String(format: "нужно %.0f–%.0f", plate.minMass, plate.maxMass)
                    }
                    info = String(format: "Вес на плите: %.1f • ", total) + need
                }
            }
        }

        if info != lastPlateText {
            lastPlateText = info
            let text = info
            main { self.onPlateInfo?(text) }
        }
    }

    private func updateDevicePickup() {
        guard !hasDevice, let dev = deviceNode else { return }
        let p = playerNode.presentation.position
        let q = dev.position
        let dx = p.x - q.x
        let dz = p.z - q.z
        if (dx * dx + dz * dz).squareRoot() < 1.4 {
            hasDevice = true
            dev.removeFromParentNode()
            deviceNode = nil
            Sound.shared.play(.chime)
            openDoor(0)
            main { self.onToolsUnlocked?() }
            Dialogue.shared.say("Вот твой Масштабатор. Он делает предметы больше и меньше. Попробуй в следующей комнате.")
            main { self.onHint?("Идите в открытую дверь") }
        }
    }

    // MARK: - Комнаты и сценарий
    private func updateRoom() {
        let z = playerNode.presentation.position.z
        let room = max(0, min(roomCount - 1, Int(floorf(-z / L))))
        if room != currentRoom {
            currentRoom = room
            enterRoom(room)
        }
        if room == 4 && !horrorDone && z < -L * 4 - 4 {
            horrorDone = true
            playHorror()
        }
        if room == 5 && !endDone && z < -L * 5 - 4 {
            endDone = true
            finish()
        }
    }

    private func enterRoom(_ room: Int) {
        switch room {
        case 1:
            main { self.onHint?("Плита тяжёлая. Возьми ящик и сделай его побольше") }
            Dialogue.shared.say("Эта плита требует веса. Возьми ящик кнопкой «Взять» и увеличь его лучом.")
        case 2:
            main { self.onHint?("Пролезь в лаз: нажми «Себя»") }
            Dialogue.shared.say("Иногда нужно стать совсем маленьким. Нажми кнопку «Себя».")
        case 3:
            main { self.onHint?("Нужен вес от 15 до 40: не больше и не меньше") }
            Dialogue.shared.say("Здесь важен баланс. Не слишком много. Не слишком мало.")
        case 4:
            main { self.onHint?("") }
            Dialogue.shared.glitch = 0.5
        case 5:
            main { self.onHint?("") }
        default:
            break
        }
    }

    private func bloodTextImage(_ text: String) -> UIImage {
        let size = CGSize(width: 1536, height: 384)
        let red = UIColor(red: 0.75, green: 0.02, blue: 0.02, alpha: 1)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 100, weight: .black),
                .foregroundColor: red,
                .paragraphStyle: para
            ]
            (text as NSString).draw(in: CGRect(x: 0, y: 90, width: size.width, height: 170), withAttributes: attrs)
            red.setFill()
            for k in 0..<14 {
                let x = CGFloat(120 + k * 100 + (k * 37) % 40)
                let h = CGFloat(30 + (k * 53) % 110)
                ctx.fill(CGRect(x: x, y: 250, width: 8, height: h))
            }
        }
    }

    private func playHorror() {
        controlsLocked = true
        if let p = heldProp { release(p) }
        lookTarget = (yaw: 0, pitch: 0.05)
        Sound.shared.play(.thud)

        for l in lights { fadeLight(l, to: 0, over: 1.2) }
        fadeLight(ambient, to: 4, over: 1.2)

        // надпись на дальней стене
        let px = max(-2, min(2, playerNode.presentation.position.x))
        let plane = SCNPlane(width: 6, height: 1.5)
        let m = SCNMaterial()
        m.diffuse.contents = bloodTextImage("ОНА НЕ ВЫПУСКАЕТ")
        m.lightingModel = .constant
        m.isDoubleSided = true
        plane.materials = [m]
        let textNode = SCNNode(geometry: plane)
        textNode.position = SCNVector3(px, 1.7, -L * 5 + 0.25)
        textNode.opacity = 0
        scene.rootNode.addChildNode(textNode)

        after(1.4) {
            textNode.runAction(SCNAction.fadeIn(duration: 1.0))
            Sound.shared.play(.creak)
        }
        after(1.8) {
            Dialogue.shared.say("Она не выпускает...", mood: .whisper, speaker: nil)
        }
        after(5.6) {
            Sound.shared.play(.thud)
            textNode.runAction(SCNAction.sequence([SCNAction.fadeOut(duration: 0.6), SCNAction.removeFromParentNode()]))
            for l in self.lights { self.fadeLight(l, to: 650, over: 0.5) }
            self.fadeLight(self.ambient, to: 70, over: 0.5)
        }
        after(6.4) {
            Dialogue.shared.say("Ой! А что ты там увидел? Это просто старые записи. Не обращай внимания, мой хороший.")
        }
        after(11.5) {
            self.controlsLocked = false
            self.lookTarget = nil
            self.openDoor(4)
            self.main { self.onHint?("Идите дальше") }
        }
    }

    private func finish() {
        Dialogue.shared.glitch = 0.7
        Dialogue.shared.say("Лёва? Не уходи далеко. Мне... мне нужно, чтобы ты был рядом.", mood: .broken)
        after(6.5) {
            self.main { self.onDemoEnd?() }
        }
    }
}
