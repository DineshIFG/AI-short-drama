import fs from 'node:fs';
import path from 'node:path';
import { resolveFfmpeg, runFfmpeg, probeMedia } from '../infrastructure/ffmpeg.js';
import { estimateSpeechSeconds } from '../domain/validators.js';
import { cleanSpeechText } from './generateVoices.js';

const W = 1080;
const H = 1920;
const FPS = 30;
const LEAD_S = 0.3; // silence before the first line in a shot
const GAP_S = 0.15; // between two lines in one shot
const TAIL_S = 0.4; // after the last line in a shot
const FADE_S = 0.4;

const IMAGE_EXTS = ['.png', '.jpg', '.jpeg', '.webp'];
const VIDEO_EXTS = ['.mp4', '.mov', '.webm'];
const MAX_CLIP_S = 15;
const MUSIC_EXTS = ['.mp3', '.wav', '.m4a', '.aac', '.ogg'];

const firstExisting = (base, exts) => exts.map((e) => base + e).find((f) => fs.existsSync(f));
const frames = (seconds) => Math.max(1, Math.round(seconds * FPS));
const fmt = (n) => Number(n.toFixed(3));

/**
 * Timeline: every shot is at least as long as its dialogue (real WAV durations), lines play in order.
 */
export const MAX_SILENT_SHOT_S = 3; // shots without dialogue: dead air kills retention on Shorts
export const MAX_SILENT_EDGE_S = 4; // first (hook) and last (cliffhanger) shot may breathe a bit longer

/**
 * clips: Map shot id -> { file, duration, hasAudio } for shots that have a video clip.
 * clipAudio: when a clip has its own sound (Veo / Omni dialogue with lip sync), that sound IS the shot's audio:
 *   the shot lasts as long as the clip and its lines need no TTS file (captions are timed from the text).
 */
export function buildTimeline({ shotList, voices, tighten = true, clips = new Map(), clipAudio = true, lineText = new Map() }) {
  const byLine = new Map(voices.map((v) => [v.line_id, v]));
  const last = shotList.shots.length - 1;
  let t = 0;
  return shotList.shots.map((shot, index) => {
    const clip = clips.get(shot.id);
    if (clipAudio && clip?.hasAudio && clip.duration) {
      const duration = frames(Math.min(clip.duration, MAX_CLIP_S)) / FPS;
      let cursor = t + LEAD_S;
      const placed = shot.line_ids.map((id) => {
        const text = cleanSpeechText(lineText.get(id) ?? byLine.get(id)?.text ?? '');
        const est = Math.min(estimateSpeechSeconds(text), Math.max(0.5, t + duration - cursor - 0.1));
        const entry = { line_id: id, start: fmt(cursor), duration: fmt(est), text, file: null };
        cursor += est + GAP_S;
        return entry;
      });
      const entry = { shot_id: shot.id, kind: shot.kind, camera_move: shot.camera_move, transition_in: shot.transition_in, start: fmt(t), duration: fmt(duration), lines: placed, clipAudio: true };
      t += duration;
      return entry;
    }

    const lines = shot.line_ids.map((id) => {
      const v = byLine.get(id);
      if (!v) throw new Error(`no audio for line ${id} (shot ${shot.id}) - generate voices first, or add a clip with sound for this shot`);
      return v;
    });
    const speech = lines.reduce((s, l) => s + l.duration_s, 0) + GAP_S * Math.max(0, lines.length - 1);
    const needed = lines.length ? LEAD_S + speech + TAIL_S : 0;
    let base = shot.duration_s;
    if (tighten && lines.length === 0) {
      base = Math.min(base, index === 0 || index === last ? MAX_SILENT_EDGE_S : MAX_SILENT_SHOT_S);
      if (clip?.duration) base = Math.max(base, Math.min(clip.duration, shot.duration_s)); // let real motion play
    } else if (tighten && lines.length) {
      base = Math.min(base, needed); // talking shots end soon after the last line
    }
    const duration = frames(Math.max(base, needed)) / FPS;

    let cursor = t + LEAD_S;
    const placed = lines.map((l) => {
      const entry = { line_id: l.line_id, start: fmt(cursor), duration: l.duration_s, text: l.text, file: l.file };
      cursor += l.duration_s + GAP_S;
      return entry;
    });
    const entry = { shot_id: shot.id, kind: shot.kind, camera_move: shot.camera_move, transition_in: shot.transition_in, start: fmt(t), duration: fmt(duration), lines: placed, clipAudio: false };
    t += duration;
    return entry;
  });
}

