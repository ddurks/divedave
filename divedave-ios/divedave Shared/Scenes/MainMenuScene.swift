import SpriteKit
import os

private let logger = Logger(subsystem: "com.drawvid.divedave", category: "menu")

@MainActor
private final class LeaderboardRow {
    let entry: LeaderboardEntry
    let rank: Int
    let name: SKLabelNode
    let maxNameWidth: CGFloat

    init(entry: LeaderboardEntry, rank: Int, name: SKLabelNode, maxNameWidth: CGFloat) {
        self.entry = entry
        self.rank = rank
        self.name = name
        self.maxNameWidth = maxNameWidth
    }

    func setText(_ text: String, color: SKColor) {
        name.text = "\(rank). \(text)"
        name.fontColor = color
        name.setScale(1)
        name.setScale(min(1, maxNameWidth / name.frame.width))
    }
}

final class MainMenuScene: SKScene {
    private var startArcadeButton: MenuButton!
    private var startChallengeButton: MenuButton!
    private var instructionsButton: MenuButton!
    private var loadingLabel: SKLabelNode!
    private var coverImage: SKSpriteNode!
    private var instructionPanel: SKSpriteNode!
    private var instructionsImage: SKSpriteNode!
    private var isShowingInstructions = false
    private var userClickedStart = false
    private var loadingDave: SKSpriteNode!
    private var menuDave: MenuDave?
    private var isShowingLeaderboard = false
    private var isLoadingLeaderboard = false
    private var leaderboardTab = "web"
    private var leaderboardNodes: [SKNode] = []
    private var leaderboardPanel: SKSpriteNode!
    private var leaderboardWebTab: SKShapeNode!
    private var leaderboardIosTab: SKShapeNode!
    private var leaderboardRowsNode: SKNode!
    private var leaderboardViewport = CGRect.zero
    private var leaderboardMaxScroll: CGFloat = 0
    private var leaderboardTouchStartY: CGFloat?
    private var leaderboardScrollStartY: CGFloat = 0
    private var leaderboardDidDrag = false
    private var leaderboardRows: [LeaderboardRow] = []
    private var leaderboardRowToReport: LeaderboardRow?

    // Shrink the menu chrome on iPad to match the in-game HUD; 1.0 on phones.
    private var hudScale: CGFloat { GameState.shared.metrics.hudScale }

    func setupMenu() {
        coverImage = SKSpriteNode(imageNamed: "cover")
        coverImage.position = CGPoint(x: self.size.width / 2, y: self.size.height * 0.55)
        coverImage.size.width = self.size.width * 0.78
        coverImage.size.height = self.size.width * 0.78
        coverImage.zPosition = 1
        addChild(coverImage)

        startArcadeButton = MenuButton(imageNamed: "arcade",
                                       position: CGPoint(x: self.size.width / 2 + self.size.width / 5, y: self.size.height * 0.22),
                                       scale: 0.75 * hudScale,
                                       name: "startArcade") { [weak self] in
            self?.startGame(challengeMode: false)
        }
        addChild(startArcadeButton)

        startChallengeButton = MenuButton(imageNamed: "challenge",
                                          position: CGPoint(x: self.size.width / 2 - self.size.width / 5, y: self.size.height * 0.22),
                                          scale: 0.75 * hudScale,
                                          name: "startChallenge") { [weak self] in
            self?.startGame(challengeMode: true)
        }
        addChild(startChallengeButton)

        setUpLoadingStuff()
        setupInstructions()

        // Challenge is the only mode with a high score (arcade is streak-only,
        // matching web). GameState.highScore is the persisted challenge best.
        let highScore = GameState.shared.highScore
        if highScore > 0 {
            displayHighScore(highScore)
        }

        if !Game.leaderboardURL.isEmpty {
            if GameState.shared.leaderboardTop == nil {
                LeaderboardClient.refreshTop()
            }
            setupLeaderboardLink()
        }

        setupMenuDave()

        if GameState.shared.showLeaderboardOnLoad {
            GameState.shared.showLeaderboardOnLoad = false
            showLeaderboard()
        }
    }

