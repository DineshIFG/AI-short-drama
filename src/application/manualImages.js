import fs from 'node:fs';
import path from 'node:path';
import readline from 'node:readline';
import { copyToClipboard } from '../infrastructure/clipboard.js';
import { waitForNewImage } from '../infrastructure/downloadWatcher.js';
import { buildRefPrompt, buildShotImagePrompt, findReferenceImages, seriesRefsDir, REF_VIEWS } from './generateImages.js';

const SHOT_IMAGE_EXTS = ['.png', '.jpg', '.jpeg', '.webp'];
const hasImage = (baseNoExt) => SHOT_IMAGE_EXTS.some((e) => fs.existsSync(baseNoExt + e));

/** Move a file, also across drives (C: Downloads -> D: project). */
function moveFile(from, toNoExt) {
  const to = toNoExt + path.extname(from).toLowerCase().replace('.jpeg', '.jpg');
  fs.mkdirSync(path.dirname(to), { recursive: true });
  fs.copyFileSync(from, to);
  fs.unlinkSync(from);
  return to;
}

/** Wait for either a new download or a typed command (s = skip, q = quit). */
function waitForDownloadOrCommand(rl, downloadsDir) {
  const controller = new AbortController();
  return new Promise((resolve) => {
    const onLine = (line) => {
      const cmd = line.trim().toLowerCase();
      if (cmd === 's' || cmd === 'q') {
        cleanup();
        resolve({ command: cmd });
      }
    };
    const cleanup = () => {
      rl.off('line', onLine);
      controller.abort();
    };
    rl.on('line', onLine);
    waitForNewImage(downloadsDir, { since: Date.now(), signal: controller.signal }).then((file) => {
      if (!file) return;
      cleanup();
      resolve({ file });
    });
  });
}

/**
 * Use case: semi-manual image creation with any free web image tool.
 * For each missing reference / shot image: copy the prompt to the clipboard, show which reference
 * images to upload, then wait for the downloaded image and file it in the right place.
 */
