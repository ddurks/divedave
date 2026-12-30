import { HEIGHT, LEADERBOARD_URL, WIDTH } from "../util/Constants.js";
import { GameState } from "../util/GameState.js";
import { LeaderboardClient } from "../util/LeaderboardClient.js";
import { fadeOutScene, makeRoundedButton } from "../util/Utilities.js";
import { MenuDave } from "../components/menu/MenuDave.js";

const APP_STORE_URL = "https://apps.apple.com/us/app/dive-dave/id6781949245";

export class MainMenuScene extends Phaser.Scene {
  constructor() {
    super("MainMenu");
  }

  preload() {
    this.load.spritesheet("dave", "assets/divedave-spritesheet-extruded.png", {
      frameWidth: 256,
      frameHeight: 256,
      margin: 1,
      spacing: 2,
    });
    this.load.image("cover", "assets/cover.png");
    this.load.image("panel", "assets/panel.png");
    this.load.image("controls-help", "assets/controls-help.png");
    this.load.image("controls", "assets/controls.png");
    this.load.image("arcade", "assets/arcade.png");
    this.load.image("challenge", "assets/challenge.png");
    this.load.image("sign", "assets/sign.png");
    this.load.svg("appstore-badge", "assets/appstore-badge.svg", { scale: 8 });
    this.load.bitmapFont(
      "drawvid-handwriting-black",
      "assets/fonts/drawvid-handwriting-black.png",
      "assets/fonts/drawvid-handwriting-black.xml"
    );
    this.load.bitmapFont(
      "drawvid-handwriting-green",
      "assets/fonts/drawvid-handwriting-green.png",
      "assets/fonts/drawvid-handwriting-green.xml"
    );
    this.load.bitmapFont(
      "drawvid-handwriting-red",
      "assets/fonts/drawvid-handwriting-red.png",
      "assets/fonts/drawvid-handwriting-red.xml"
    );
  }

  displayInstructions() {
    if (this.instructionsGroup) return;
    // Same illustrated splash as mobile: the controls image has transparent
    // margins, so the panel border frames it (matches the iOS layout).
    const panel = this.add
      .image(WIDTH / 2, HEIGHT / 2 - 45, "panel")
      .setScrollFactor(0)
      .setDepth(20);
    const controls = this.add
      .image(WIDTH / 2, HEIGHT / 2 - 45, "controls")
      .setScrollFactor(0)
      .setDepth(21);
    // Full-screen catcher above the splash: any tap dismisses it (and blocks
    // taps from reaching the menu buttons underneath), matching mobile.
    const dismiss = this.add
      .zone(0, 0, WIDTH, HEIGHT)
      .setOrigin(0)
      .setScrollFactor(0)
      .setDepth(22)
      .setInteractive();
    dismiss.on("pointerdown", () => this.hideInstructions());
    this.instructionsGroup = [dismiss, controls, panel];
  }

  hideInstructions() {
    if (!this.instructionsGroup) return;
    this.instructionsGroup.forEach((o) => o.destroy());
    this.instructionsGroup = null;
  }