    private func setupLeaderboardLink() {
        let label = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        label.text = "leaderboard"
        label.fontSize = 60 * hudScale
        label.fontColor = .black
        label.verticalAlignmentMode = .center
        label.name = "leaderboardLink"
        let boxSize = CGSize(width: label.frame.width + 90 * hudScale, height: label.frame.height + 40 * hudScale)
        let box = SKShapeNode(rectOf: boxSize, cornerRadius: 20 * hudScale)
        box.fillColor = .white
        box.strokeColor = .black
        box.lineWidth = 3
        // 0.88, not higher: the box's top edge must clear the Dynamic Island /
        // notch, which reaches down to roughly 0.93 of scene height.
        box.position = CGPoint(x: self.size.width / 2, y: self.size.height * 0.88)
        box.zPosition = 3
        box.name = "leaderboardLink"
        box.addChild(label)
        addChild(box)
    }

    private func makeLeaderboardTab(text: String, name: String, position: CGPoint) -> SKShapeNode {
        let label = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        label.text = text
        label.fontSize = 44
        label.fontColor = Game.customGreen
        label.verticalAlignmentMode = .center
        label.name = name
        let box = SKShapeNode(rectOf: CGSize(width: label.frame.width + 80, height: label.frame.height + 36), cornerRadius: 20)
        box.fillColor = .white
        box.strokeColor = .black
        box.lineWidth = 3
        box.position = position
        // Above the rows: the crop node hides scrolled-off rows but they still
        // win hit tests over anything at the same depth.
        box.zPosition = 27
        box.name = name
        box.addChild(label)
        return box
    }

    func showLeaderboard() {
        guard !isShowingLeaderboard else { return }
        isShowingLeaderboard = true
        leaderboardTab = "ios"

        // Native 1024px panel size, centered — matches web, which never
        // stretches it to the full 1250 scene width like the instructions do.
        let panel = SKSpriteNode(imageNamed: "panel")
        panel.position = CGPoint(x: self.size.width / 2, y: self.size.height / 2)
        panel.zPosition = 25
        addChild(panel)
        leaderboardPanel = panel

        let title = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        title.text = "leaderboard"
        title.fontSize = 120
        title.fontColor = Game.customGreen
        title.position = CGPoint(x: self.size.width / 2, y: panel.frame.maxY - 190)
        title.zPosition = 26
        addChild(title)

        let tabY = title.position.y - 110
        leaderboardWebTab = makeLeaderboardTab(text: "web", name: "leaderboardTabWeb",
                                               position: CGPoint(x: self.size.width / 2 - 130, y: tabY))
        leaderboardIosTab = makeLeaderboardTab(text: "ios", name: "leaderboardTabIos",
                                               position: CGPoint(x: self.size.width / 2 + 130, y: tabY))
        addChild(leaderboardWebTab)
        addChild(leaderboardIosTab)

        // Bottom edge sits just inside the panel art's inner frame (the
        // checkered border is thick — mirrors web's panelY+452). The crop node
        // clips rows there rather than letting them spill onto the frame/sky.
        let viewportBottom = panel.frame.midY - 410
        leaderboardViewport = CGRect(
            x: panel.frame.minX + 120,
            y: viewportBottom,
            width: panel.frame.width - 240,
            height: (tabY - 90) - viewportBottom
        )
        let crop = SKCropNode()
        crop.zPosition = 26
        let mask = SKSpriteNode(color: .white, size: leaderboardViewport.size)
        mask.position = CGPoint(x: leaderboardViewport.midX, y: leaderboardViewport.midY)
        crop.maskNode = mask
        leaderboardRowsNode = SKNode()
        crop.addChild(leaderboardRowsNode)
        addChild(crop)

        leaderboardNodes = [panel, title, leaderboardWebTab, leaderboardIosTab, crop]
        updateLeaderboardTabAlpha()
        isLoadingLeaderboard = GameState.shared.leaderboardTop == nil
        renderLeaderboardRows()
        if isLoadingLeaderboard {
            LeaderboardClient.refreshTop { [weak self] in
                guard let self = self else { return }
                self.isLoadingLeaderboard = false
                guard self.isShowingLeaderboard else { return }
                self.renderLeaderboardRows()
            }
        }
    }

