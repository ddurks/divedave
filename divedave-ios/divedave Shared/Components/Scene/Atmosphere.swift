import SpriteKit

struct AtmosphereLayer {
    enum Kind {
        case randomFrameSprite(spritesheet: String, frameWidth: CGFloat, frameHeight: CGFloat)
        case animatedSprite(spritesheet: String, frameWidth: CGFloat, frameHeight: CGFloat,
                            animationName: String, frameIndices: [Int], timePerFrame: TimeInterval)
        case staticSprite(imageName: String)
    }

    enum Motion {
        case stationary
        case driftRight(minSpeed: CGFloat, maxSpeed: CGFloat)
        case driftLeft(minSpeed: CGFloat, maxSpeed: CGFloat)
    }

    let name: String
    let kind: Kind
    let motion: Motion
    let countRange: ClosedRange<Int>
    let altitudes: ClosedRange<CGFloat>
    let xPadding: CGFloat
    let zPosition: CGFloat
    let scaleRange: ClosedRange<CGFloat>
    let animationStartDelayRange: ClosedRange<TimeInterval>
    let randomRotation: Bool
    // 0 = static relative to camera (deepest distance), 1 = full world-space.
    let parallaxFactor: CGFloat
    let maxCount: Int
}

private final class AtmosphereEntity {
    let node: SKNode
    let layerIndex: Int
    let halfWidth: CGFloat
    var altitude: CGFloat

    init(node: SKNode, layerIndex: Int, halfWidth: CGFloat, altitude: CGFloat) {
        self.node = node
        self.layerIndex = layerIndex
        self.halfWidth = halfWidth
        self.altitude = altitude
    }
}

// Mirrors divedave-web Atmosphere. Every item keeps one altitude and moves past
// the camera at its layer's parallax rate: it sits mid-screen when the camera is
// level with it, and can only enter or leave by crossing a screen edge. Don't
// wrap items inside a world-Y band instead: the parallax carries them across the
// band's edges, which are often on screen, and they blink out in plain view.
@MainActor
final class Atmosphere {
    private static let startColor = SKColor(red: 0.74, green: 0.84, blue: 1.0, alpha: 1.0)
    // Mirror web's sky gradient (MIDDLE_COLOR 0x7da8e8 → END_COLOR 0x201f4b) so
    // both builds fade through the same blues into deep indigo.
    private static let middleColor = SKColor(red: 125.0/255.0, green: 168.0/255.0, blue: 232.0/255.0, alpha: 1.0)
    private static let endColor = SKColor(red: 32.0/255.0, green: 31.0/255.0, blue: 75.0/255.0, alpha: 1.0)
    private static let onScreenSegment: CGFloat = 1000
    // Clears half of the largest cloud (256 × 1.5 / 2) plus the camera shake.
    private static let offscreenMargin: CGFloat = 210

    private weak var scene: SKScene?
    private let startY: CGFloat
    private let middleY: CGFloat
    private let endY: CGFloat

    private var layers: [AtmosphereLayer] = []
    private var entitiesByLayer: [[AtmosphereEntity]] = []

    init(scene: SKScene, cameraRange: ClosedRange<CGFloat>, startY: CGFloat, middleY: CGFloat, endY: CGFloat) {
        self.scene = scene
        self.middleY = middleY
        self.endY = endY
        self.startY = startY

        self.layers = Atmosphere.defaultLayers(cameraRange: cameraRange, middleY: middleY, endY: endY)
        self.entitiesByLayer = Array(repeating: [], count: layers.count)

        for (idx, layer) in layers.enumerated() {
            spawn(layer: layer, layerIndex: idx)
        }
    }

