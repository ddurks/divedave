import SpriteKit

final class HUD {
    var leftButton: ControlButton
    var rightButton: ControlButton
    var jumpButton: ControlButton
    var flipButton: ControlButton
    var menuButton: ControlButton
    var onMenuPressed: ((() -> Void)?)
    var sign: SKSpriteNode!
    var goalLabel: SKLabelNode!
    var goalShadowLabel: SKLabelNode!
    private let goalMaxWidth: CGFloat
    var runningStreakLabel: SKLabelNode!
    var runningScoreLabel: SKLabelNode!
    var highScoreLabel: SKLabelNode!

    @MainActor
    init(view: SKView, camera: SKCameraNode, sceneSize: CGSize) {
        // iPad-class viewports render the fixed-width HUD oversized and low;
        // scale the whole HUD by one shared factor and lift the controls there.
        // Phones keep their tuned look (hudScale == 1, isWideViewport == false).
        let isWideViewport = GameState.shared.metrics.isWideViewport
        let hudScale = GameState.shared.metrics.hudScale
        let signScale: CGFloat = 1.5 * hudScale
        let signOffscreenTuck: CGFloat = 3
        let goalMargin: CGFloat = 35
        goalMaxWidth = sceneSize.width - (256 * signScale - signOffscreenTuck) - 2 * goalMargin

        let buttonScale: CGFloat = 0.65 * hudScale
        let jumpButtonY = -sceneSize.height * (isWideViewport ? 0.40 : 0.425)

        let scaledButtonHeight = 512 * buttonScale
        let flipButtonY = jumpButtonY + scaledButtonHeight + 10

        let leftButtonX = -sceneSize.width * 0.35
        // Anchor the right button one button-width (+gap) from the left so the
        // movement pair keeps a fixed gap independent of viewport width — the
        // fixed-gap parity web gets from its absolute 175/450 placement.
        let rightButtonX = leftButtonX + scaledButtonHeight + 25
        let jumpButtonX = sceneSize.width * 0.35
        let flipButtonX = jumpButtonX

        leftButton = ControlButton(x: leftButtonX, y: jumpButtonY, spriteType: .staticSprite(textureName: "controls-left"), scale: buttonScale)
        rightButton = ControlButton(x: rightButtonX, y: jumpButtonY, spriteType: .staticSprite(textureName: "controls-right"), scale: buttonScale)
        jumpButton = ControlButton(x: jumpButtonX, y: jumpButtonY, spriteType: .staticSprite(textureName: "controls-jump"), scale: buttonScale)
        flipButton = ControlButton(x: flipButtonX, y: flipButtonY, spriteType: .staticSprite(textureName: "controls-flip"), scale: buttonScale)

        camera.addChild(leftButton)
        camera.addChild(rightButton)
        camera.addChild(jumpButton)
        camera.addChild(flipButton)

        goalLabel = SKLabelNode(text: "GOAL:")
        goalLabel.fontName = "DrawvidHand-Regular"
        goalLabel.fontColor = SKColor(red: 0/255, green: 128/255, blue: 0/255, alpha: 1.0)
        goalLabel.position = CGPoint(x: sceneSize.width / 2 - goalMargin, y: (4*sceneSize.height/2)/5 + 50 * hudScale)
        goalLabel.horizontalAlignmentMode = .right
        goalLabel.verticalAlignmentMode = .top
        goalLabel.zPosition = 20
        goalShadowLabel = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        goalShadowLabel.text = goalLabel.text
        goalShadowLabel.fontColor = .black
        goalShadowLabel.horizontalAlignmentMode = .right
        goalShadowLabel.verticalAlignmentMode = .top
        goalShadowLabel.zPosition = -1
        goalLabel.addChild(goalShadowLabel)
        camera.addChild(goalLabel)

        // iOS uses the tall "sign-xl" (256×512: board + a long downward post).
        // Rotated π, the post hangs up behind the status bar / notch while the
        // readable board drops below it — clear of the iOS clock. Shown at 1.5×
        // web's size (deliberate native bump); board, fonts, offsets and the menu
        // button all scale together via signScale.
        // Keep the board's left edge tucked ~3 units off-screen (web's look) as it
        // scales: half-board (128·signScale) minus 3, in camera-space (origin centre).
        let hudX = 128 * signScale - signOffscreenTuck - sceneSize.width / 2
        let boardCenterY = sceneSize.height / 2 - 260
        // Board centre sits ~141·signScale below the sprite's centre in the frame.
        let boardOffsetInSprite: CGFloat = 141 * signScale
        sign = SKSpriteNode(imageNamed: "sign-xl")
        sign.setScale(signScale)
        sign.position = CGPoint(x: hudX, y: boardCenterY + boardOffsetInSprite)
        sign.zRotation = .pi
        // Above the atmosphere (≤ z2) but below Dave (z5), so Dave stays visible
        // when his dive arc overlaps the sign/menu. Score/streak labels sit at z4 —
        // just above the board, still under Dave.
        sign.zPosition = 3
        camera.addChild(sign)

        menuButton = ControlButton(
            x: 200,
            y: 100,
            spriteType: .animatedSprite(
                spritesheetName: "menu-spritesheet",
                frameWidth: 256,
                frameHeight: 256,
                margin: 0,
                spacing: 0,
                frameIndex: 1
            ),
            scale: signScale
        )
        menuButton.position = CGPoint(x: hudX, y: boardCenterY - 205 * signScale)
        menuButton.zPosition = 3

        menuButton.defineAnimation(name: "clicked", frameIndices: [1, 2, 3, 4, 4, 3, 2, 1, 0, 1], timePerFrame: 0.125, repeatForever: false)


        menuButton.onPressed = { [weak self] in
            self?.menuButton.playAnimation(named: "clicked", timePerFrame: 0.125, repeatForever: false) {
                self?.menuButton.stopAnimation()
                self?.onMenuPressed?()
            }
        }
        camera.addChild(menuButton)

        runningScoreLabel = createLabel(text: "score: \(GameState.shared.totalScore)", fontSize: 30 * signScale, position: CGPoint(x: hudX, y: boardCenterY + 35 * signScale), zPosition: 4, fontColor: .black, align: .center)
        runningScoreLabel.isHidden = !GameState.shared.challengeMode
        camera.addChild(runningScoreLabel)

        runningStreakLabel = createLabel(text: "streak: \(GameState.shared.streak)", fontSize: 30 * signScale, position: CGPoint(x: hudX, y: boardCenterY - 35 * signScale), zPosition: 4, fontColor: .black, align: .center)
        camera.addChild(runningStreakLabel)

        highScoreLabel = createLabel(text: "NEW HIGH SCORE!", fontSize: 50, position: .zero, zPosition: 20, fontColor: Game.customGreen)
        highScoreLabel.horizontalAlignmentMode = .center
        highScoreLabel.verticalAlignmentMode = .top
        let highScoreShadow = SKLabelNode(fontNamed: "DrawvidHand-Regular")
        highScoreShadow.text = "NEW HIGH SCORE!"
        highScoreShadow.fontSize = 50
        highScoreShadow.fontColor = .black
        highScoreShadow.horizontalAlignmentMode = .center
        highScoreShadow.verticalAlignmentMode = .top
        highScoreShadow.position = CGPoint(x: 4, y: -4)
        highScoreShadow.zPosition = -1
        highScoreLabel.addChild(highScoreShadow)
        highScoreLabel.isHidden = true
        camera.addChild(highScoreLabel)
    }