    func setLeaderboardTab(_ platform: String) {
        guard leaderboardTab != platform else { return }
        leaderboardTab = platform
        updateLeaderboardTabAlpha()
        renderLeaderboardRows()
    }

    private func updateLeaderboardTabAlpha() {
        leaderboardWebTab.alpha = leaderboardTab == "web" ? 1 : 0.55
        leaderboardIosTab.alpha = leaderboardTab == "ios" ? 1 : 0.55
    }

    private func renderLeaderboardRows() {
        leaderboardRowsNode.removeAllChildren()
        leaderboardRowsNode.position = .zero
        leaderboardMaxScroll = 0
        leaderboardRows = []
        leaderboardRowToReport = nil

        let top = GameState.shared.leaderboardTop
        let entries = top.map { leaderboardTab == "web" ? $0.web : $0.ios }
        let startY = leaderboardViewport.maxY - 55

        guard let entries = entries, !entries.isEmpty else {
            let message = SKLabelNode(fontNamed: "DrawvidHand-Regular")
            message.text = top != nil ? "no scores yet" : isLoadingLeaderboard ? "loading..." : "scores unavailable"
            message.fontSize = 80
            message.fontColor = .black
            message.alpha = 0.6
            message.position = CGPoint(x: leaderboardViewport.midX, y: startY - 120)
            leaderboardRowsNode.addChild(message)
            return
        }

        let rowStep: CGFloat = 98
        for (index, entry) in entries.enumerated() {
            let y = startY - CGFloat(index) * rowStep
            let name = SKLabelNode(fontNamed: "DrawvidHand-Regular")
            name.fontSize = 80
            name.horizontalAlignmentMode = .left
            name.verticalAlignmentMode = .center
            name.position = CGPoint(x: leaderboardViewport.minX + 10, y: y)
            leaderboardRowsNode.addChild(name)
            let score = SKLabelNode(fontNamed: "DrawvidHand-Regular")
            score.text = "\(entry.score)"
            score.fontSize = 80
            score.fontColor = Game.customRed
            score.horizontalAlignmentMode = .right
            score.verticalAlignmentMode = .center
            score.position = CGPoint(x: leaderboardViewport.maxX - 10, y: y)
            leaderboardRowsNode.addChild(score)
            let nameScoreGap: CGFloat = 30
            let maxNameWidth = score.frame.minX - nameScoreGap - name.position.x
            let row = LeaderboardRow(entry: entry, rank: index + 1, name: name, maxNameWidth: maxNameWidth)
            row.setText(entry.name, color: Game.customGreen)
            leaderboardRows.append(row)
        }
        let hint = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        hint.text = "tap a name to report it"
        hint.fontSize = 56
        hint.fontColor = .black
        hint.alpha = 0.6
        hint.verticalAlignmentMode = .center
        hint.position = CGPoint(x: leaderboardViewport.midX, y: startY - CGFloat(entries.count) * rowStep)
        leaderboardRowsNode.addChild(hint)
        let contentBottom = hint.position.y - 45
        leaderboardMaxScroll = max(0, leaderboardViewport.minY - contentBottom)
    }

    private func tapLeaderboardRow(_ row: LeaderboardRow) {
        guard leaderboardRowToReport === row else {
            if let previous = leaderboardRowToReport {
                previous.setText(previous.entry.name, color: Game.customGreen)
            }
            leaderboardRowToReport = row
            row.setText("report name?", color: Game.customRed)
            return
        }
        leaderboardRowToReport = nil
        row.setText("sending...", color: Game.customRed)
        LeaderboardClient.report(platform: leaderboardTab, entry: row.entry) { sent in
            row.setText(sent ? "reported" : "not sent", color: Game.customRed)
        }
    }