/** zoompan expressions for each camera move (on = output frame index, n = frames in the shot). */
export function motionFilter(move, n) {
  const p = `(on/${n})`;
  const cx = 'iw/2-(iw/zoom/2)';
  const cy = 'ih/2-(ih/zoom/2)';
  const m = {
    static: { z: '1', x: '0', y: '0' },
    slow_zoom_in: { z: `1+0.10*${p}`, x: cx, y: cy },
    push_in: { z: `1+0.18*${p}`, x: cx, y: cy },
    slow_zoom_out: { z: `1.10-0.10*${p}`, x: cx, y: cy },
    pan_left: { z: '1.12', x: `(iw-iw/zoom)*(1-${p})`, y: cy },
    pan_right: { z: '1.12', x: `(iw-iw/zoom)*${p}`, y: cy },
    tilt_up: { z: '1.12', x: cx, y: `(ih-ih/zoom)*(1-${p})` },
    tilt_down: { z: '1.12', x: cx, y: `(ih-ih/zoom)*${p}` },
    handheld: { z: '1.06', x: `(iw-iw/zoom)/2*(1+0.35*sin(on/11))`, y: `(ih-ih/zoom)/2*(1+0.35*cos(on/13))` },
  }[move] || { z: '1', x: '0', y: '0' };
  return `zoompan=z='${m.z}':x='${m.x}':y='${m.y}':d=${n}:s=${W}x${H}:fps=${FPS}`;
}

/**
 * Split a line into short caption chunks for vertical video:
 *  - one short line at a time (about maxChars)
 *  - always break after a sentence end (. ! ? ...), prefer breaking after a comma
 *  - no one-word orphans: a short single word joins its neighbour
 */
