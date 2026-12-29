import CoreGraphics
import SpriteKit

struct PhysicsCategory: OptionSet {
    let rawValue: UInt32

    static let dave        = PhysicsCategory(rawValue: 1 << 0)
    static let springboard = PhysicsCategory(rawValue: 1 << 1)
}

enum Game {
    // === Shared with divedave-web Constants.js — keep in sync. ===
    // `tools/run-parity.sh` catches drift in DiveScorer + boost-window
    // classification. The remaining values are stable; check the matching
    // JS declaration when changing any of them.
    static let defaultWidth: CGFloat = 1250
    // Reference world height; the device-aspect FOV is clamped to at least this
    // (mirrors divedave-web REF_HEIGHT). 1 m = 200 units throughout.
    static let refHeight: CGFloat = 1500

    // Kinematics in the fixed 1250-wide world. Both engines set these as
    // velocities directly, so they are byte-identical to web. Gravity is the lone
    // exception (SpriteKit integrator ≠ Phaser) and stays platform-specific below.
    static let daveSpeed: CGFloat = 352
    static let jumpVelocity: CGFloat = 704
    static let maxBoost: CGFloat = 352
    static let drag: CGFloat = 0.94
    // The frame rate drag was tuned at: velocity.dx keeps that fraction every 1/60 s.
    static let dragFPS: CGFloat = 60

    static let minSpinVelocity: CGFloat = 100.0 * .pi / 180.0
    static let maxSpinVelocity: CGFloat = 550.0 * .pi / 180.0
    static let spinUpRate: CGFloat = 300.0 * .pi / 180.0
    static let spinUpRateNearMax: CGFloat = 60.0 * .pi / 180.0

    static let boostPerfectMs: Double = 90
    static let boostGoodMs: Double = 175
    static let boostOkMs: Double = 265

    static let minStars = 10
    static let maxStars = 24
    static let minClouds = 4
    static let maxClouds = 8
    static let minBirds = 0
    static let maxBirds = 3

    // Atmosphere parallax depth: 0 = pinned to camera (deepest), 1 = full world-space.
    static let starParallax: CGFloat = 0.3
    static let cloudParallax: CGFloat = 0.6
    static let birdParallax: CGFloat = 0.8
    static let planeParallax: CGFloat = 0.8
    static let ufoParallax: CGFloat = 1.0

    static let highScoreKey = "highScore"

    // Empty URL disables all leaderboard features (safe pre-deploy state).
    // Populated by divedave-leaderboard/deploy.sh output — no trailing slash.
    static let leaderboardURL = "https://divedave-leaderboard.drawvid.com"
    static let leaderboardTopN = 10
    static let leaderboardNameMax = 10
    // Request-signing secret (mirrors divedave-leaderboard/deploy.sh). Deters
    // drive-by forged submissions only — the web bundle is public, so this is
    // obscurity, not security.
    static let leaderboardSecret = "98b13b72c3f9ecf7a7c5ea69b9fdf7b1"
    // === End shared block. ===

    // SpriteKit-specific: applied by SKPhysicsWorld (≈150 pt/m, variable-substep
    // integrator), so NOT web's Phaser value (1083 px/s² at a fixed 60 Hz step).
    // 7.04 = the old 2 × 3.52 (3000/852): the world is now the fixed 1250-wide
    // space instead of per-device points, so velocities and gravity both scaled
    // by 3.52, preserving the prior trajectory feel.
    static let gravity: CGFloat = 7.04
    static let daveMass: CGFloat = 1.0

    static let defaultDaveHeight: CGFloat = 256
    static let defaultButtonHeight: CGFloat = 256

    // Reference ratio for the goal half-flip heuristic only (DiveScorer.goalHalfFlips,
    // parity-tested). No longer scales physics or layout.
    static let defaultHeight: CGFloat = 3000
    static let referenceScreenHeight: CGFloat = 852

    static let angularDrag: CGFloat = 0.9
    static let linearAngularDrag: CGFloat = 2.618

    // Phaser never reports a frame longer than this (its 5 fps minimum), so a
    // pause or stall can't spin Dave up further here than on web.
    static let maxFrameDuration: TimeInterval = 0.2

    static let cloudMinSpeed: CGFloat = 8
    static let cloudMaxSpeed: CGFloat = 20
    static let birdMinSpeed: CGFloat = 25
    static let birdMaxSpeed: CGFloat = 100

    static let customGreen = SKColor(red: 0/255, green: 128/255, blue: 0/255, alpha: 1.0)
    static let customRed = SKColor(red: 255/255, green: 0/255, blue: 0/255, alpha: 1.0)
    static let customYellow = SKColor(red: 255/255, green: 255/255, blue: 0/255, alpha: 1.0)
}
