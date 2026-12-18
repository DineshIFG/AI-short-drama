import fs from 'node:fs';
import path from 'node:path';

const IMAGE_EXT = /\.(png|jpe?g|webp)$/i;
const EXT_FOR_MIME = { 'image/png': '.png', 'image/jpeg': '.jpg', 'image/webp': '.webp' };

export const REF_VIEWS = {
  front: 'front view, looking straight at the camera, neutral expression',
  three_quarter: 'three-quarter view, head turned 45 degrees, relaxed neutral expression',
  profile: 'side profile view, 90 degrees, neutral expression',
};

/** Series-level folder for character reference images (shared by every episode). */
export const seriesRefsDir = (outputDir, seriesId, characterId) => path.join(outputDir, seriesId, 'refs', characterId);

function listImages(dir) {
  if (!fs.existsSync(dir)) return [];
  return fs
    .readdirSync(dir)
    .filter((f) => IMAGE_EXT.test(f))
    .sort()
    .map((f) => path.join(dir, f));
}

/** Reference images for a character: episode refs first, then series refs. Max 3 per character. */
export function findReferenceImages({ outputDir, seriesId, episodeDir, characterId }) {
  const files = [
    ...(episodeDir ? listImages(path.join(episodeDir, 'refs', characterId)) : []),
    ...listImages(seriesRefsDir(outputDir, seriesId, characterId)),
  ];
  return files.slice(0, 3);
}

export function buildRefPrompt(c, view, hasExistingRef) {
  return [
    `Character reference photo, ${REF_VIEWS[view]}.`,
    'Plain medium-grey studio background, soft even lighting, photorealistic, natural skin texture.',
    `${c.name}: ${c.visual}, wearing ${c.wardrobe}.`,
    'Head and shoulders, vertical 9:16, no text.',
    hasExistingRef ? `The attached image(s) show ${c.name}. Keep exactly the same face, hair and clothing.` : '',
  ]
    .filter(Boolean)
    .join(' ');
}

export function buildShotImagePrompt(p, referenceNames) {
  return [
    referenceNames.length
      ? `The attached reference images show ${referenceNames.join(' and ')}. Keep their faces, hair and clothing exactly the same as in the references.`
      : '',
    p.image_prompt,
    `Avoid: ${p.negative_prompt}.`,
  ]
    .filter(Boolean)
    .join('\n');
}

function saveImage(fileWithoutExt, result) {
  const file = fileWithoutExt + (EXT_FOR_MIME[result.mimeType] || '.png');
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, result.bytes);
  return file;
}

/**
 * Use case: create one reference image for a character from the series bible.
 */
export async function generateCharacterRef({ series, characterId, view = 'front', imageProvider, outputDir, log = console.log }) {
  const c = series.characters.find((x) => x.id === characterId);
  if (!c) throw new Error(`character "${characterId}" not in the bible. Ids: ${series.characters.map((x) => x.id).join(', ')}`);
  if (!REF_VIEWS[view]) throw new Error(`--view must be one of: ${Object.keys(REF_VIEWS).join(', ')}`);

  const existing = findReferenceImages({ outputDir, seriesId: series.id, characterId });
  const prompt = buildRefPrompt(c, view, existing.length > 0);

  log(`Generating ${view} reference for ${c.name}${existing.length ? ` (using ${existing.length} existing ref)` : ''}...`);
  const result = await imageProvider.generate({ prompt, referenceFiles: existing });
  const file = saveImage(path.join(seriesRefsDir(outputDir, series.id, c.id), view), result);
  return { file, model: result.model };
}

/**
 * Use case: generate shot images for an episode from prompts.json, with character references attached.
 */
export async function generateShotImages({ episodeDir, series, prompts, shotIds, force = false, imageProvider, outputDir, log = console.log }) {
  const wanted = shotIds?.length ? prompts.filter((p) => shotIds.includes(p.shot_id)) : prompts;
  const missing = (shotIds || []).filter((id) => !prompts.some((p) => p.shot_id === id));
  if (missing.length) throw new Error(`unknown shot id(s): ${missing.join(', ')}`);

  const chars = new Map(series.characters.map((c) => [c.id, c]));
  const results = [];

  for (const p of wanted) {
    const base = path.join(episodeDir, 'shots', p.shot_id);
    const already = ['.png', '.jpg', '.webp'].map((e) => base + e).find((f) => fs.existsSync(f));
    if (already && !force) {
      log(`${p.shot_id}: exists, skipped (use --force to redo)`);
      results.push({ shot: p.shot_id, file: already, skipped: true });
      continue;
    }

    const charIds = p.reference_images.map((r) => r.replace(/^refs\//, '').replace(/\/$/, ''));
    const refFiles = [];
    const names = [];
    const warnings = [];
    for (const id of charIds) {
      const files = findReferenceImages({ outputDir, seriesId: series.id, episodeDir, characterId: id });
      if (files.length) {
        refFiles.push(...files);
        names.push(chars.get(id)?.name ?? id);
      } else {
        warnings.push(`  warning: no reference image for "${id}" - run: node src/cli.js ref --series <bible> --character ${id}`);
      }
    }

    const prompt = buildShotImagePrompt(p, names);

    log(`${p.shot_id}: generating${refFiles.length ? ` with ${refFiles.length} reference image(s)` : ''}...`);
    for (const w of warnings) log(w);
    try {
      const result = await imageProvider.generate({ prompt, referenceFiles: refFiles });
      const file = saveImage(base, result);
      log(`  saved ${path.relative(process.cwd(), file)} (${result.model})`);
      results.push({ shot: p.shot_id, file, model: result.model });
    } catch (err) {
      log(`  ${p.shot_id} failed: ${err.message}`);
      results.push({ shot: p.shot_id, error: err.message });
    }
  }
  return results;
}
