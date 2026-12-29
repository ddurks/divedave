// === Shared with divedave-ios Constants.swift — keep in sync. ===
// `tools/run-parity.sh` catches drift in DiveScorer + boost-window
// classification. The remaining values are stable; check the matching
// Swift declaration when changing any of them.
export const WIDTH = 1250;
// Reference world height; the FOV clamps to at least this (iOS Game.refHeight).
export const REF_HEIGHT = 1500;

// Kinematics in the fixed 1250-wide world — byte-identical to iOS (both engines
// set velocities directly). Gravity is the exception (engine-specific), below.
export const DAVE_SPEED = 352;
export const JUMP_VELOCITY = 704;
export const MAX_BOOST = 352;
export const DRAG = 0.94;
// The frame rate DRAG was tuned at: velocity.x keeps that fraction every 1/60 s.
export const DRAG_FPS = 60;

export const MIN_SPIN_VELOCITY = 100;
export const MAX_SPIN_VELOCITY = 550;
export const SPIN_UP_RATE = 300;
export const SPIN_UP_RATE_NEAR_MAX = 60;

export const BOOST_PERFECT_MS = 90;
export const BOOST_GOOD_MS = 175;
export const BOOST_OK_MS = 265;

export const MIN_STARS = 10;
export const MAX_STARS = 24;
export const MIN_CLOUDS = 4;
export const MAX_CLOUDS = 8;
export const MIN_BIRDS = 0;
export const MAX_BIRDS = 3;

// Atmosphere parallax depth: 0 = pinned to camera (deepest), 1 = full world-space.
export const STAR_PARALLAX = 0.3;
export const CLOUD_PARALLAX = 0.6;
export const BIRD_PARALLAX = 0.8;
export const PLANE_PARALLAX = 0.8;
export const UFO_PARALLAX = 1.0;

export const HIGH_SCORE_KEY = "highScore";

// Empty URL disables all leaderboard features (safe pre-deploy state).
// Populated by divedave-leaderboard/deploy.sh output — no trailing slash.
export const LEADERBOARD_URL = "https://divedave-leaderboard.drawvid.com";
export const LEADERBOARD_TOP_N = 10;
export const LEADERBOARD_NAME_MAX = 10;
// Request-signing secret (mirrors divedave-leaderboard/deploy.sh). Deters
// drive-by forged submissions only — the web bundle is public, so this is
// obscurity, not security.
export const LEADERBOARD_SECRET = "98b13b72c3f9ecf7a7c5ea69b9fdf7b1";
// === End shared block. ===

// Phaser Arcade gravity (px/s² at a fixed 60 Hz step). Engine-specific: iOS's
// SpriteKit value (Game.gravity ≈ 7.04) is NOT this number. 1 m = 200px.
export const GRAVITY = 1083;

function computeViewportHeight() {
  if (typeof window === "undefined") return REF_HEIGHT;
  const aspect = window.innerHeight / window.innerWidth;
  return Math.max(REF_HEIGHT, Math.round(WIDTH * aspect));
}
export const HEIGHT = computeViewportHeight();

export const BOARD_Y = REF_HEIGHT / 2 + 40;
export const PLATFORM_TOP_Y = 797;
export const PLATFORM_SECTION_START_Y = 897;
export const DAVE_SPAWN_Y = REF_HEIGHT / 3;

export const ANGULAR_DRAG = 150;
export const IDLE_DELAY = 1000;

export const TIMING_TINT_PERFECT = 0x57e857;
export const TIMING_TINT_GOOD = 0xffe14d;
export const TIMING_TINT_OK = 0xff7a33;

export const CLOUDMINSPEED = 35;
export const CLOUDMAXSPEED = 85;
export const BIRDMINSPEED = 50;
export const BIRDMAXSPEED = 200;

export const START_COLOR = 0xbed5ff;
export const MIDDLE_COLOR = 0x7da8e8;
export const END_COLOR = 0x201f4b;
