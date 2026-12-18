import fs from 'node:fs';
import path from 'node:path';
import { NARRATOR } from '../domain/validators.js';
import { wavDurationSeconds } from '../infrastructure/audio/wav.js';

/** Text for TTS: drop ElevenLabs-style [audio tags] and *emphasis*, normalise quotes and spaces. */
export function cleanSpeechText(text) {
  return text
    .replace(/\[[^\]]*\]/g, ' ')
    .replace(/\*+/g, '')
    .replace(/[‘’]/g, "'")
    .replace(/[“”]/g, '"')
    .replace(/\s+/g, ' ')
    .trim();
}

/** Kokoro has no emotion control; a small speed change sells whispers and panic. */
export function speedFor(line) {
  const cue = `${line.text} ${line.emotion}`.toLowerCase();
  if (/whisper|sad|defeat|crushed|grief|tired|slow/.test(cue)) return 0.92;
  if (/panic|angry|urgent|terrified|frantic|shout|yell|outraged/.test(cue)) return 1.08;
  return 1;
}

function voiceMap(series) {
  const map = new Map(series.characters.map((c) => [c.id, c.voice?.kokoro_voice || '']));
  map.set(NARRATOR, series.narrator_voice || 'am_michael');
  return map;
}

/**
 * Use case: one WAV file per dialogue line in audio/, plus audio/voices.json with real durations.
 */
export async function generateVoices({ episodeDir, series, screenplay, tts, force = false, log = console.log }) {
  const voices = voiceMap(series);
  const lines = screenplay.scenes.flatMap((s) => s.lines);

  const missing = [...new Set(lines.map((l) => l.character_id))].filter((id) => !voices.get(id));
  if (missing.length) {
    throw new Error(
      `no kokoro_voice for: ${missing.join(', ')}. Add it in the series bible, e.g. "voice": { "kokoro_voice": "af_heart" }, ` +
        'then run again with --series <bible.json>. Voices: af_heart, af_bella, af_nicole, af_sarah (US women), ' +
        'am_adam, am_michael, am_puck, am_eric (US men), bf_emma, bf_isabella (UK women), bm_george, bm_lewis (UK men).'
    );
  }

  const audioDir = path.join(episodeDir, 'audio');
  fs.mkdirSync(audioDir, { recursive: true });
  const manifest = [];

  for (const line of lines) {
    const file = path.join(audioDir, `${line.id}.wav`);
    const text = cleanSpeechText(line.text);
    const voice = voices.get(line.character_id);
    const speed = speedFor(line);

    if (!fs.existsSync(file) || force) {
      log(`  ${line.id} ${line.character_id} (${voice}, x${speed}): ${text}`);
      await tts.synthesize({ text, voice, speed, outFile: file });
    } else {
      log(`  ${line.id}: exists, skipped`);
    }
    manifest.push({
      line_id: line.id,
      character_id: line.character_id,
      voice,
      speed,
      text,
      file: path.relative(episodeDir, file).split(path.sep).join('/'),
      duration_s: Number(wavDurationSeconds(file).toFixed(3)),
    });
  }

  fs.writeFileSync(path.join(audioDir, 'voices.json'), JSON.stringify(manifest, null, 2) + '\n');
  return manifest;
}