  displayLeaderboard() {
    if (this.leaderboardGroup) return;
    this.leaderboardTab = "web";
    const panelY = HEIGHT / 2 - 45;
    // Tapping outside the panel dismisses; the panel zone below swallows taps
    // (and drives drag-scrolling), and the tabs sit above everything.
    const dismiss = this.add
      .zone(0, 0, WIDTH, HEIGHT)
      .setOrigin(0)
      .setScrollFactor(0)
      .setDepth(24)
      .setInteractive();
    // Closes on release: closing on press would let the same tap's release land
    // on the App Store badge underneath.
    dismiss.on("pointerdown", () =>
      dismiss.once("pointerup", () => this.hideLeaderboard()),
    );
    const panel = this.add
      .image(WIDTH / 2, panelY, "panel")
      .setScrollFactor(0)
      .setDepth(25);
    const panelBlock = this.add
      .zone(
        panel.x - panel.displayWidth / 2,
        panel.y - panel.displayHeight / 2,
        panel.displayWidth,
        panel.displayHeight,
      )
      .setOrigin(0)
      .setScrollFactor(0)
      .setDepth(25)
      .setInteractive();
    panelBlock.on("pointerdown", (pointer) => {
      this.leaderboardDragStartY = pointer.y;
      this.leaderboardScrollStartY = this.leaderboardRowContainer.y;
    });
    panelBlock.on("pointerup", (pointer) => {
      if (this.leaderboardDragStartY === null) return;
      if (Math.abs(pointer.y - this.leaderboardDragStartY) > 12) return;
      const y = pointer.y - this.leaderboardRowContainer.y;
      const row = this.leaderboardRows.find(
        ({ name }) => name.visible && Math.abs(name.y - y) < 45,
      );
      if (row) this.tapLeaderboardRow(row);
    });
    const title = this.add
      .bitmapText(WIDTH / 2, panelY - 390, "drawvid-handwriting-green", "leaderboard", 120)
      .setOrigin(0.5)
      .setScrollFactor(0)
      .setDepth(26);
    const webTab = makeRoundedButton(
      this,
      WIDTH / 2 - 130,
      panelY - 255,
      "web",
    );
    const iosTab = makeRoundedButton(
      this,
      WIDTH / 2 + 130,
      panelY - 255,
      "ios",
    );
    webTab.on("pointerdown", () => this.setLeaderboardTab("web"));
    iosTab.on("pointerdown", () => this.setLeaderboardTab("ios"));
    this.leaderboardTabs = { web: webTab, ios: iosTab };

    this.leaderboardViewport = {
      left: panel.x - panel.displayWidth / 2 + 120,
      right: panel.x + panel.displayWidth / 2 - 120,
      top: panelY - 190,
      // Just inside the panel art's inner frame (the checkered border is thick).
      // Rows below this are culled (cullLeaderboardRows), not clipped.
      bottom: panelY + 452,
    };
    // No geometry mask: Phaser 4's renderer ignores container.setMask here, so
    // rows are culled manually (cullLeaderboardRows) — any row not fully inside
    // the panel band is hidden rather than clipped.
    this.leaderboardRowContainer = this.add.container(0, 0).setDepth(26);
    this.leaderboardMaxScroll = 0;
    this.leaderboardDragStartY = null;

    this.leaderboardPointerMove = (pointer) => {
      if (this.leaderboardDragStartY === null || !pointer.isDown) return;
      this.scrollLeaderboardTo(
        this.leaderboardScrollStartY + pointer.y - this.leaderboardDragStartY,
      );
    };
    this.leaderboardPointerUp = () => {
      this.leaderboardDragStartY = null;
    };
    this.leaderboardWheel = (pointer, over, deltaX, deltaY) => {
      this.scrollLeaderboardTo(this.leaderboardRowContainer.y - deltaY);
    };
    this.input.on("pointermove", this.leaderboardPointerMove);
    this.input.on("pointerup", this.leaderboardPointerUp);
    this.input.on("wheel", this.leaderboardWheel);

    this.leaderboardGroup = [
      dismiss,
      panel,
      panelBlock,
      title,
      webTab,
      iosTab,
      this.leaderboardRowContainer,
    ];
    this.updateLeaderboardTabAlpha();
    this.leaderboardLoading = !GameState.leaderboardTop;
    this.renderLeaderboardRows();
    if (this.leaderboardLoading) {
      LeaderboardClient.refreshTop().then(() => {
        this.leaderboardLoading = false;
        if (this.leaderboardGroup) this.renderLeaderboardRows();
      });
    }
  }

  scrollLeaderboardTo(y) {
    this.leaderboardRowContainer.y = Phaser.Math.Clamp(
      y,
      -this.leaderboardMaxScroll,
      0,
    );
    this.cullLeaderboardRows();
  }

  cullLeaderboardRows() {
    const viewport = this.leaderboardViewport;
    const offset = this.leaderboardRowContainer.y;
    const halfRow = 45;
    this.leaderboardRowContainer.list.forEach((child) => {
      const worldY = offset + child.y;
      child.setVisible(
        worldY - halfRow >= viewport.top && worldY + halfRow <= viewport.bottom,
      );
    });
  }

  setLeaderboardTab(platform) {
    if (this.leaderboardTab === platform) return;
    this.leaderboardTab = platform;
    this.updateLeaderboardTabAlpha();
    this.renderLeaderboardRows();
  }

