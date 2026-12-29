import {
  BIRDMAXSPEED,
  BIRDMINSPEED,
  BIRD_PARALLAX,
  CLOUDMAXSPEED,
  CLOUDMINSPEED,
  CLOUD_PARALLAX,
  HEIGHT,
  MAX_BIRDS,
  MAX_CLOUDS,
  MAX_STARS,
  MIN_BIRDS,
  MIN_CLOUDS,
  MIN_STARS,
  PLANE_PARALLAX,
  STAR_PARALLAX,
  UFO_PARALLAX,
  WIDTH,
} from "../../util/Constants.js";
import { getRandomInt } from "../../util/Utilities.js";

const ON_SCREEN_SEGMENT = 1000;
// Clears half of the largest cloud (256 × 1.5 / 2) plus the camera shake.
const OFFSCREEN_MARGIN = 210;
// Looser than OFFSCREEN_MARGIN, which also sets where items spawn: the largest
// cloud (192) plus a heavy shake on a tall phone (~45) passes 210.
const CULL_MARGIN = 250;

const Motion = {
  Stationary: "stationary",
  DriftRight: "driftRight",
  DriftLeft: "driftLeft",
};

// Mirrors divedave-ios Atmosphere. Three levels, going up: clouds/birds at the
// ground, planes in the middle, stars/ufos in space, split at middleY and endY.
// Every item keeps one levelY and moves past the camera at its layer's parallax
// rate: it sits mid-screen when the camera is level with it, and can only enter
// or leave by crossing a screen edge. Don't wrap items inside a world-Y band
// instead: the parallax carries them across the band's edges, which are often on
// screen, and they blink out in plain view.
export class Atmosphere {
  constructor(scene, cameraTop, cameraBottom, middleY, endY) {
    this.scene = scene;
    this.layers = Atmosphere.buildLayers(cameraTop, cameraBottom, middleY, endY);
    this.layers.forEach((layer) => this.spawnLayer(layer));
  }

  static buildLayers(cameraTop, cameraBottom, middleY, endY) {
    const layers = [];
    // A layer's span, cut down to what the camera can ever bring on screen.
    const add = (spanTop, spanBottom, config) => {
      const reach = (HEIGHT / 2 + OFFSCREEN_MARGIN) / config.parallax;
      const top = Math.max(spanTop, cameraTop - reach);
      const bottom = Math.min(spanBottom, cameraBottom + reach);
      if (top >= bottom) return;
      layers.push({ ...config, top, bottom, sprites: [] });
    };

    add(-Infinity, endY, {
      name: "stars",
      spriteKey: "star",
      animKey: "sparkle",
      animDelayRange: [0, 750],
      scaleRange: [0.75, 0.75],
      randomRotation: true,
      motion: Motion.Stationary,
      parallax: STAR_PARALLAX,
      depth: 1,
      countRange: [MIN_STARS, MAX_STARS],
      cap: 600,
      xPadding: 0,
    });

    add(middleY, Infinity, {
      name: "clouds",
      spriteKey: "cloud",
      frameRange: [0, 8],
      scaleRange: [0.75, 1.5],
      motion: Motion.DriftRight,
      speedRange: [CLOUDMINSPEED, CLOUDMAXSPEED],
      parallax: CLOUD_PARALLAX,
      depth: 0,
      countRange: [MIN_CLOUDS, MAX_CLOUDS],
      cap: 200,
      xPadding: 256,
    });

    add(middleY, Infinity, {
      name: "birds",
      spriteKey: "bird",
      animKey: "fly",
      animDelayRange: [0, 750],
      scaleRange: [1, 1],
      motion: Motion.DriftLeft,
      speedRange: [BIRDMINSPEED, BIRDMAXSPEED],
      parallax: BIRD_PARALLAX,
      depth: 0,
      countRange: [MIN_BIRDS, MAX_BIRDS],
      cap: 80,
      xPadding: 128,
    });

    add(endY, middleY, {
      name: "planes",
      spriteKey: "plane",
      scaleRange: [1, 1],
      motion: Motion.DriftLeft,
      speedRange: [BIRDMINSPEED, BIRDMAXSPEED],
      parallax: PLANE_PARALLAX,
      depth: 1,
      countRange: [MIN_BIRDS, MAX_BIRDS],
      cap: 80,
      xPadding: 128,
    });

    // Front-most atmosphere, mirroring iOS zPosition order, while staying
    // below the landscape (depth 2).
    add(-Infinity, endY, {
      name: "ufos",
      spriteKey: "ufo",
      scaleRange: [1, 1],
      motion: Motion.DriftLeft,
      speedRange: [BIRDMINSPEED, BIRDMAXSPEED],
      parallax: UFO_PARALLAX,
      depth: 1.9,
      countRange: [MIN_BIRDS, MAX_BIRDS],
      cap: 80,
      xPadding: 128,
    });

    return layers;
  }

