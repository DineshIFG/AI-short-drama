import { spawn } from 'node:child_process';

/** ffmpeg binary: FFMPEG_PATH, else the bundled ffmpeg-static binary, else "ffmpeg" on PATH. */
export async function resolveFfmpeg() {
  if (process.env.FFMPEG_PATH) return process.env.FFMPEG_PATH;
  try {
    const mod = await import('ffmpeg-static');
    if (mod.default) return mod.default;
  } catch {
    /* fall through */
  }
  return 'ffmpeg';
}

/** Run ffmpeg; rejects with the tail of stderr so errors are readable. */
export function runFfmpeg(bin, args, { cwd } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(bin, ['-hide_banner', '-loglevel', 'error', '-y', ...args], { cwd, windowsHide: true });
    let stderr = '';
    child.stderr.on('data', (d) => {
      stderr = (stderr + d.toString()).slice(-4000);
    });
    child.on('error', (err) =>
      reject(new Error(`could not start ffmpeg (${bin}): ${err.message}. Run "npm install" or set FFMPEG_PATH in .env`))
    );
    child.on('close', (code) => (code === 0 ? resolve() : reject(new Error(`ffmpeg failed (exit ${code}):\n${stderr.trim()}`))));
  });
}

/**
 * Duration (s) and whether the file has an audio stream, read from "ffmpeg -i" output
 * (ffmpeg-static ships without ffprobe).
 */
export function probeMedia(bin, file) {
  return new Promise((resolve, reject) => {
    const child = spawn(bin, ['-hide_banner', '-i', file], { windowsHide: true });
    let stderr = '';
    child.stderr.on('data', (d) => {
      stderr += d.toString();
    });
    child.on('error', (err) => reject(new Error(`could not start ffmpeg (${bin}): ${err.message}`)));
    child.on('close', () => {
      const m = stderr.match(/Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)/);
      const duration = m ? Number(m[1]) * 3600 + Number(m[2]) * 60 + Number(m[3]) : null;
      resolve({ duration, hasAudio: /Stream #.*Audio:/.test(stderr), hasVideo: /Stream #.*Video:/.test(stderr) });
    });
  });
}
