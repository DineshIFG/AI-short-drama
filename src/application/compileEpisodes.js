import fs from 'node:fs';
import path from 'node:path';
import { resolveFfmpeg, runFfmpeg } from '../infrastructure/ffmpeg.js';
import { slugify } from '../utils/json.js';

export const compilationsDir = (outputDir, seriesId) => path.join(outputDir, seriesId, 'compilations');

/**
 * Use case: several rendered episodes -> one "full story" video for YouTube.
 *  - vertical  (1080x1920): the episodes back to back
 *  - landscape (1920x1080): the vertical video centred on a blurred copy of itself (normal YouTube player)
 * No new AI clips are needed, so a full story costs no credits.
 */
export async function compileEpisodes({ episodeDirs, outputDir, seriesId, title, formats = ['vertical', 'landscape'], log = console.log }) {
  const finals = episodeDirs.map((d) => path.join(d, 'final.mp4'));
  const missing = finals.filter((f) => !fs.existsSync(f));
  if (missing.length) throw new Error(`render these episodes first: ${missing.map((f) => path.basename(path.dirname(f))).join(', ')}`);
  if (finals.length < 2) throw new Error('pick at least 2 episodes');

  const ffmpeg = await resolveFfmpeg();
  const dir = compilationsDir(outputDir, seriesId);
  fs.mkdirSync(dir, { recursive: true });
  const stamp = new Date().toISOString().slice(0, 16).replace(/[-:T]/g, '');
  const base = `${stamp}-${slugify(title || 'full-story', 40)}`;
  const work = path.join(dir, `.work-${base}`);
  fs.mkdirSync(work, { recursive: true });

  try {
    // 1) Join. Episodes are rendered with identical settings, so the inputs are normalised once and joined by filter
    //    (robust even if one episode was rendered by an older version with slightly different settings).
    log(`Joining ${finals.length} episodes...`);
    const vertical = path.join(dir, `${base}-vertical.mp4`);
    const inputs = finals.flatMap((f) => ['-i', f]);
    const norm = finals
      .map((_, i) => `[${i}:v]scale=1080:1920:force_original_aspect_ratio=decrease,pad=1080:1920:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=30[v${i}];[${i}:a]aresample=48000,aformat=channel_layouts=stereo[a${i}]`)
      .join(';');
    const concat = `${finals.map((_, i) => `[v${i}][a${i}]`).join('')}concat=n=${finals.length}:v=1:a=1[v][a]`;
    await runFfmpeg(ffmpeg, [
      ...inputs,
      '-filter_complex', `${norm};${concat}`,
      '-map', '[v]', '-map', '[a]',
      '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart',
      vertical,
    ]);
    const files = [];
    if (formats.includes('vertical')) files.push(vertical);

    // 2) Landscape version for the normal YouTube player: blurred, darkened background + the vertical video in the middle.
    if (formats.includes('landscape')) {
      log('Making the 16:9 version for YouTube...');
      const landscape = path.join(dir, `${base}-landscape.mp4`);
      const vf =
        '[0:v]split[a][b];' +
        '[a]scale=480:270:force_original_aspect_ratio=increase,crop=480:270,boxblur=12:2,eq=brightness=-0.12,scale=1920:1080[bg];' +
        '[b]scale=-2:1080[fg];[bg][fg]overlay=(W-w)/2:0,setsar=1[v]';
      await runFfmpeg(ffmpeg, [
        '-i', vertical,
        '-filter_complex', vf,
        '-map', '[v]', '-map', '0:a',
        '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '21', '-pix_fmt', 'yuv420p',
        '-c:a', 'copy', '-movflags', '+faststart',
        landscape,
      ]);
      files.push(landscape);
    }
    if (!formats.includes('vertical')) fs.unlinkSync(vertical);
    log(`Done: ${files.map((f) => path.basename(f)).join(', ')}`);
    return { files };
  } finally {
    fs.rmSync(work, { recursive: true, force: true });
  }
}

export function listCompilations(outputDir, seriesId) {
  const dir = compilationsDir(outputDir, seriesId);
  if (!fs.existsSync(dir)) return [];
  return fs
    .readdirSync(dir)
    .filter((f) => f.endsWith('.mp4'))
    .map((name) => {
      const file = path.join(dir, name);
      const st = fs.statSync(file);
      return { name, file, bytes: st.size, createdAt: st.mtime.toISOString(), orientation: name.endsWith('-landscape.mp4') ? 'landscape' : 'vertical' };
    })
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
}