  updateLeaderboardTabAlpha() {
    this.leaderboardTabs.web.setAlpha(this.leaderboardTab === "web" ? 1 : 0.55);
    this.leaderboardTabs.ios.setAlpha(this.leaderboardTab === "ios" ? 1 : 0.55);
  }

  renderLeaderboardRows() {
    this.leaderboardRowContainer.removeAll(true);
    this.leaderboardRowContainer.y = 0;
    this.leaderboardMaxScroll = 0;
    this.leaderboardRows = [];
    this.leaderboardRowToReport = null;
    const viewport = this.leaderboardViewport;
    const top = GameState.leaderboardTop;
    const entries = top ? top[this.leaderboardTab] || [] : null;
    if (!entries || !entries.length) {
      const missingMessage = this.leaderboardLoading
        ? "loading..."
        : "scores unavailable";
      this.leaderboardRowContainer.add(
        this.add
          .bitmapText(
            (viewport.left + viewport.right) / 2,
            viewport.top + 150,
            "drawvid-handwriting-black",
            entries ? "no scores yet" : missingMessage,
            80,
          )
          .setOrigin(0.5)
          .setScrollFactor(0)
          .setAlpha(0.6),
      );
      return;
    }
    const rowStep = 98;
    entries.forEach((entry, i) => {
      const y = viewport.top + 55 + i * rowStep;
      const name = this.add
        .bitmapText(viewport.left, y, "drawvid-handwriting-green", "", 80)
        .setOrigin(0, 0.5)
        .setScrollFactor(0);
      const score = this.add
        .bitmapText(viewport.right, y, "drawvid-handwriting-red", entry.score, 80)
        .setOrigin(1, 0.5)
        .setScrollFactor(0);
      const nameScoreGap = 30;
      const maxNameWidth =
        viewport.right - viewport.left - score.width - nameScoreGap;
      const row = { entry, rank: i + 1, name, maxNameWidth };
      this.setLeaderboardRowText(row, entry.name);
      this.leaderboardRows.push(row);
      this.leaderboardRowContainer.add([name, score]);
    });
    const hintY = viewport.top + 55 + entries.length * rowStep;
    this.leaderboardRowContainer.add(
      this.add
        .bitmapText(
          (viewport.left + viewport.right) / 2,
          hintY,
          "drawvid-handwriting-black",
          "tap a name to report it",
          56,
        )
        .setOrigin(0.5)
        .setScrollFactor(0)
        .setAlpha(0.6),
    );
    const contentBottom = hintY + 45;
    this.leaderboardMaxScroll = Math.max(0, contentBottom - viewport.bottom);
    this.cullLeaderboardRows();
  }

  setLeaderboardRowText(row, text, font = "drawvid-handwriting-green") {
    row.name.setFont(font).setText(row.rank + ". " + text).setScale(1);
    row.name.setScale(Math.min(1, row.maxNameWidth / row.name.width));
  }

  async tapLeaderboardRow(row) {
    const red = "drawvid-handwriting-red";
    const previous = this.leaderboardRowToReport;
    if (previous !== row) {
      if (previous) this.setLeaderboardRowText(previous, previous.entry.name);
      this.leaderboardRowToReport = row;
      this.setLeaderboardRowText(row, "report name?", red);
      return;
    }
    this.leaderboardRowToReport = null;
    this.setLeaderboardRowText(row, "sending...", red);
    const sent = await LeaderboardClient.report(this.leaderboardTab, row.entry);
    if (!row.name.active) return;
    this.setLeaderboardRowText(row, sent ? "reported" : "not sent", red);
  }

  hideLeaderboard() {
    if (!this.leaderboardGroup) return;
    this.input.off("pointermove", this.leaderboardPointerMove);
    this.input.off("pointerup", this.leaderboardPointerUp);
    this.input.off("wheel", this.leaderboardWheel);
    this.leaderboardGroup.forEach((o) => o.destroy());
    this.leaderboardGroup = null;
  }