    func hideLeaderboard() {
        guard isShowingLeaderboard else { return }
        isShowingLeaderboard = false
        leaderboardNodes.forEach { $0.removeFromParent() }
        leaderboardNodes = []
        leaderboardPanel = nil
        leaderboardRowsNode = nil
        leaderboardTouchStartY = nil
        leaderboardDidDrag = false
    }

    private func setupMenuDave() {
        let scale: CGFloat = 1.0
        // Feet sit at the frame's bottom edge, so a half-frame above the floor
        // puts his bottom edge flush with the bottom of the screen.
        let y = (Game.defaultDaveHeight * scale) / 2
        menuDave = MenuDave(scene: self,
                            y: y,
                            leftBound: self.size.width * 0.15,
                            rightBound: self.size.width * 0.85,
                            speed: 120,
                            scale: scale)
    }

    override func update(_ currentTime: TimeInterval) {
        menuDave?.update(currentTime)
    }

    func setUpLoadingStuff() {
        loadingLabel = SKLabelNode(text: "loading...")
        loadingLabel.fontName = "DrawvidHand-Regular"
        loadingLabel.fontSize = 30
        loadingLabel.fontColor = .white
        loadingLabel.position = CGPoint(x: self.size.width / 2, y: startArcadeButton.position.y)
        loadingLabel.zPosition = 3
        loadingLabel.isHidden = true;
        addChild(loadingLabel)

        let crouch = AnimatedSprite(spritesheetName: "divedave-spritesheet-extruded",
                                    frameWidth: Game.defaultDaveHeight,
                                    frameHeight: Game.defaultDaveHeight,
                                    margin: 1,
                                    spacing: 2)
        crouch.texture = crouch.frames[10]
        loadingDave = crouch
        loadingDave.position = CGPoint(x: loadingLabel.position.x, y: loadingLabel.position.y + loadingDave.size.height)
        loadingDave.isHidden = true;
        addChild(loadingDave)
    }

    func setupInstructions() {
        // Tuck into the true top-right corner: anchor the button's frame a
        // small margin from the screen edges (the artwork's own transparent
        // padding supplies the rest of the visual gap).
        let cornerMargin: CGFloat = 10
        instructionsButton = MenuButton(imageNamed: "controls-help",
                                        position: .zero,
                                        scale: 0.75 * hudScale,
                                        name: "instructionsButton") { [weak self] in
            self?.showInstructions()
        }
        instructionsButton.position = CGPoint(
            x: self.size.width - cornerMargin - instructionsButton.frame.width / 2,
            y: self.size.height * 0.95 - instructionsButton.frame.height / 2
        )
        addChild(instructionsButton)

        instructionPanel = SKSpriteNode(imageNamed: "panel")
        let aspectRatio = instructionPanel.size.width / instructionPanel.size.height
        instructionPanel.position = CGPoint(x: self.size.width / 2, y: self.size.height / 2)
        instructionPanel.size = CGSize(width: GameState.shared.metrics.width, height: GameState.shared.metrics.width / aspectRatio)
        instructionPanel.zPosition = 5
        instructionPanel.isHidden = true
        addChild(instructionPanel)

        instructionsImage = SKSpriteNode(imageNamed: "controls")
        instructionsImage.size = CGSize(width: GameState.shared.metrics.width, height: GameState.shared.metrics.width / aspectRatio)
        instructionsImage.position = CGPoint(x: self.size.width / 2, y: self.size.height / 2)
        instructionsImage.zPosition = 6
        instructionsImage.isHidden = true
        addChild(instructionsImage)
    }

    func showInstructions() {
        guard !isShowingInstructions else { return }
        isShowingInstructions = true

        instructionPanel.isHidden = false
        instructionsImage.isHidden = false
    }

    func hideInstructions() {
        guard isShowingInstructions else { return }
        isShowingInstructions = false

        instructionPanel.isHidden = true
        instructionsImage.isHidden = true
    }

    func startGame(challengeMode: Bool) {
        logger.debug("Start Game")
        showLoadingLabel()
        GameState.shared.challengeMode = challengeMode
        let gameScene = DiveScene(size: CGSize(width: self.size.width, height: self.size.height))
        gameScene.scaleMode = .aspectFit
        DispatchQueue.main.async {
            self.view?.presentScene(gameScene, transition: SKTransition.fade(withDuration: 0.5))
        }
    }

