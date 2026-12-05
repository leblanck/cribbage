import AppKit
import CribbageCore
import SceneKit
import simd

// MARK: - Layout constants

enum Dim {
    static let cardW: CGFloat = 1.26
    static let cardH: CGFloat = 1.76
    static let cardT: CGFloat = 0.012
    static let cardRest: Float = Float(cardT) / 2 + 0.002
}

enum TableLayout {
    static let humanHandZ: Float = 4.2
    static let aiHandZ: Float = -3.75
    static let deck = SIMD3<Float>(-6.2, 0, -0.95)
    static let starter = SIMD3<Float>(-6.2, 0, 1.2)
    static func crib(dealer: PlayerID) -> SIMD3<Float> { SIMD3(-6.2, 0, dealer == .human ? 3.5 : -3.3) }
    static func deadPile(_ p: PlayerID) -> SIMD3<Float> { SIMD3(3.55, 0, p == .human ? 2.2 : -2.0) }
    static let playRowStartX: Float = -3.3
    static let playRowStep: Float = 0.66
    static let playRowZ: Float = 0.15
}

/// The cribbage board: a "twice around" two-track board, 60 holes per lap per player
/// (30 up the outer row, 30 back down the inner row), plus start holes and a shared game hole.
enum BoardLayout {
    static let length: CGFloat = 11.2
    static let width: CGFloat = 3.1
    static let thickness: CGFloat = 0.42
    static let position = SIMD3<Float>(6.55, Float(thickness) / 2, 0.1)
    static var top: Float { Float(thickness) / 2 }

    static let spacing: Float = 0.245
    static let groupGap: Float = 0.17
    static let firstZ: Float = 3.95

    static func rowZ(_ i: Int) -> Float { firstZ - Float(i) * spacing - Float(i / 5) * groupGap }
    static func rowX(_ p: PlayerID, outer: Bool) -> Float { (p == .human ? 1 : -1) * (outer ? 1.08 : 0.6) }

    /// Board-local position of the hole representing `score` for `player`'s peg number `peg`.
    static func hole(_ p: PlayerID, score: Int, peg: Int) -> SIMD3<Float> {
        if score <= 0 { return SIMD3(rowX(p, outer: peg == 0), top, firstZ + 0.75) }
        if score >= CribbageGame.winningScore { return SIMD3(0, top, firstZ + 1.15) }
        let lap = (score - 1) % 60
        return lap < 30 ? SIMD3(rowX(p, outer: true), top, rowZ(lap)) : SIMD3(rowX(p, outer: false), top, rowZ(59 - lap))
    }

    static func allHoles() -> [SIMD3<Float>] {
        var holes: [SIMD3<Float>] = []
        for p in PlayerID.allCases {
            for i in 0..<30 {
                holes.append(SIMD3(rowX(p, outer: true), top, rowZ(i)))
                holes.append(SIMD3(rowX(p, outer: false), top, rowZ(i)))
            }
            holes.append(hole(p, score: 0, peg: 0))
            holes.append(hole(p, score: 0, peg: 1))
        }
        holes.append(hole(.human, score: CribbageGame.winningScore, peg: 0))
        return holes
    }
}

enum Palette {
    static let human = NSColor(srgbRed: 0.82, green: 0.16, blue: 0.18, alpha: 1)
    static let computer = NSColor(srgbRed: 0.20, green: 0.42, blue: 0.86, alpha: 1)
    static func color(_ p: PlayerID) -> NSColor { p == .human ? human : computer }
}

// MARK: - Card placement

struct CardPlacement: Equatable {
    var position: SIMD3<Float>
    var faceUp: Bool
    var tilt: Float = 0
    var yaw: Float = 0
    var dimmed = false
    var highlighted = false

    var orientation: simd_quatf {
        let yawQ = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
        let tiltQ = simd_quatf(angle: tilt, axis: SIMD3(1, 0, 0))
        let flipQ = faceUp ? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) : simd_quatf(angle: .pi, axis: SIMD3(0, 0, 1))
        return yawQ * tiltQ * flipQ
    }
}