export function captionChunks(text, maxChars = 22) {
  const words = text.split(/\s+/).filter(Boolean);
  const chunks = [];
  let cur = [];
  const join = (arr) => arr.join(' ');
  const flush = () => {
    if (cur.length) chunks.push(join(cur));
    cur = [];
  };
  for (const w of words) {
    if (cur.length && join([...cur, w]).length > maxChars) flush();
    cur.push(w);
    if (/[.!?\u2026]["')]?$/.test(w)) flush();
    else if (/[,;:\u2014]$/.test(w) && join(cur).length >= maxChars * 0.45) flush();
  }
  flush();

  const endsSentence = (c) => /[.!?\u2026]["')]?$/.test(c);
  const out = [];
  for (let i = 0; i < chunks.length; i++) {
    const c = chunks[i];
    const orphan = !c.includes(' ') && c.length <= 7 && chunks.length > 1;
    const prev = out.at(-1);
    if (orphan && prev && !endsSentence(prev) && (prev + ' ' + c).length <= maxChars + 6) {
      out[out.length - 1] = `${prev} ${c}`;
    } else if (orphan && !endsSentence(c) && i + 1 < chunks.length && (c + ' ' + chunks[i + 1]).length <= maxChars + 6) {
      chunks[i + 1] = `${c} ${chunks[i + 1]}`;
    } else {
      out.push(c);
    }
  }
  return out;
}

const srtTime = (s) => {
  const ms = Math.max(0, Math.round(s * 1000));
  const h = String(Math.floor(ms / 3600000)).padStart(2, '0');
  const m = String(Math.floor((ms % 3600000) / 60000)).padStart(2, '0');
  const sec = String(Math.floor((ms % 60000) / 1000)).padStart(2, '0');
  return `${h}:${m}:${sec},${String(ms % 1000).padStart(3, '0')}`;
};

export function buildSrt(timeline) {
  const cues = [];
  for (const shot of timeline) {
    for (const line of shot.lines) {
      const chunks = captionChunks(line.text);
      const total = chunks.reduce((s, c) => s + c.length, 0) || 1;
      let t = line.start;
      for (const c of chunks) {
        const d = (line.duration * c.length) / total;
        cues.push({ start: t, end: t + d, text: c });
        t += d;
      }
    }
  }
  return cues.map((c, i) => `${i + 1}\n${srtTime(c.start)} --> ${srtTime(c.end)}\n${c.text}\n`).join('\n');
}

/**
 * Use case: images/clips + voices -> final.mp4 (1080x1920, 30 fps) with burned captions and optional music.
 */
export async function assembleEpisode({ episodeDir, shotList, screenplay, captions = true, musicFile, bed = true, tighten = true, clipAudio = true, log = console.log }) {
  const voicesFile = path.join(episodeDir, 'audio', 'voices.json');
  const voices = fs.existsSync(voicesFile) ? JSON.parse(fs.readFileSync(voicesFile, 'utf8')) : [];

  const ffmpeg = await resolveFfmpeg();
  const build = path.join(episodeDir, 'build');
  fs.mkdirSync(path.join(build, 'clips'), { recursive: true });

  const clips = new Map();
  for (const shot of shotList.shots) {
    const file = firstExisting(path.join(episodeDir, 'shots', shot.id), VIDEO_EXTS);
    if (file) clips.set(shot.id, { file, ...(await probeMedia(ffmpeg, file)) });
  }
  const lineText = new Map();
  for (const sc of screenplay?.scenes ?? []) for (const l of sc.lines) lineText.set(l.id, l.text);

  const timeline = buildTimeline({ shotList, voices, tighten, clips, clipAudio, lineText });
  const withSound = timeline.filter((s) => s.clipAudio).length;
  if (withSound) log(`Using the clip's own sound for ${withSound} shot(s)`);
  const total = timeline.reduce((s, x) => s + x.duration, 0);
  fs.writeFileSync(path.join(build, 'timeline.json'), JSON.stringify(timeline, null, 2) + '\n');
  log(`Timeline: ${timeline.length} shots, ${total.toFixed(1)}s`);

  // 1) One silent video clip per shot
  for (const shot of timeline) {
    const n = frames(shot.duration);
    const out = path.join(build, 'clips', `${shot.shot_id}.mp4`);
    const video = clips.get(shot.shot_id)?.file;
    const image = firstExisting(path.join(episodeDir, 'shots', shot.shot_id), IMAGE_EXTS);
    const fade = shot.transition_in === 'fade' || shot.transition_in === 'dissolve' ? `,fade=t=in:st=0:d=${FADE_S}` : '';
    const encode = ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', '-r', String(FPS), '-an'];

    if (video) {
      log(`  ${shot.shot_id}: video clip, ${shot.duration}s`);
      // Free tools give ~5 s clips: if the shot is longer, hold the last frame instead of looping (a loop looks broken).
      const vf = `scale=${W}:${H}:force_original_aspect_ratio=increase,crop=${W}:${H},fps=${FPS},setsar=1,tpad=stop_mode=clone:stop_duration=${shot.duration}${fade}`;
      await runFfmpeg(ffmpeg, ['-i', video, '-vf', vf, '-t', String(shot.duration), ...encode, out]);
    } else if (image) {
      log(`  ${shot.shot_id}: still + ${shot.camera_move}, ${shot.duration}s`);
      const vf = `scale=${W * 2}:${H * 2}:force_original_aspect_ratio=increase,crop=${W * 2}:${H * 2},${motionFilter(shot.camera_move, n)},setsar=1,format=yuv420p${fade}`;
      await runFfmpeg(ffmpeg, ['-i', image, '-vf', vf, '-frames:v', String(n), ...encode, out]);
    } else {
      log(`  ${shot.shot_id}: NO IMAGE - black placeholder, ${shot.duration}s`);
      await runFfmpeg(ffmpeg, ['-f', 'lavfi', '-i', `color=c=black:s=${W}x${H}:r=${FPS}:d=${shot.duration}`, ...encode, out]);
    }
  }

  // 2) Join clips (same codec settings, so no re-encode)
  fs.writeFileSync(path.join(build, 'clips.txt'), timeline.map((s) => `file 'clips/${s.shot_id}.mp4'`).join('\n') + '\n');
  await runFfmpeg(ffmpeg, ['-f', 'concat', '-safe', '0', '-i', 'clips.txt', '-c', 'copy', 'video.mp4'], { cwd: build });

  // 3) Dialogue (+ clip sound, + music) mix, each piece placed at its start time
  const inputs = [];
  const parts = [];
  const sources = [];
  let nextInput = 0;
  const addInput = (args) => {
    inputs.push(...args);
    return nextInput++;
  };
  for (const shot of timeline) {
    if (shot.clipAudio) {
      const i = addInput(['-i', clips.get(shot.shot_id).file]);
      const d = shot.duration;
      parts.push(
        `[${i}:a]atrim=0:${d.toFixed(3)},asetpts=PTS-STARTPTS,aresample=48000,aformat=channel_layouts=stereo,` +
          `afade=t=in:d=0.03,afade=t=out:st=${Math.max(0, d - 0.08).toFixed(3)}:d=0.08,adelay=${Math.round(shot.start * 1000)}:all=1[s${sources.length}]`
      );
      sources.push(`[s${sources.length}]`);
      continue;
    }
    for (const l of shot.lines) {
      const i = addInput(['-i', path.join(episodeDir, l.file)]);
      parts.push(`[${i}:a]aresample=48000,aformat=channel_layouts=stereo,adelay=${Math.round(l.start * 1000)}:all=1[s${sources.length}]`);
      sources.push(`[s${sources.length}]`);
    }
  }
  if (!sources.length) {
    const i = addInput(['-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo']);
    parts.push(`[${i}:a]anull[s0]`);
    sources.push('[s0]');
  }
  const mixed = sources.length === 1 ? `${sources[0]}anull` : `${sources.join('')}amix=inputs=${sources.length}:normalize=0:dropout_transition=0`;
  let filter = `${parts.join(';')};${mixed},apad,atrim=0:${total.toFixed(3)}[dlg]`;
  let outLabel = '[dlg]';
  if (!musicFile && bed) {
    // Free "room tone" so silences are never dead air: brown noise + a low two-note drone, very quiet.
    log('  ambience: generated low drone (add music for a real soundtrack, or turn ambience off)');
    const len = (total + 1).toFixed(3);
    const nz = addInput(['-f', 'lavfi', '-i', `anoisesrc=color=brown:amplitude=0.6:r=48000:d=${len}`]);
    const s1 = addInput(['-f', 'lavfi', '-i', `sine=f=55:r=48000:d=${len}`]);
    const s2 = addInput(['-f', 'lavfi', '-i', `sine=f=82.41:r=48000:d=${len}`]);
    filter += `;[${nz}:a]lowpass=f=320,volume=0.05[nz];[${s1}:a]volume=0.035,tremolo=f=0.15:d=0.6[b1];[${s2}:a]volume=0.025,tremolo=f=0.11:d=0.6[b2]`;
    filter += `;[nz][b1][b2]amix=inputs=3:normalize=0,aformat=channel_layouts=stereo,afade=t=in:d=1.5,afade=t=out:st=${Math.max(0, total - 1.5).toFixed(3)}:d=1.5,atrim=0:${total.toFixed(3)}[bed]`;
    filter += `;[dlg][bed]amix=inputs=2:normalize=0:dropout_transition=0[mix]`;
    outLabel = '[mix]';
  }
  if (musicFile) {
    log(`  music: ${path.basename(musicFile)}`);
    const mi = addInput(['-stream_loop', '-1', '-i', musicFile]);
    // Duck music lower when clips carry dialogue + ambience of their own.
    const vol = withSound ? 0.08 : 0.12;
    filter += `;[${mi}:a]aresample=48000,aformat=channel_layouts=stereo,volume=${vol},atrim=0:${total.toFixed(3)},afade=t=out:st=${Math.max(0, total - 1.5).toFixed(3)}:d=1.5[mus];[dlg][mus]amix=inputs=2:normalize=0:dropout_transition=0[mix]`;
    outLabel = '[mix]';
  }
  // Loudness: Shorts/TikTok/Reels play around -14 LUFS; quieter videos sound weak next to them.
  filter += `;${outLabel}loudnorm=I=-14:TP=-1.5:LRA=11,aresample=48000[out]`;
  await runFfmpeg(ffmpeg, [...inputs, '-filter_complex', filter, '-map', '[out]', '-c:a', 'pcm_s16le', path.join(build, 'mix.wav')]);

  // 4) Captions file (also handy to upload to YouTube)
  fs.writeFileSync(path.join(build, 'captions.srt'), buildSrt(timeline));
  fs.copyFileSync(path.join(build, 'captions.srt'), path.join(episodeDir, 'captions.srt'));

  // 5) Final mux (+ burned captions). cwd=build keeps Windows paths out of the subtitles filter.
  const style = 'FontName=Arial,FontSize=12,Bold=1,PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,BorderStyle=1,Outline=2,Shadow=0,Alignment=2,MarginV=70';
  const finalArgs = (withSubs) => [
    '-i', 'video.mp4', '-i', 'mix.wav',
    ...(withSubs ? ['-vf', `subtitles=captions.srt:force_style='${style}'`] : []),
    '-map', '0:v', '-map', '1:a',
    '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p',
    '-c:a', 'aac', '-b:a', '192k', '-shortest', '-movflags', '+faststart',
    path.join('..', 'final.mp4'),
  ];
  let burned = false;
  if (captions) {
    try {
      await runFfmpeg(ffmpeg, finalArgs(true), { cwd: build });
      burned = true;
    } catch (err) {
      log(`  warning: could not burn captions (${err.message.split('\n').pop()}); exporting without them. captions.srt is still saved.`);
    }
  }
  if (!burned) await runFfmpeg(ffmpeg, finalArgs(false), { cwd: build });

  const finalFile = path.join(episodeDir, 'final.mp4');
  return { finalFile, seconds: Number(total.toFixed(1)), captionsBurned: burned, clipSoundShots: withSound };
}

export function findMusic(episodeDir, outputDir, seriesId) {
  return (
    firstExisting(path.join(episodeDir, 'audio', 'music'), MUSIC_EXTS) ||
    firstExisting(path.join(outputDir, seriesId, 'music'), MUSIC_EXTS) ||
    null
  );
}