    private static func defaultLayers(cameraRange: ClosedRange<CGFloat>, middleY: CGFloat, endY: CGFloat) -> [AtmosphereLayer] {
        // A layer's altitudes, cut down to those the camera can ever bring on screen.
        var layers: [AtmosphereLayer] = []
        func add(_ lower: CGFloat, _ upper: CGFloat, parallax: CGFloat, _ build: (ClosedRange<CGFloat>) -> AtmosphereLayer) {
            let reach = (GameState.shared.metrics.height / 2 + offscreenMargin) / parallax
            let low = max(lower, cameraRange.lowerBound - reach)
            let high = min(upper, cameraRange.upperBound + reach)
            guard low < high else { return }
            layers.append(build(low...high))
        }

        add(endY, .infinity, parallax: Game.starParallax) { range in
            AtmosphereLayer(
                name: "stars",
                kind: .animatedSprite(spritesheet: "star-spritesheet",
                                      frameWidth: 128, frameHeight: 128,
                                      animationName: "sparkle",
                                      frameIndices: [0, 0, 0, 0, 0, 1, 2, 3],
                                      timePerFrame: 0.25),
                motion: .stationary,
                countRange: Game.minStars...Game.maxStars,
                altitudes: range,
                xPadding: 0,
                zPosition: 1,
                scaleRange: 1.0...1.0,
                animationStartDelayRange: 0.0...0.75,
                randomRotation: true,
                parallaxFactor: Game.starParallax,
                maxCount: 600
            )
        }

        add(-.infinity, middleY, parallax: Game.cloudParallax) { range in
            AtmosphereLayer(
                name: "clouds",
                kind: .randomFrameSprite(spritesheet: "clouds", frameWidth: 256, frameHeight: 256),
                motion: .driftRight(minSpeed: Game.cloudMinSpeed, maxSpeed: Game.cloudMaxSpeed),
                countRange: Game.minClouds...Game.maxClouds,
                altitudes: range,
                xPadding: 256,
                zPosition: 0,
                scaleRange: 0.75...1.5,
                animationStartDelayRange: 0.0...0.0,
                randomRotation: false,
                parallaxFactor: Game.cloudParallax,
                maxCount: 200
            )
        }

        add(-.infinity, middleY, parallax: Game.birdParallax) { range in
            AtmosphereLayer(
                name: "birds",
                kind: .animatedSprite(spritesheet: "bird",
                                      frameWidth: 128, frameHeight: 128,
                                      animationName: "fly",
                                      frameIndices: [0, 0, 0, 0, 1, 2, 3, 4, 3, 2, 1],
                                      timePerFrame: 0.083),
                motion: .driftLeft(minSpeed: Game.birdMinSpeed, maxSpeed: Game.birdMaxSpeed),
                countRange: Game.minBirds...Game.maxBirds,
                altitudes: range,
                xPadding: 128,
                zPosition: 0,
                scaleRange: 1.0...1.0,
                animationStartDelayRange: 0.0...0.75,
                randomRotation: false,
                parallaxFactor: Game.birdParallax,
                maxCount: 80
            )
        }

        add(middleY, endY, parallax: Game.planeParallax) { range in
            AtmosphereLayer(
                name: "planes",
                kind: .staticSprite(imageName: "plane"),
                motion: .driftLeft(minSpeed: Game.birdMinSpeed, maxSpeed: Game.birdMaxSpeed),
                countRange: Game.minBirds...Game.maxBirds,
                altitudes: range,
                xPadding: 128,
                zPosition: 1,
                scaleRange: 1.0...1.0,
                animationStartDelayRange: 0.0...0.0,
                randomRotation: false,
                parallaxFactor: Game.planeParallax,
                maxCount: 80
            )
        }

        add(endY, .infinity, parallax: Game.ufoParallax) { range in
            AtmosphereLayer(
                name: "ufos",
                kind: .staticSprite(imageName: "ufo"),
                motion: .driftLeft(minSpeed: Game.birdMinSpeed, maxSpeed: Game.birdMaxSpeed),
                countRange: Game.minBirds...Game.maxBirds,
                altitudes: range,
                xPadding: 128,
                zPosition: 2,
                scaleRange: 1.0...1.0,
                animationStartDelayRange: 0.0...0.0,
                randomRotation: false,
                parallaxFactor: Game.ufoParallax,
                maxCount: 80
            )
        }

        return layers
    }

    private func spawn(layer: AtmosphereLayer, layerIndex: Int) {
        let segment = Atmosphere.onScreenSegment / layer.parallaxFactor
        for low in stride(from: layer.altitudes.lowerBound, to: layer.altitudes.upperBound, by: segment) {
            let high = min(low + segment, layer.altitudes.upperBound)
            let fullCount = CGFloat(Int.random(in: layer.countRange))
            let count = Int((fullCount * (high - low) / segment).rounded())
            for _ in 0..<count {
                if entitiesByLayer[layerIndex].count >= layer.maxCount { return }
                spawnEntity(in: layer, layerIndex: layerIndex, altitude: CGFloat.random(in: low...high))
            }
        }
    }