/// A card is three nested nodes: `root` (position), `lift` (temporary hop while flipping), `body` (orientation).
@MainActor
final class CardNode {
    let card: Card
    let root = SCNNode()
    let lift = SCNNode()
    let body = SCNNode()
    let face = SCNMaterial()
    private(set) var placement: CardPlacement?

    init(card: Card, shape: SCNGeometry, faceImage: CGImage, back: SCNMaterial, edge: SCNMaterial) {
        self.card = card
        root.name = "card:\(card.id)"
        face.diffuse.contents = faceImage
        face.diffuse.mipFilter = .linear
        face.diffuse.maxAnisotropy = 16
        face.lightingModel = .physicallyBased
        face.roughness.contents = 0.55
        face.metalness.contents = 0.0
        let geometry = shape.copy() as! SCNGeometry
        geometry.materials = [face, back, edge]
        let mesh = SCNNode(geometry: geometry)
        mesh.eulerAngles.x = -.pi / 2 // lie flat, face up (+Y), card top pointing away (-Z)
        mesh.castsShadow = true
        body.addChildNode(mesh)
        lift.addChildNode(body)
        root.addChildNode(lift)
    }

    enum Motion { case none, nudge, move(TimeInterval), flip(TimeInterval) }

    @discardableResult
    func apply(_ target: CardPlacement, animated: Bool, delay: TimeInterval) -> Motion {
        guard target != placement else { return .none }
        let previous = placement
        placement = target

        face.multiply.contents = target.dimmed ? NSColor(white: 0.58, alpha: 1) : NSColor.white
        face.emission.contents = target.highlighted ? NSColor(srgbRed: 0.22, green: 0.17, blue: 0.04, alpha: 1) : NSColor.black

        let positionChanged = previous?.position != target.position
        let orientationChanged = previous?.orientation != target.orientation
        guard animated, let previous else {
            root.simdPosition = target.position
            body.simdOrientation = target.orientation
            return .none
        }
        guard positionChanged || orientationChanged else { return .none }

        root.removeAllActions()
        body.removeAllActions()
        lift.removeAllActions()
        lift.simdPosition = .zero

        let distance = simd_distance(root.simdPosition, target.position)
        let flips = previous.faceUp != target.faceUp
        let duration = distance < 0.8 && !flips ? 0.18 : min(0.75, 0.32 + Double(distance) * 0.035)

        let move = SCNAction.move(to: SCNVector3(target.position), duration: duration)
        move.timingMode = .easeInEaseOut
        root.runAction(.sequence([.wait(duration: delay), move]))

        let from = body.simdOrientation
        let to = target.orientation
        let rotate = SCNAction.customAction(duration: duration) { node, elapsed in
            let t = Float(elapsed / CGFloat(duration))
            let eased = t * t * (3 - 2 * t)
            node.simdOrientation = simd_slerp(from, to, eased)
        }
        body.runAction(.sequence([.wait(duration: delay), rotate]))

        if flips {
            let up = SCNAction.moveBy(x: 0, y: 0.75, z: 0, duration: duration / 2)
            up.timingMode = .easeOut
            let down = SCNAction.moveBy(x: 0, y: -0.75, z: 0, duration: duration / 2)
            down.timingMode = .easeIn
            lift.runAction(.sequence([.wait(duration: delay), up, down]))
            return .flip(duration)
        }
        return duration < 0.2 ? .nudge : .move(duration)
    }
}

// MARK: - Scene

struct TableInput {
    var game: CribbageGame
    var selection: [Card] = []
    var playable: Set<Card> = []
    var interactive: Set<Card> = []
    var hovered: Int?
}

@MainActor
final class TableScene {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let boardNode = SCNNode()
    private var cards: [Int: CardNode] = [:]
    private var pegs: [PlayerID: [SCNNode]] = [:]
    private var pegScores: [PlayerID: [Int]] = [.human: [0, 0], .computer: [0, 0]]
    private var lastDeck: Set<Int> = Set(0..<52)
    /// Scores last shown on the board, used to work out how many points a peg move represents.
    private var labelScores: [PlayerID: Int] = [.human: 0, .computer: 0]
    private var labelTextures: [String: CGImage] = [:]

    init() {
        buildEnvironment()
        buildBoard()
        buildCards()
        buildPegs()
        update(TableInput(game: CribbageGame(seed: 0)), animated: false)
    }