export async function runManualImages({ episodeDir, series, prompts, shotIds, force = false, outputDir, downloadsDir, log = console.log }) {
  if (!fs.existsSync(downloadsDir)) throw new Error(`Downloads folder not found: ${downloadsDir} (set DOWNLOADS_DIR in .env)`);

  const chars = new Map(series.characters.map((c) => [c.id, c]));
  const selected = shotIds?.length ? prompts.filter((p) => shotIds.includes(p.shot_id)) : prompts;
  const missing = (shotIds || []).filter((id) => !prompts.some((p) => p.shot_id === id));
  if (missing.length) throw new Error(`unknown shot id(s): ${missing.join(', ')}`);

  const charIdsOf = (p) => p.reference_images.map((r) => r.replace(/^refs\//, '').replace(/\/$/, ''));

  // 1) Character references first: every shot depends on them for consistency.
  const tasks = [];
  const neededChars = [...new Set(selected.flatMap(charIdsOf))].filter((id) => chars.has(id));
  for (const id of neededChars) {
    if (findReferenceImages({ outputDir, seriesId: series.id, episodeDir, characterId: id }).length) continue;
    tasks.push({
      label: `REFERENCE ${chars.get(id).name}`,
      prompt: `Generate an image. ${buildRefPrompt(chars.get(id), 'front', false)}`,
      uploads: [],
      target: path.join(seriesRefsDir(outputDir, series.id, id), 'front'),
    });
  }

  // 2) Shot images that do not exist yet.
  for (const p of selected) {
    const target = path.join(episodeDir, 'shots', p.shot_id);
    if (hasImage(target) && !force) continue;
    tasks.push({
      label: `${p.shot_id} (${p.kind}, ${p.duration_s}s)`,
      shot: p,
      target,
    });
  }

  if (!tasks.length) {
    log('Nothing to do: all reference and shot images already exist (use --force to redo shots).');
    return { done: 0, skipped: 0, total: 0 };
  }

  return runTasks({ tasks, prompts: selected, chars, charIdsOf, series, episodeDir, outputDir, downloadsDir, log });
}

/** Shared loop: clipboard -> wait for download -> file it. */
async function runTasks({ tasks, chars, charIdsOf, series, episodeDir, outputDir, downloadsDir, log }) {
  log(`\n${tasks.length} image(s) to make. Open your free image tool in the browser (for example ideogram.ai or chatgpt.com).`);
  log(`Watching for downloads in: ${downloadsDir}`);
  log('For each step: paste the prompt (already copied), upload the listed reference images, download the result.');
  log('Type  s + Enter  to skip a step,  q + Enter  to stop.\n');

  const rl = readline.createInterface({ input: process.stdin });
  let done = 0;
  let skipped = 0;

  try {
    for (const [i, task] of tasks.entries()) {
      // Shot prompts are built here, after earlier steps may have created the references.
      if (task.shot) {
        const ids = charIdsOf(task.shot);
        task.uploads = ids.flatMap((id) => findReferenceImages({ outputDir, seriesId: series.id, episodeDir, characterId: id }));
        const names = ids.filter((id) => task.uploads.some((f) => f.includes(`${path.sep}${id}${path.sep}`))).map((id) => chars.get(id)?.name ?? id);
        task.prompt = `Generate an image. ${buildShotImagePrompt(task.shot, names)}`;
      }

      log(`=== [${i + 1}/${tasks.length}] ${task.label} ===`);
      const copied = await copyToClipboard(task.prompt);
      if (copied) log('Prompt copied to clipboard - paste it into the image tool.');
      else log(`Copy this prompt:\n\n${task.prompt}\n`);
      if (task.uploads.length) {
        log('Upload these reference images with the prompt:');
        for (const f of task.uploads) log(`  ${f}`);
      }
      log('Waiting for the downloaded image...');

      const result = await waitForDownloadOrCommand(rl, downloadsDir);
      if (result.command === 'q') {
        log('Stopped.');
        break;
      }
      if (result.command === 's') {
        log('Skipped.\n');
        skipped += 1;
        continue;
      }
      const saved = moveFile(result.file, task.target);
      log(`Saved ${path.relative(process.cwd(), saved)}\n`);
      done += 1;
    }
  } finally {
    rl.close();
  }

  return { done, skipped, total: tasks.length };
}

/**
 * Use case: add one more reference angle for a character (e.g. three_quarter) with a free web tool.
 * The existing references are listed for upload so the new angle matches the same face.
 */
export async function runManualRef({ series, characterId, view = 'three_quarter', force = false, outputDir, downloadsDir, log = console.log }) {
  if (!fs.existsSync(downloadsDir)) throw new Error(`Downloads folder not found: ${downloadsDir} (set DOWNLOADS_DIR in .env)`);
  const c = series.characters.find((x) => x.id === characterId);
  if (!c) throw new Error(`character "${characterId}" not in the bible. Ids: ${series.characters.map((x) => x.id).join(', ')}`);
  if (!REF_VIEWS[view]) throw new Error(`--view must be one of: ${Object.keys(REF_VIEWS).join(', ')}`);

  const target = path.join(seriesRefsDir(outputDir, series.id, c.id), view);
  if (hasImage(target) && !force) {
    log(`${c.name} already has a ${view} reference (use --force to replace it).`);
    return { done: 0, skipped: 0, total: 0 };
  }
  const existing = findReferenceImages({ outputDir, seriesId: series.id, characterId: c.id });
  const tasks = [
    {
      label: `REFERENCE ${c.name} (${view})`,
      prompt: `Generate an image. ${buildRefPrompt(c, view, existing.length > 0)}`,
      uploads: existing,
      target,
    },
  ];
  return runTasks({ tasks, chars: new Map(), charIdsOf: () => [], series, outputDir, downloadsDir, log });
}