    func setRunningScore(score: Int) {
        runningScoreLabel.text = "score: \(score)"
    }

    func setRunningStreak(streak: Int) {
        runningStreakLabel.text = "streak: \(streak)"
    }

    func setGoalFlips(flips: Double) {
        goalLabel.text = "GOAL: \(flips) " + (flips < 1.5 ? "FLIP" : "FLIPS")
        goalShadowLabel.text = goalLabel.text
        fitGoalText()
        highScoreLabel.position = CGPoint(x: goalLabel.frame.midX, y: goalLabel.frame.minY - 35)
    }

    private func fitGoalText() {
        goalLabel.fontSize *= goalMaxWidth / goalLabel.frame.width
        goalShadowLabel.fontSize = goalLabel.fontSize
        let shadowOffset = goalLabel.fontSize / 13
        goalShadowLabel.position = CGPoint(x: shadowOffset, y: -shadowOffset)
    }

    func setVisible(_ visible: Bool) {
        leftButton.isHidden = !visible
        rightButton.isHidden = !visible
        jumpButton.isHidden = !visible
        flipButton.isHidden = !visible
    }

    func updateButtons(jumpEnabled: Bool, flipEnabled: Bool) {
        jumpButton.setEnabled(jumpEnabled)
        flipButton.setEnabled(flipEnabled)
    }
}