    func showLoadingLabel() {
        startArcadeButton.isHidden = true
        startChallengeButton.isHidden = true
        loadingLabel.isHidden = false
        loadingDave.isHidden = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        // While the controls splash is up, any tap dismisses it (and is not
        // forwarded to the menu buttons) — matches the web behavior.
        if isShowingInstructions {
            hideInstructions()
            return
        }
        let touchedNode = self.atPoint(touch.location(in: self))
        if isShowingLeaderboard {
            leaderboardTouchStartY = touch.location(in: self).y
            leaderboardScrollStartY = leaderboardRowsNode.position.y
            leaderboardDidDrag = false
            return
        }
        if touchedNode.name == "leaderboardLink" {
            showLeaderboard()
            return
        }
        if let button = touchedNode as? MenuButton {
            button.triggerAction()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isShowingLeaderboard, let startY = leaderboardTouchStartY, let touch = touches.first else { return }
        let dy = touch.location(in: self).y - startY
        if abs(dy) > 12 {
            leaderboardDidDrag = true
        }
        leaderboardRowsNode.position.y = min(max(leaderboardScrollStartY + dy, 0), leaderboardMaxScroll)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        // leaderboardTouchStartY is only set by touches that BEGAN while the
        // board was up — without this guard, releasing the very tap that
        // opened it (on the link, outside the panel) would instantly close it.
        guard isShowingLeaderboard, leaderboardTouchStartY != nil, let touch = touches.first else { return }
        let didDrag = leaderboardDidDrag
        leaderboardTouchStartY = nil
        leaderboardDidDrag = false
        guard !didDrag else { return }
        let location = touch.location(in: self)
        let touchedNode = atPoint(location)
        let name = touchedNode.name ?? touchedNode.parent?.name
        if name == "leaderboardTabWeb" {
            setLeaderboardTab("web")
            return
        }
        if name == "leaderboardTabIos" {
            setLeaderboardTab("ios")
            return
        }
        if let panel = leaderboardPanel, !panel.frame.contains(location) {
            hideLeaderboard()
            return
        }
        let rowY = touch.location(in: leaderboardRowsNode).y
        if leaderboardViewport.contains(location),
           let row = leaderboardRows.first(where: { abs($0.name.position.y - rowY) < 45 }) {
            tapLeaderboardRow(row)
        }
    }

    private func displayHighScore(_ highScore: Int) {
        logger.debug("highScore: \(highScore)")
        // Same hanging "sign-xl" treatment as the in-game HUD, shown 1.5× web's
        // size (board, fonts and offsets scale together via signScale); dropped
        // below the status bar / notch with the post behind it.
        let signScale: CGFloat = 1.5 * hudScale
        // Keep the board's left edge tucked ~3 units off-screen (web's look) as it scales.
        let signX: CGFloat = 128 * signScale - 3
        let boardCenterY = GameState.shared.metrics.height - 290
        let sign = SKSpriteNode(imageNamed: "sign-xl")
        sign.setScale(signScale)
        sign.position = CGPoint(x: signX, y: boardCenterY + 141 * signScale)
        sign.zRotation = .pi
        sign.zPosition = 20
        addChild(sign)

        let challengeLabel = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        challengeLabel.text = "YOUR CHALLENGE"
        challengeLabel.fontColor = .black
        challengeLabel.fontSize = 20 * signScale
        challengeLabel.position = CGPoint(x: signX, y: boardCenterY + 55 * signScale)
        challengeLabel.zPosition = 24
        challengeLabel.horizontalAlignmentMode = .center
        addChild(challengeLabel)

        let highScoreLabel = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        highScoreLabel.text = "HIGH SCORE"
        highScoreLabel.fontColor = .black
        highScoreLabel.fontSize = 30 * signScale
        highScoreLabel.position = CGPoint(x: signX, y: boardCenterY + 20 * signScale)
        highScoreLabel.zPosition = 24
        highScoreLabel.horizontalAlignmentMode = .center
        addChild(highScoreLabel)

        let scoreLabel = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        scoreLabel.text = "\(highScore)"
        scoreLabel.fontColor = .black
        scoreLabel.fontSize = 50 * signScale
        scoreLabel.position = CGPoint(x: signX, y: boardCenterY - 45 * signScale)
        scoreLabel.zPosition = 24
        scoreLabel.horizontalAlignmentMode = .center
        addChild(scoreLabel)
    }
}

// A decorative Dave that paces back and forth between two x bounds, reusing the
// gameplay walk cycle and the direction-change turn pivot. Purely cosmetic;
// driven by the scene's update(_:). Mirrors the web MenuDave — keep in sync.
@MainActor
final class MenuDave {
    private let sprite: AnimatedSprite
    private let leftBound: CGFloat
    private let rightBound: CGFloat
    private let speed: CGFloat            // points per second
    private let baseScale: CGFloat
    private let walkFrames = [5, 6, 7, 8]
    private let walkFrameDuration: TimeInterval = 0.125
    private let turnFrameDuration: TimeInterval = 0.05

