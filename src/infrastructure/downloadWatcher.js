import fs from 'node:fs';
import path from 'node:path';

const IMAGE_EXT = /\.(png|jpe?g|webp)$/i;

/**
 * Wait for a NEW image file to appear in a folder (e.g. Downloads) after `since`.
 * Resolves with the file path once its size has stopped changing, or null if cancelled.
 */
export function waitForNewImage(dir, { since = Date.now(), pollMs = 1000, signal } = {}) {
  return new Promise((resolve) => {
    const seenSizes = new Map();

    const tick = () => {
      if (signal?.aborted) return finish(null);
      let files = [];
      try {
        files = fs
          .readdirSync(dir)
          .filter((f) => IMAGE_EXT.test(f))
          .map((f) => path.join(dir, f))
          .filter((f) => {
            try {
              return fs.statSync(f).mtimeMs >= since - 1000;
            } catch {
              return false;
            }
          });
      } catch {
        files = [];
      }

      for (const f of files) {
        const size = fs.statSync(f).size;
        if (size > 0 && seenSizes.get(f) === size) return finish(f); // stable for one poll -> download finished
        seenSizes.set(f, size);
      }
    };

    const timer = setInterval(tick, pollMs);
    const finish = (value) => {
      clearInterval(timer);
      resolve(value);
    };
    signal?.addEventListener('abort', () => finish(null));
    tick();
  });
}