  create() {
    this.starting = false;
    this.events.once("shutdown", () => {
      this.leaderboardGroup = null;
    });
    this.input.keyboard.on("keydown", this.handleKey, this);
    const cover = this.add.image(WIDTH / 2, HEIGHT / 2 - 250, "cover");
    cover.setScale(1.5);
    const instructions = this.add
      .image(WIDTH - 100, 100, "controls-help")
      .setOrigin(0.5)
      .setScale(0.5);
    instructions
      .setInteractive({ useHandCursor: true })
      .on("pointerdown", () => {
        this.pressButton(instructions, () => this.displayInstructions());
      });
    const startText = this.add
      .image(WIDTH / 2 + 200, HEIGHT / 2 + 250, "arcade")
      .setOrigin(0.5)
      .setScale(0.5);
    startText.setInteractive({ useHandCursor: true }).on("pointerdown", () => {
      GameState.challengeMode = false;
      this.pressButton(startText, () => this.clickStart(this));
    });
    const startChallengeText = this.add
      .image(WIDTH / 2 - 200, HEIGHT / 2 + 250, "challenge")
      .setOrigin(0.5)
      .setScale(0.5);
    startChallengeText
      .setInteractive({ useHandCursor: true })
      .on("pointerdown", () => {
        GameState.challengeMode = true;
        this.pressButton(startChallengeText, () => this.clickStart(this));
      });
    if (GameState.highScore > 0) {
      this.add
        .image(125, 110, "sign")
        .setRotation(Math.PI)
        .setDepth(23)
        .setScrollFactor(0);
      this.add
        .bitmapText(125, 60, "drawvid-handwriting-black", "YOUR CHALLENGE", 20)
        .setOrigin(0.5)
        .setScrollFactor(0)
        .setDepth(24)
        .setActive(false);
      this.add
        .bitmapText(125, 90, "drawvid-handwriting-black", "HIGH SCORE", 30)
        .setOrigin(0.5)
        .setScrollFactor(0)
        .setDepth(24)
        .setActive(false);
      this.add
        .bitmapText(125, 150, "drawvid-handwriting-black", GameState.highScore, 50)
        .setOrigin(0.5)
        .setScrollFactor(0)
        .setDepth(24)
        .setActive(false);
    }

    const appStoreBadge = this.add
      .image(WIDTH / 2, HEIGHT - 130, "appstore-badge")
      .setScale(0.5);
    appStoreBadge.setInteractive({ useHandCursor: true }).on("pointerup", () => {
      // pointerup, not pointerdown: iOS Safari only grants the user activation
      // window.open needs on touchend. And no "noopener" feature string — it
      // would make window.open return null even on success, breaking the
      // blocked-popup fallback below.
      const appStoreTab = window.open(APP_STORE_URL, "_blank");
      if (!appStoreTab) window.location.href = APP_STORE_URL;
    });

    if (LEADERBOARD_URL) {
      if (!GameState.leaderboardTop) LeaderboardClient.refreshTop();
      makeRoundedButton(
        this,
        WIDTH / 2,
        70,
        "leaderboard",
        0,
        40,
        0xffffff,
        "drawvid-handwriting-black",
      ).on("pointerdown", () => this.displayLeaderboard());
    }

    this.menuDave = new MenuDave(this, {
      // Feet sit at the frame's bottom edge; a half-frame (128 at scale 1) up
      // puts his bottom edge flush with the bottom of the screen.
      y: HEIGHT - 128,
      leftBound: 150,
      rightBound: WIDTH - 150,
      scale: 1,
    });

    if (GameState.showLeaderboardOnLoad) {
      GameState.showLeaderboardOnLoad = false;
      this.displayLeaderboard();
    }
  }

  update(time, delta) {
    if (this.menuDave) this.menuDave.update(delta);
  }

  handleKey(e) {
    if (e.code === "Enter") {
      GameState.challengeMode = true;
      this.clickStart(this);
    }
  }

  pressButton(button, action) {
    const base = button.scaleX;
    this.tweens.chain({
      targets: button,
      tweens: [
        { scaleX: base * 1.25, scaleY: base * 1.25, duration: 500 },
        { scaleX: base, scaleY: base, duration: 500 },
      ],
      onComplete: action,
    });
  }

  clickStart(scene) {
    if (this.starting) return;
    this.starting = true;
    // First dive of either mode is a fixed 3 m opener (matches iOS). Arcade then
    // randomises height on each subsequent dive (resetScene); challenge ramps.
    fadeOutScene("DiveScene", scene, 1500);
  }
}