    private var dir: CGFloat = 1
    private var lastTime: TimeInterval = 0
    private var walkAccum: TimeInterval = 0
    private var walkIndex = 0
    private var turning = false
    private var turnStart: TimeInterval = 0
    private var turnViaBack = false
    private var turnFrom: CGFloat = 1
    private var turnTo: CGFloat = 1

    init(scene: SKScene, y: CGFloat, leftBound: CGFloat, rightBound: CGFloat, speed: CGFloat, scale: CGFloat) {
        self.leftBound = leftBound
        self.rightBound = rightBound
        self.speed = speed
        self.baseScale = scale
        sprite = AnimatedSprite(spritesheetName: "divedave-spritesheet-extruded",
                                frameWidth: Game.defaultDaveHeight,
                                frameHeight: Game.defaultDaveHeight,
                                margin: 1, spacing: 2, scale: scale)
        sprite.position = CGPoint(x: leftBound, y: y)
        sprite.zPosition = 2
        sprite.texture = sprite.frames[walkFrames[0]]
        scene.addChild(sprite)
    }

    func update(_ currentTime: TimeInterval) {
        if lastTime == 0 { lastTime = currentTime }
        let dt = currentTime - lastTime
        lastTime = currentTime
        if turning { advanceTurn(currentTime); return }
        sprite.position.x += dir * speed * CGFloat(dt)
        sprite.xScale = dir < 0 ? -baseScale : baseScale
        walkAccum += dt
        if walkAccum >= walkFrameDuration {
            walkAccum -= walkFrameDuration
            walkIndex = (walkIndex + 1) % walkFrames.count
            sprite.texture = sprite.frames[walkFrames[walkIndex]]
        }
        if (dir > 0 && sprite.position.x >= rightBound) || (dir < 0 && sprite.position.x <= leftBound) {
            startTurn(currentTime)
        }
    }

    private func startTurn(_ t: TimeInterval) {
        turning = true
        turnStart = t
        turnViaBack = Bool.random()
        turnFrom = dir
        turnTo = -dir
        advanceTurn(t)
    }

    private func advanceTurn(_ t: TimeInterval) {
        let mid = turnViaBack ? 3 : 1
        let pivot = turnViaBack ? 4 : 0
        let frames = [2, mid, pivot, mid, 2]
        let dirs = [turnFrom, turnFrom, turnFrom, turnTo, turnTo]
        let step = Int((t - turnStart) / turnFrameDuration)
        if step >= frames.count {
            turning = false
            dir = turnTo
            walkAccum = 0
            walkIndex = 0
            sprite.xScale = dir < 0 ? -baseScale : baseScale
            sprite.texture = sprite.frames[walkFrames[0]]
            return
        }
        sprite.xScale = dirs[step] < 0 ? -baseScale : baseScale
        sprite.texture = sprite.frames[frames[step]]
    }
}