    // MARK: Building

    private func buildEnvironment() {
        scene.background.contents = NSColor(srgbRed: 0.03, green: 0.05, blue: 0.04, alpha: 1)

        let felt = SCNMaterial()
        felt.diffuse.contents = CardArt.felt()
        felt.diffuse.wrapS = .repeat
        felt.diffuse.wrapT = .repeat
        felt.diffuse.contentsTransform = SCNMatrix4MakeScale(14, 10, 1)
        felt.lightingModel = .physicallyBased
        felt.roughness.contents = 0.95
        let table = SCNPlane(width: 44, height: 32)
        table.materials = [felt]
        let tableNode = SCNNode(geometry: table)
        tableNode.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(tableNode)

        let camera = SCNCamera()
        camera.fieldOfView = 38
        camera.zNear = 0.5
        camera.zFar = 100
        camera.wantsHDR = true
        camera.vignettingIntensity = 0.6
        camera.vignettingPower = 0.8
        camera.bloomIntensity = 0.15
        camera.bloomThreshold = 0.9
        cameraNode.camera = camera
        cameraNode.simdPosition = SIMD3(0.85, 14.0, 12.2)
        cameraNode.simdLook(at: SIMD3(0.85, 0, 0.55))
        fitCamera(aspect: 1.3)
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light!.type = .ambient
        ambient.light!.intensity = 380
        ambient.light!.color = NSColor(srgbRed: 1, green: 0.96, blue: 0.9, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        let sun = SCNNode()
        let light = SCNLight()
        light.type = .directional
        light.intensity = 1150
        light.color = NSColor(srgbRed: 1, green: 0.95, blue: 0.86, alpha: 1)
        light.castsShadow = true
        light.shadowMode = .deferred
        light.shadowMapSize = CGSize(width: 4096, height: 4096)
        light.shadowSampleCount = 16
        light.shadowRadius = 4
        light.shadowColor = NSColor(white: 0, alpha: 0.5)
        light.orthographicScale = 13
        light.zNear = 1
        light.zFar = 60
        sun.light = light
        sun.simdPosition = SIMD3(-6, 18, 9)
        sun.simdLook(at: SIMD3(0, 0, 0))
        scene.rootNode.addChildNode(sun)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light!.type = .omni
        fill.light!.intensity = 250
        fill.light!.color = NSColor(srgbRed: 0.8, green: 0.88, blue: 1, alpha: 1)
        fill.simdPosition = SIMD3(8, 8, -6)
        scene.rootNode.addChildNode(fill)
    }

    private func buildBoard() {
        let wood = SCNMaterial()
        wood.diffuse.contents = CardArt.wood()
        wood.lightingModel = .physicallyBased
        wood.roughness.contents = 0.45
        wood.metalness.contents = 0.0
        let box = SCNBox(width: BoardLayout.width, height: BoardLayout.thickness, length: BoardLayout.length, chamferRadius: 0.12)
        box.chamferSegmentCount = 6
        box.materials = [wood]
        boardNode.geometry = box
        boardNode.simdPosition = BoardLayout.position
        boardNode.castsShadow = true
        scene.rootNode.addChildNode(boardNode)

        let holes = SCNNode()
        let hole = SCNCylinder(radius: 0.052, height: 0.01)
        let holeMaterial = SCNMaterial()
        holeMaterial.diffuse.contents = NSColor(white: 0.04, alpha: 1)
        holeMaterial.lightingModel = .constant
        hole.materials = [holeMaterial]
        for position in BoardLayout.allHoles() {
            let node = SCNNode(geometry: hole)
            node.simdPosition = position + SIMD3(0, 0.001, 0)
            holes.addChildNode(node)
        }

        // Coloured inlays marking each player's track, and a brass centre line.
        func inlay(x: Float, width: CGFloat, color: NSColor, metal: Bool) -> SCNNode {
            let strip = SCNBox(width: width, height: 0.006, length: CGFloat(BoardLayout.rowZ(0) - BoardLayout.rowZ(29)) + 0.5, chamferRadius: 0)
            let m = SCNMaterial()
            m.diffuse.contents = color
            m.lightingModel = .physicallyBased
            m.metalness.contents = metal ? 0.9 : 0.1
            m.roughness.contents = metal ? 0.3 : 0.6
            strip.materials = [m]
            let node = SCNNode(geometry: strip)
            node.simdPosition = SIMD3(x, BoardLayout.top + 0.002, (BoardLayout.rowZ(0) + BoardLayout.rowZ(29)) / 2)
            return node
        }
        holes.addChildNode(inlay(x: 0.84, width: 0.05, color: Palette.human, metal: false))
        holes.addChildNode(inlay(x: -0.84, width: 0.05, color: Palette.computer, metal: false))
        holes.addChildNode(inlay(x: 0, width: 0.07, color: NSColor(srgbRed: 0.85, green: 0.68, blue: 0.32, alpha: 1), metal: true))
        boardNode.addChildNode(holes.flattenedClone())

        // Engraved title at the far end of the board.
        let text = SCNText(string: "CRIBBAGE", extrusionDepth: 0.01)
        text.font = NSFont(name: "Georgia-Bold", size: 1) ?? .boldSystemFont(ofSize: 1)
        text.flatness = 0.005
        let ink = SCNMaterial()
        ink.diffuse.contents = NSColor(srgbRed: 0.85, green: 0.68, blue: 0.32, alpha: 1)
        ink.lightingModel = .physicallyBased
        ink.metalness.contents = 0.85
        ink.roughness.contents = 0.35
        text.materials = [ink]
        let textNode = SCNNode(geometry: text)
        let (minB, maxB) = textNode.boundingBox
        let scale: Float = 0.36
        textNode.pivot = SCNMatrix4MakeTranslation((minB.x + maxB.x) / 2, (minB.y + maxB.y) / 2, 0)
        textNode.simdScale = SIMD3(repeating: scale)
        textNode.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
        textNode.simdPosition = SIMD3(0, BoardLayout.top + 0.003, BoardLayout.rowZ(29) - 0.62)
        boardNode.addChildNode(textNode)
    }

    private func buildCards() {
        let rect = NSRect(x: -Dim.cardW / 2, y: -Dim.cardH / 2, width: Dim.cardW, height: Dim.cardH)
        let path = NSBezierPath(roundedRect: rect, xRadius: 0.085, yRadius: 0.085)
        path.flatness = 0.003
        let shape = SCNShape(path: path, extrusionDepth: Dim.cardT)

        let back = SCNMaterial()
        back.diffuse.contents = CardArt.back()
        back.diffuse.mipFilter = .linear
        back.diffuse.maxAnisotropy = 16
        back.lightingModel = .physicallyBased
        back.roughness.contents = 0.5
        let edge = SCNMaterial()
        edge.diffuse.contents = NSColor(white: 0.93, alpha: 1)
        edge.lightingModel = .physicallyBased

        for card in Card.fullDeck {
            let node = CardNode(card: card, shape: shape, faceImage: CardArt.face(for: card), back: back, edge: edge)
            cards[card.id] = node
            scene.rootNode.addChildNode(node.root)
        }
    }

    private func buildPegs() {
        for p in PlayerID.allCases {
            let material = SCNMaterial()
            material.diffuse.contents = Palette.color(p)
            material.lightingModel = .physicallyBased
            material.metalness.contents = 0.55
            material.roughness.contents = 0.25
            pegs[p] = (0..<2).map { index in
                let peg = SCNNode()
                let shaft = SCNNode(geometry: SCNCylinder(radius: 0.06, height: 0.5))
                shaft.geometry!.materials = [material]
                shaft.simdPosition = SIMD3(0, 0.13, 0)
                let head = SCNNode(geometry: SCNSphere(radius: 0.11))
                head.geometry!.materials = [material]
                head.simdPosition = SIMD3(0, 0.42, 0)
                peg.addChildNode(shaft)
                peg.addChildNode(head)
                peg.castsShadow = true
                peg.simdPosition = BoardLayout.hole(p, score: 0, peg: index)
                boardNode.addChildNode(peg)
                return peg
            }
        }
    }

    /// Picks a vertical field of view that keeps the whole table in frame for any viewport aspect ratio.
    func fitCamera(aspect: CGFloat) {
        guard let camera = cameraNode.camera, aspect > 0 else { return }
        let minHorizontal: CGFloat = 55, minVertical: CGFloat = 36
        let neededForWidth = 2 * atan(tan(minHorizontal / 2 * .pi / 180) / aspect) * 180 / .pi
        camera.projectionDirection = .vertical
        camera.fieldOfView = max(minVertical, neededForWidth)
    }

    // MARK: Hit testing

    static func cardID(from node: SCNNode) -> Int? {
        var current: SCNNode? = node
        while let n = current {
            if let name = n.name, name.hasPrefix("card:") { return Int(name.dropFirst(5)) }
            current = n.parent
        }
        return nil
    }

    // MARK: Sync with game state

    func update(_ input: TableInput, animated: Bool) {
        let game = input.game
        let targets = placements(for: input)

        // Stagger cards leaving the deck so the deal looks like a deal.
        var dealDelay: [Int: TimeInterval] = [:]
        if animated {
            let leaving = interleavedDealOrder(game).filter { lastDeck.contains($0.id) }
            for (i, card) in leaving.enumerated() { dealDelay[card.id] = Double(i) * 0.07 }
        }
        // Sound cues, bucketed so many simultaneous moves make one sound rather than a roar.
        var slides: Set<Int> = []
        var flips: Set<Int> = []
        for (id, node) in cards {
            let target = targets[id] ?? CardPlacement(position: TableLayout.deck + SIMD3(0, Dim.cardRest, 0), faceUp: false)
            let delay = dealDelay[id] ?? 0
            switch node.apply(target, animated: animated, delay: delay) {
            case .move: slides.insert(Int(delay * 40))
            case let .flip(duration):
                slides.insert(Int(delay * 40))
                flips.insert(Int((delay + duration * 0.5) * 40))
            case .none, .nudge: break
            }
        }
        for bucket in slides.sorted().prefix(16) { SoundEngine.shared.play(.cardSlide, after: Double(bucket) / 40, volume: 0.9) }
        for bucket in flips.sorted().prefix(6) { SoundEngine.shared.play(.cardFlip, after: Double(bucket) / 40, volume: 0.8) }
        lastDeck = Set(game.deck.map(\.id))
        if game.phase == .notStarted { lastDeck = Set(0..<52) }

        updatePegs(game, animated: animated)
        updateScoreLabels(game, animated: animated)
    }

    private func interleavedDealOrder(_ game: CribbageGame) -> [Card] {
        let first = game.hands[game.nonDealer, default: []]
        let second = game.hands[game.dealer, default: []]
        var order: [Card] = []
        for i in 0..<max(first.count, second.count) {
            if i < first.count { order.append(first[i]) }
            if i < second.count { order.append(second[i]) }
        }
        return order + game.crib + (game.starter.map { [$0] } ?? [])
    }

    private func placements(for input: TableInput) -> [Int: CardPlacement] {
        let game = input.game
        var result: [Int: CardPlacement] = [:]
        let rest = Dim.cardRest

        for (i, card) in game.deck.enumerated() {
            result[card.id] = CardPlacement(position: TableLayout.deck + SIMD3(0, rest + Float(i) * 0.013, 0), faceUp: false, yaw: 0.02)
        }

        var countingStage: CountStage?
        if case let .counting(stage) = game.phase { countingStage = stage }
        let revealAll = countingStage != nil || game.phase == .handOver || game.phase == .gameOver

        if let starter = game.starter {
            result[starter.id] = CardPlacement(position: TableLayout.starter + SIMD3(0, rest, 0), faceUp: true,
                                               yaw: -0.04, highlighted: countingStage != nil)
        }

        // Which cards are being counted right now.
        var counted: Set<Card> = []
        if let stage = countingStage, let show = game.lastShow, show.stage == stage { counted = Set(show.cards) }

        // Hands.
        let humanCards: [Card]
        let aiCards: [Card]
        switch game.phase {
        case .pegging: humanCards = game.pegHands[.human]!; aiCards = game.pegHands[.computer]!
        default: humanCards = game.hands[.human]!; aiCards = game.hands[.computer]!
        }

        let humanTurn = game.phase == .pegging && game.turn == .human
        for (i, card) in humanCards.enumerated() {
            let x = (Float(i) - Float(humanCards.count - 1) / 2) * 1.38 - 0.4
            var pos = SIMD3<Float>(x, 0.55, TableLayout.humanHandZ)
            if input.selection.contains(card) {
                pos.z -= 0.6; pos.y += 0.25
            } else if input.hovered == card.id, input.interactive.contains(card) {
                pos.z -= 0.22; pos.y += 0.1
            }
            if counted.contains(card) { pos.z -= 0.35; pos.y += 0.15 }
            result[card.id] = CardPlacement(position: pos, faceUp: true, tilt: 0.62,
                                            dimmed: humanTurn && !input.playable.contains(card),
                                            highlighted: counted.contains(card) || input.selection.contains(card))
        }

        for (i, card) in aiCards.enumerated() {
            if revealAll {
                let x = (Float(i) - Float(aiCards.count - 1) / 2) * 1.38 - 0.4
                var pos = SIMD3<Float>(x, rest, TableLayout.aiHandZ)
                if counted.contains(card) { pos.z += 0.3; pos.y += 0.05 }
                result[card.id] = CardPlacement(position: pos, faceUp: true, highlighted: counted.contains(card))
            } else {
                let x = (Float(i) - Float(aiCards.count - 1) / 2) * 0.95 - 0.4
                result[card.id] = CardPlacement(position: SIMD3(x, rest + Float(i) * 0.016, TableLayout.aiHandZ),
                                                faceUp: false, yaw: Float(i - aiCards.count / 2) * 0.025)
            }
        }

        // Crib: face down beside the dealer until it is counted.
        let cribRevealed = countingStage == .crib || game.phase == .handOver || game.phase == .gameOver && game.starter != nil
        for (i, card) in game.crib.enumerated() {
            if cribRevealed {
                let x = TableLayout.playRowStartX + 0.6 + Float(i) * 1.38
                var pos = SIMD3<Float>(x, rest, TableLayout.playRowZ)
                if counted.contains(card) { pos.y += 0.05 }
                result[card.id] = CardPlacement(position: pos, faceUp: true, highlighted: counted.contains(card))
            } else {
                let base = TableLayout.crib(dealer: game.dealer)
                result[card.id] = CardPlacement(position: base + SIMD3(Float(i) * 0.03, rest + Float(i) * 0.014, Float(i) * 0.02),
                                                faceUp: false, yaw: Float(i) * 0.05 - 0.08)
            }
        }

        // The play.
        if game.phase == .pegging || (game.phase == .gameOver && countingStage == nil && !revealAll) {
            for (i, played) in game.currentPlays.enumerated() {
                let x = TableLayout.playRowStartX + Float(i) * TableLayout.playRowStep
                let z = TableLayout.playRowZ + (played.player == .human ? 0.28 : -0.28)
                result[played.card.id] = CardPlacement(position: SIMD3(x, rest + Float(i) * 0.014, z), faceUp: true,
                                                       highlighted: i == game.currentPlays.count - 1)
            }
            var pileCounts: [PlayerID: Int] = [:]
            for played in game.previousPlays {
                let n = pileCounts[played.player, default: 0]
                pileCounts[played.player] = n + 1
                let base = TableLayout.deadPile(played.player)
                result[played.card.id] = CardPlacement(position: base + SIMD3(Float(n) * 0.04, rest + Float(n) * 0.014, 0),
                                                       faceUp: false, yaw: Float(n % 3) * 0.04 - 0.04)
            }
        }
        return result
    }

    private func updatePegs(_ game: CribbageGame, animated: Bool) {
        for p in PlayerID.allCases {
            var remaining = [game.score(p), game.previousScores[p, default: 0]]
            var current = pegScores[p]!
            var movers: [Int] = []
            for i in 0..<2 {
                if let k = remaining.firstIndex(of: current[i]) { remaining.remove(at: k) } else { movers.append(i) }
            }
            for (pegIndex, score) in zip(movers, remaining) {
                let peg = pegs[p]![pegIndex]
                let target = BoardLayout.hole(p, score: score, peg: pegIndex)
                current[pegIndex] = score
                peg.removeAllActions()
                if animated {
                    let hop: CGFloat = 0.55
                    let up = SCNAction.move(to: SCNVector3(peg.simdPosition + SIMD3(0, Float(hop), 0)), duration: 0.14)
                    up.timingMode = .easeOut
                    let across = SCNAction.move(to: SCNVector3(target + SIMD3(0, Float(hop), 0)), duration: 0.4)
                    across.timingMode = .easeInEaseOut
                    let down = SCNAction.move(to: SCNVector3(target), duration: 0.14)
                    down.timingMode = .easeIn
                    peg.runAction(.sequence([.wait(duration: Double(pegIndex) * 0.05), up, across, down]))
                    SoundEngine.shared.play(.pegTap, after: Double(pegIndex) * 0.05 + 0.68)
                } else {
                    peg.simdPosition = target
                }
            }
            pegScores[p] = current
        }
    }

    // MARK: Floating score labels

    private func updateScoreLabels(_ game: CribbageGame, animated: Bool) {
        for p in PlayerID.allCases {
            let old = labelScores[p] ?? 0
            let new = game.score(p)
            labelScores[p] = new
            // Only real gains during play: not a reset for a new game or a resumed save.
            if animated, new > old {
                showScoreLabel(points: new - old, for: p, atScore: new, animated: true)
            }
        }
    }

    /// Floats a "+N" label above the hole for `score`. With `animated: false` it is placed
    /// statically mid-flight (used by the offscreen snapshot tool).
    func showScoreLabel(points: Int, for player: PlayerID, atScore score: Int, animated: Bool) {
        let image = labelTexture(points: points, player: player)
        let height: CGFloat = 1.0
        let plane = SCNPlane(width: height * CGFloat(image.width) / CGFloat(image.height), height: height)
        let material = SCNMaterial()
        material.diffuse.contents = image
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.readsFromDepthBuffer = false // always drawn in front of pegs and cards
        material.writesToDepthBuffer = false
        plane.materials = [material]

        let label = SCNNode(geometry: plane)
        label.renderingOrder = 100
        label.castsShadow = false
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        label.constraints = [billboard]
        let start = BoardLayout.hole(player, score: score, peg: 0) + SIMD3(0, 0.95, 0)
        boardNode.addChildNode(label)

        guard animated else {
            label.simdPosition = start + SIMD3(0, 0.3, 0)
            return
        }
        // Appear as the peg lands, pop, drift upward and fade.
        label.simdPosition = start
        label.opacity = 0
        label.simdScale = SIMD3(repeating: 0.5)
        let pop = SCNAction.group([.fadeIn(duration: 0.12), .scale(to: 1.15, duration: 0.14)])
        pop.timingMode = .easeOut
        let settle = SCNAction.scale(to: 1.0, duration: 0.1)
        let rise = SCNAction.moveBy(x: 0, y: 1.1, z: 0, duration: 1.5)
        rise.timingMode = .easeOut
        let fade = SCNAction.sequence([.wait(duration: 0.9), .fadeOut(duration: 0.6)])
        label.runAction(.sequence([
            .wait(duration: 0.62),
            pop, settle,
            .group([rise, fade]),
            .removeFromParentNode(),
        ]))
    }

    private func labelTexture(points: Int, player: PlayerID) -> CGImage {
        let key = "\(player.rawValue)-\(points)"
        if let cached = labelTextures[key] { return cached }
        let text = "+\(points)"
        let font = NSFont(name: "Georgia-Bold", size: 120) ?? .boldSystemFont(ofSize: 120)
        let size = CGSize(width: points >= 10 ? 300 : 230, height: 160)
        let image = CardArt.render(size) { ctx in
            let color = Palette.color(player)
            let outline = NSAttributedString(string: text, attributes: [
                .font: font, .strokeColor: NSColor(white: 0.04, alpha: 0.9), .strokeWidth: 9,
            ])
            let fill = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: color.blended(withFraction: 0.35, of: .white) ?? color,
            ])
            let bounds = fill.size()
            let origin = CGPoint(x: (size.width - bounds.width) / 2, y: (size.height - bounds.height) / 2)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: CGColor(gray: 0, alpha: 0.6))
            outline.draw(at: origin)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            fill.draw(at: origin)
            NSGraphicsContext.restoreGraphicsState()
        }
        labelTextures[key] = image
        return image
    }
}
