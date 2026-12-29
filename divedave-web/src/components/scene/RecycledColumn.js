import { HEIGHT } from "../../util/Constants.js";

// Clears a height marker (66 tall, anchored at its top) plus the camera shake.
const OFFSCREEN_MARGIN = 150;

// Stands in for an item at every `step` from startY up to (not including) endY,
// using only enough items to cover the screen: Phaser 4 doesn't cull off-screen
// objects, and a 500 m dive has thousands.
export class RecycledColumn {
  constructor(startY, endY, step, createItem, moveItem) {
    this.startY = startY;
    this.step = step;
    this.moveItem = moveItem;
    this.count = Math.ceil((endY - startY) / step);
    const poolSize = Math.min(
      this.count,
      Math.ceil((HEIGHT + 2 * OFFSCREEN_MARGIN) / step) + 1,
    );
    this.items = Array.from({ length: poolSize }, createItem);
    this.items.forEach((item, i) => moveItem(item, startY + i * step));
  }

  update(scrollY) {
    const poolSize = this.items.length;
    const first = Phaser.Math.Clamp(
      Math.floor((scrollY - OFFSCREEN_MARGIN - this.startY) / this.step),
      0,
      this.count - poolSize,
    );
    for (let i = first; i < first + poolSize; i++) {
      const item = this.items[i % poolSize];
      const y = this.startY + i * this.step;
      if (item.y !== y) this.moveItem(item, y);
    }
  }
}