    private func spawnEntity(in layer: AtmosphereLayer, layerIndex: Int, altitude: CGFloat) {
        let xLow = -layer.xPadding
        let xHigh = GameState.shared.metrics.width + layer.xPadding
        let xPos = CGFloat.random(in: xLow...xHigh)

        let node: SKSpriteNode
        switch layer.kind {
        case let .randomFrameSprite(sheet, fw, fh):
            let scale = CGFloat.random(in: layer.scaleRange)
            let s = AnimatedSprite(spritesheetName: sheet, frameWidth: fw, frameHeight: fh, scale: scale)
            s.texture = s.frames.randomElement()
            attachDriftPhysics(to: s, motion: layer.motion)
            node = s

        case let .animatedSprite(sheet, fw, fh, animName, frameIndices, tpf):
            let scale = CGFloat.random(in: layer.scaleRange)
            let s = AnimatedSprite(spritesheetName: sheet, frameWidth: fw, frameHeight: fh, scale: scale)
            s.defineAnimation(name: animName, frameIndices: frameIndices, timePerFrame: tpf)
            let delay = Double.random(in: layer.animationStartDelayRange)
            if delay > 0 {
                s.run(SKAction.wait(forDuration: delay)) {
                    s.playAnimation(name: animName, timePerFrame: tpf, repeatForever: true)
                }
            } else {
                s.playAnimation(name: animName, timePerFrame: tpf, repeatForever: true)
            }
            attachDriftPhysics(to: s, motion: layer.motion)
            node = s

        case let .staticSprite(imageName):
            let s = SKSpriteNode(imageNamed: imageName)
            s.setScale(CGFloat.random(in: layer.scaleRange))
            attachDriftPhysics(to: s, motion: layer.motion)
            node = s
        }

        node.position = CGPoint(x: xPos, y: altitude)
        node.zPosition = layer.zPosition
        if layer.randomRotation {
            node.zRotation = CGFloat.random(in: 0...(2 * .pi))
        }

        scene?.addChild(node)
        entitiesByLayer[layerIndex].append(
            AtmosphereEntity(node: node, layerIndex: layerIndex, halfWidth: node.size.width / 2, altitude: altitude)
        )
    }

    private func attachDriftPhysics(to node: SKSpriteNode, motion: AtmosphereLayer.Motion) {
        switch motion {
        case .stationary:
            return
        case let .driftRight(minSpeed, maxSpeed):
            let body = SKPhysicsBody(rectangleOf: node.size)
            body.affectedByGravity = false
            body.linearDamping = 0.0
            body.velocity = CGVector(dx: CGFloat.random(in: minSpeed...maxSpeed), dy: 0)
            body.collisionBitMask = 0
            body.categoryBitMask = 0
            node.physicsBody = body
        case let .driftLeft(minSpeed, maxSpeed):
            let body = SKPhysicsBody(rectangleOf: node.size)
            body.affectedByGravity = false
            body.linearDamping = 0.0
            body.velocity = CGVector(dx: -CGFloat.random(in: minSpeed...maxSpeed), dy: 0)
            body.collisionBitMask = 0
            body.categoryBitMask = 0
            node.physicsBody = body
        }
    }

    func update() {
        guard let cameraY = scene?.camera?.position.y else { return }
        for (layerIndex, layer) in layers.enumerated() {
            for entity in entitiesByLayer[layerIndex] {
                recycle(entity: entity, layer: layer)
                entity.node.position.y = cameraY + (entity.altitude - cameraY) * layer.parallaxFactor
            }
        }
    }

    private func recycle(entity: AtmosphereEntity, layer: AtmosphereLayer) {
        let node = entity.node

        switch layer.motion {
        case .stationary:
            return
        case let .driftRight(minSpeed, maxSpeed):
            guard node.position.x >= GameState.shared.metrics.width + entity.halfWidth else { return }
            entity.altitude = CGFloat.random(in: layer.altitudes)
            node.position.x = -entity.halfWidth * 4
            node.physicsBody?.velocity = CGVector(dx: CGFloat.random(in: minSpeed...maxSpeed), dy: 0)
            if let sprite = node as? AnimatedSprite {
                sprite.texture = sprite.frames.randomElement()
            }
        case let .driftLeft(minSpeed, maxSpeed):
            guard node.position.x + entity.halfWidth < 0 else { return }
            entity.altitude = CGFloat.random(in: layer.altitudes)
            node.position.x = GameState.shared.metrics.width + entity.halfWidth * 4
            node.physicsBody?.velocity = CGVector(dx: -CGFloat.random(in: minSpeed...maxSpeed), dy: 0)
        }
    }

    func updateBackgroundColor(for cameraY: CGFloat) {
        let color: SKColor
        if cameraY <= startY {
            color = Atmosphere.startColor
        } else if cameraY <= middleY {
            let t = (cameraY - startY) / (middleY - startY)
            color = Atmosphere.interpolateColor(from: Atmosphere.startColor, to: Atmosphere.middleColor, fraction: t)
        } else if cameraY <= endY {
            let t = (cameraY - middleY) / (endY - middleY)
            color = Atmosphere.interpolateColor(from: Atmosphere.middleColor, to: Atmosphere.endColor, fraction: t)
        } else {
            color = Atmosphere.endColor
        }

        self.scene?.backgroundColor = color
    }

    static func interpolateColor(from color1: SKColor, to color2: SKColor, fraction: CGFloat) -> SKColor {
        let t = Float(max(0, min(1, fraction)))
        let a = simdComponents(color1)
        let b = simdComponents(color2)
        let mixed = a + (b - a) * SIMD4<Float>(repeating: t)
        return SKColor(red: CGFloat(mixed.x),
                       green: CGFloat(mixed.y),
                       blue: CGFloat(mixed.z),
                       alpha: CGFloat(mixed.w))
    }

    private static func simdComponents(_ color: SKColor) -> SIMD4<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
    }
}