  spawnLayer(layer) {
    const segment = ON_SCREEN_SEGMENT / layer.parallax;
    for (let top = layer.top; top < layer.bottom; top += segment) {
      const bottom = Math.min(top + segment, layer.bottom);
      const fullCount = getRandomInt(layer.countRange[0], layer.countRange[1]);
      const count = Math.round((fullCount * (bottom - top)) / segment);
      for (let i = 0; i < count; i++) {
        if (layer.sprites.length >= layer.cap) return;
        this.spawnEntity(layer, Phaser.Math.FloatBetween(top, bottom));
      }
    }
  }

  spawnEntity(layer, levelY) {
    const x = getRandomInt(-layer.xPadding, WIDTH + layer.xPadding);
    const sprite = this.scene.add
      .sprite(x, levelY, layer.spriteKey)
      .setDepth(layer.depth);

    const [scaleLow, scaleHigh] = layer.scaleRange;
    sprite.setScale(
      scaleLow === scaleHigh
        ? scaleLow
        : getRandomInt(scaleLow * 100, scaleHigh * 100) / 100,
    );

    if (layer.frameRange) {
      sprite.setFrame(getRandomInt(layer.frameRange[0], layer.frameRange[1]));
    }
    if (layer.randomRotation) {
      sprite.setRotation(Phaser.Math.FloatBetween(0, 2 * Math.PI));
    }
    if (layer.animKey) {
      const key = layer.animKey;
      this.scene.time.delayedCall(
        getRandomInt(layer.animDelayRange[0], layer.animDelayRange[1]),
        () => sprite.play(key),
      );
    }

    layer.sprites.push({
      sprite,
      levelY,
      halfWidth: sprite.displayWidth / 2,
      vx: Atmosphere.driftVelocity(layer),
    });
  }

  static driftVelocity(layer) {
    if (layer.motion === Motion.DriftRight) {
      return getRandomInt(layer.speedRange[0], layer.speedRange[1]);
    }
    if (layer.motion === Motion.DriftLeft) {
      return -getRandomInt(layer.speedRange[0], layer.speedRange[1]);
    }
    return 0;
  }

  update(scrollY, viewHeight, delta) {
    const cameraY = scrollY + viewHeight / 2;
    const dt = delta / 1000;

    for (const layer of this.layers) {
      for (const entity of layer.sprites) {
        if (layer.motion !== Motion.Stationary) {
          entity.sprite.x += entity.vx * dt;
          this.recycleHorizontal(layer, entity);
        }
        const offsetY = (entity.levelY - cameraY) * layer.parallax;
        entity.sprite.y = cameraY + offsetY;
        entity.sprite.visible =
          Math.abs(offsetY) < viewHeight / 2 + CULL_MARGIN;
      }
    }
  }

  recycleHorizontal(layer, entity) {
    const { sprite, halfWidth } = entity;
    const offRight =
      layer.motion === Motion.DriftRight && sprite.x >= WIDTH + halfWidth;
    const offLeft =
      layer.motion === Motion.DriftLeft && sprite.x + halfWidth < 0;
    if (!offRight && !offLeft) return;

    entity.levelY = Phaser.Math.FloatBetween(layer.top, layer.bottom);
    sprite.x = offRight ? -halfWidth * 4 : WIDTH + halfWidth * 4;
    entity.vx = Atmosphere.driftVelocity(layer);
    if (layer.frameRange) {
      sprite.setFrame(getRandomInt(layer.frameRange[0], layer.frameRange[1]));
    }
  }
}
