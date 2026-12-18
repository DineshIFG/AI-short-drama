import fs from 'node:fs';
import path from 'node:path';
import { SeriesSchema } from '../domain/schemas.js';
import { validateSeries } from '../domain/validators.js';
import { runStage } from './runStage.js';
import { createCostTracker } from '../infrastructure/costTracker.js';
import { slugify } from '../utils/json.js';

export const KOKORO_VOICES = {
  female: ['af_heart', 'af_bella', 'af_nicole', 'af_sarah', 'af_sky', 'bf_emma', 'bf_isabella'],
  male: ['am_adam', 'am_michael', 'am_puck', 'am_eric', 'bm_george', 'bm_lewis'],
};

export function seriesPrompt({ idea, production, targetSeconds, language, ending, audience }) {
  return `TASK: Create the SERIES BIBLE for a new vertical short-video series from this idea:
"${idea}"

Requirements:
- Production mode: "${production}" (${production === 'ai_video' ? 'every shot is a real AI video clip with spoken dialogue and lip sync' : 'AI images with camera motion and voice-over'}).
- Episode length: ${targetSeconds} seconds. Dialogue language code: "${language}". Ending style: "${ending}".
${audience ? `- Audience: ${audience}.` : ''}
- 2 to 4 characters, 2 to 5 locations. Ids are short lowercase slugs (letters, digits, "-" or "_").
- "visual" is the character passport used in EVERY image and video prompt: age, ethnicity, face, hair, one distinctive detail.
  Be concrete and visual, 15-30 words. No celebrity look-alikes.
- "wardrobe" is one fixed outfit so the character looks the same in every episode.
- "voice.description" describes how the character sounds (e.g. "warm, low, slightly husky female voice").
- "voice.kokoro_voice" is one of: female ${KOKORO_VOICES.female.join(', ')}; male ${KOKORO_VOICES.male.join(', ')}. Give each character a different one.
- "visual_style" is one line describing the look of the whole series (photoreal or animation style, lighting, lens, palette).
- "locations[].visual" describes the place visually in 10-25 words.
- "rules": 2-4 short rules that keep the series safe and consistent.

Return JSON exactly in this shape:
{
  "id": "short-slug",
  "title": "Series title",
  "genre": "...",
  "tone": "...",
  "audience": "...",
  "format": { "aspect_ratio": "9:16", "target_duration_s": ${targetSeconds}, "max_video_shots": 3, "language": "${language}", "ending": "${ending}", "production": "${production}" },
  "visual_style": "...",
  "characters": [
    { "id": "...", "name": "...", "age": 30, "role": "...", "visual": "...", "wardrobe": "...", "personality": "...",
      "voice": { "kokoro_voice": "af_heart", "description": "..." } }
  ],
  "locations": [ { "id": "...", "name": "...", "visual": "..." } ],
  "rules": ["..."],
  "narrator_voice": "am_michael"
}`;
}

/** A series id that no bible in seriesDir uses yet. */
export function uniqueSeriesId(seriesDir, wanted) {
  const taken = new Set();
  if (fs.existsSync(seriesDir)) {
    for (const f of fs.readdirSync(seriesDir).filter((x) => x.endsWith('.json'))) {
      taken.add(f.replace(/\.json$/, ''));
      try {
        taken.add(JSON.parse(fs.readFileSync(path.join(seriesDir, f), 'utf8')).id);
      } catch {
        /* ignore broken files */
      }
    }
  }
  const base = slugify(wanted || 'series', 32) || 'series';
  let id = base;
  for (let i = 2; taken.has(id); i++) id = `${base}-${i}`;
  return id;
}

/**
 * Use case: a one-line idea -> a validated series bible JSON written to series/<id>.json.
 */
export async function generateSeries({ idea, production = 'ai_video', targetSeconds = 60, language = 'en', ending = 'cliffhanger', audience = '', llm, config, seriesDir, log = console.log }) {
  const cost = createCostTracker({ inputPricePerMTok: config.inputPricePerMTok, outputPricePerMTok: config.outputPricePerMTok, providerName: llm.name });
  log(`New series from idea using ${llm.name}`);
  const { data } = await runStage({
    llm,
    maxRepairs: config.maxRepairs,
    cost,
    log,
    stage: 'series',
    prompt: seriesPrompt({ idea, production, targetSeconds, language, ending, audience }),
    schema: SeriesSchema,
    crossValidate: (d) => validateSeries(d),
    context: { idea },
  });

  // The user's choices win over whatever the model wrote.
  const series = {
    ...data,
    id: uniqueSeriesId(seriesDir, data.id || data.title),
    format: { ...data.format, target_duration_s: targetSeconds, language, ending, production },
  };
  fs.mkdirSync(seriesDir, { recursive: true });
  const file = path.join(seriesDir, `${series.id}.json`);
  fs.writeFileSync(file, JSON.stringify(series, null, 2) + '\n');
  log(`Saved ${path.basename(file)}: ${series.characters.map((c) => c.name).join(', ')}`);
  return { series, file };
}
