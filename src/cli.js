#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { config } from './config.js';
import { SeriesSchema, OutlineSchema, ScreenplaySchema, ShotListSchema } from './domain/schemas.js';
import { validateSeries, validateScreenplay, validateShotList, fitShotDurations } from './domain/validators.js';
import { createLlm } from './infrastructure/llm/index.js';
import { createEpisodeStore } from './infrastructure/storage/episodeStore.js';
import { generateEpisode } from './application/generateEpisode.js';
import { buildShotPrompts, renderPromptsMarkdown } from './application/buildPrompts.js';
import { formatZodError } from './utils/json.js';
import { listGeminiModels } from './infrastructure/llm/gemini.js';
import { createGeminiImageProvider } from './infrastructure/image/geminiImage.js';
import { generateCharacterRef, generateShotImages } from './application/generateImages.js';
import { runManualImages, runManualRef } from './application/manualImages.js';
import { createTts } from './infrastructure/tts/index.js';
import { generateVoices } from './application/generateVoices.js';
import { assembleEpisode, findMusic } from './application/assembleEpisode.js';

function createImageProvider() {
  return createGeminiImageProvider({ apiKey: config.geminiApiKey, models: [...new Set(config.imageModels)] });
}

const HELP = `Video Studio - Step 1: script engine

Usage:
  node src/cli.js models --provider gemini
      Lists the model names your Gemini key can use.

  node src/cli.js ref --series <bible.json> --character <id> [--view front|three_quarter|profile]
      Creates a character reference image in output/<series>/refs/<id>/ (used by every episode).

  node src/cli.js manual --episode <episode folder> [--shots SH03,SH07] [--force]
      FREE route: copies each prompt to the clipboard, you make the image in any free web tool,
      and the downloaded file is moved into shots/ (or refs/) automatically.

  node src/cli.js manual --series <bible.json> --character <id> [--view three_quarter|profile|front] [--force]
      FREE route: one more reference angle for a character (existing refs are listed for upload).

  node src/cli.js voices --episode <episode folder> [--series <bible.json>] [--tts kokoro|silent] [--force]
      FREE local voices (Kokoro): one WAV per dialogue line in audio/. Voices come from the bible (voice.kokoro_voice).

  node src/cli.js assemble --episode <episode folder> [--series <bible.json>] [--music <file>] [--no-captions] [--no-bed] [--no-tighten] [--no-clip-audio]
      FFmpeg: shot images (with camera motion) or shots/SHxx.mp4 clips + voices + captions (+ music) -> final.mp4

  node src/cli.js image --episode <episode folder> [--shots SH03,SH07] [--force]
      Generates shot images from prompts.json into shots/, attaching the character references.

  node src/cli.js new --series <bible.json> --premise "<idea>" [--episode <n>] [--duration <sec>] [--provider gemini|anthropic|openai|mock]
      Writes outline, screenplay, shot list and copy-paste prompts into output/<series>/ep-NN-<title>/

  node src/cli.js validate --episode <episode folder> [--series <bible.json>]
      Re-checks screenplay.json + shotlist.json after you edit them by hand.

  node src/cli.js prompts --episode <episode folder> [--series <bible.json>]
      Rebuilds prompts.json / prompts.md after you edit shotlist.json or the bible.

Examples:
  npm run demo
  node src/cli.js new --series series/deadline-tower.json --premise "Ravi finds a hidden folder on the CEO's laptop"
`;

function fail(msg) {
  console.error(`\nError: ${msg}\n`);
  process.exit(1);
}

function loadSeries(file) {
  if (!file) fail('--series <bible.json> is required');
  const full = path.resolve(file);
  if (!fs.existsSync(full)) fail(`series file not found: ${full}`);
  let raw;
  try {
    raw = JSON.parse(fs.readFileSync(full, 'utf8'));
  } catch (e) {
    fail(`series file is not valid JSON: ${e.message}`);
  }
  const parsed = SeriesSchema.safeParse(raw);
  if (!parsed.success) fail(`series bible is invalid:\n- ${formatZodError(parsed.error).join('\n- ')}`);
  const check = validateSeries(parsed.data);
  if (check.errors.length) fail(`series bible is invalid:\n- ${check.errors.join('\n- ')}`);
  return parsed.data;
}

function loadEpisode(dir, seriesFile) {
  if (!dir) fail('--episode <episode folder> is required');
  const full = path.resolve(dir);
  const read = (name, schema) => {
    const f = path.join(full, name);
    if (!fs.existsSync(f)) fail(`missing ${f}`);
    const parsed = schema.safeParse(JSON.parse(fs.readFileSync(f, 'utf8')));
    if (!parsed.success) fail(`${name} is invalid:\n- ${formatZodError(parsed.error).join('\n- ')}`);
    return parsed.data;
  };
  const series = seriesFile ? loadSeries(seriesFile) : loadSeries(path.join(full, 'series.snapshot.json'));
  return {
    dir: full,
    series,
    outline: read('outline.json', OutlineSchema),
    screenplay: read('screenplay.json', ScreenplaySchema),
    shotList: read('shotlist.json', ShotListSchema),
  };
}

function checkEpisode({ series, outline, screenplay, shotList }) {
  const sp = validateScreenplay(screenplay, outline, series);
  const sl = validateShotList(shotList, screenplay, series);
  const errors = [...sp.errors, ...sl.errors];
  const warnings = [...sp.warnings, ...sl.warnings];
  return { errors, warnings, stats: { ...sp.stats, ...sl.stats } };
}

async function main() {
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: {
      series: { type: 'string' },
      premise: { type: 'string' },
      episode: { type: 'string' },
      duration: { type: 'string' },
      provider: { type: 'string' },
      character: { type: 'string' },
      view: { type: 'string' },
      shots: { type: 'string' },
      force: { type: 'boolean' },
      tts: { type: 'string' },
      music: { type: 'string' },
      'no-captions': { type: 'boolean' },
      'no-bed': { type: 'boolean' },
      'no-tighten': { type: 'boolean' },
      'no-clip-audio': { type: 'boolean' },
      help: { type: 'boolean', short: 'h' },
    },
  });

  const command = positionals[0];
  if (!command || values.help || command === 'help') {
    console.log(HELP);
    return;
  }

  if (command === 'new') {
    const series = loadSeries(values.series);
    if (!values.premise || values.premise.trim().length < 10) fail('--premise "<idea>" is required (at least 10 characters)');
    if (values.duration) {
      const d = Number(values.duration);
      if (!Number.isInteger(d) || d < 15 || d > 600) fail('--duration must be a whole number of seconds between 15 and 600');
      series.format.target_duration_s = d;
    }
    let episodeNumber;
    if (values.episode) {
      episodeNumber = Number(values.episode);
      if (!Number.isInteger(episodeNumber) || episodeNumber < 1) fail('--episode must be a positive whole number');
    }

    const llm = createLlm(config, values.provider);
    const store = createEpisodeStore(config.outputDir);
    const started = Date.now();
    const result = await generateEpisode({ series, premise: values.premise.trim(), llm, store, config, episodeNumber });

    console.log(`\nDone in ${((Date.now() - started) / 1000).toFixed(1)}s`);
    console.log(`  Folder:  ${result.dir}`);
    console.log(`  Title:   ${result.episode.title}`);
    console.log(`  Shots:   ${result.episode.shots} (${result.episode.video_shots} video), ${result.episode.total_seconds}s`);
    console.log(
      `  LLM:     ${result.cost.inputTokens} in / ${result.cost.outputTokens} out tokens` +
        (result.cost.costUsd !== null ? `, $${result.cost.costUsd}` : '')
    );
    console.log(`\nNext: open prompts.md, generate the images, save them into shots/.`);
    return;
  }

  if (command === 'validate') {
    const ep = loadEpisode(values.episode, values.series);
    const { errors, warnings, stats } = checkEpisode(ep);
    for (const w of warnings) console.log(`warning: ${w}`);
    if (errors.length) fail(`${errors.length} problem(s):\n- ${errors.join('\n- ')}`);
    console.log(`OK ${JSON.stringify(stats)}`);
    return;
  }

  if (command === 'prompts') {
    const ep = loadEpisode(values.episode, values.series);
    const fitted = fitShotDurations(ep.shotList, ep.screenplay, ep.series);
    if (fitted.changes.length) {
      ep.shotList = fitted.shotList;
      fs.writeFileSync(path.join(ep.dir, 'shotlist.json'), JSON.stringify(ep.shotList, null, 2) + '\n');
      console.log(`Extended to fit dialogue: ${fitted.changes.join(', ')}`);
    }
    const { errors, warnings } = checkEpisode(ep);
    for (const w of warnings) console.log(`warning: ${w}`);
    if (errors.length) fail(`fix these first:\n- ${errors.join('\n- ')}`);
    const prompts = buildShotPrompts(ep);
    fs.writeFileSync(path.join(ep.dir, 'prompts.json'), JSON.stringify(prompts, null, 2) + '\n');
    fs.writeFileSync(path.join(ep.dir, 'prompts.md'), renderPromptsMarkdown({ ...ep, prompts }));
    console.log(`Rebuilt prompts for ${prompts.length} shots in ${ep.dir}`);
    return;
  }

  if (command === 'ref') {
    const series = loadSeries(values.series);
    if (!values.character) fail(`--character <id> is required. Ids: ${series.characters.map((c) => c.id).join(', ')}`);
    const imageProvider = createImageProvider();
    const { file, model } = await generateCharacterRef({
      series,
      characterId: values.character,
      view: values.view || 'front',
      imageProvider,
      outputDir: config.outputDir,
    });
    console.log(`Saved ${path.relative(process.cwd(), file)} (${model})`);
    console.log('Open it. Not happy? Delete it and run again. Happy? Add more angles with --view three_quarter / profile.');
    return;
  }

  if (command === 'image') {
    const ep = loadEpisode(values.episode, values.series);
    const promptsFile = path.join(ep.dir, 'prompts.json');
    if (!fs.existsSync(promptsFile)) fail(`missing ${promptsFile} - run the prompts command first`);
    const prompts = JSON.parse(fs.readFileSync(promptsFile, 'utf8'));
    const shotIds = values.shots ? values.shots.split(',').map((s) => s.trim().toUpperCase()).filter(Boolean) : null;
    const results = await generateShotImages({
      episodeDir: ep.dir,
      series: ep.series,
      prompts,
      shotIds,
      force: Boolean(values.force),
      imageProvider: createImageProvider(),
      outputDir: config.outputDir,
    });
    const ok = results.filter((r) => r.file && !r.skipped).length;
    const failed = results.filter((r) => r.error).length;
    console.log(`\nImages: ${ok} new, ${results.length - ok - failed} skipped, ${failed} failed`);
    if (failed) process.exitCode = 1;
    return;
  }

  if (command === 'manual' && !values.episode) {
    const series = loadSeries(values.series);
    if (!values.character) fail('use --episode <folder> for shots, or --series <bible> --character <id> [--view three_quarter] for a reference');
    await runManualRef({
      series,
      characterId: values.character,
      view: values.view || 'three_quarter',
      force: Boolean(values.force),
      outputDir: config.outputDir,
      downloadsDir: config.downloadsDir,
    });
    return;
  }

  if (command === 'manual') {
    const ep = loadEpisode(values.episode, values.series);
    const promptsFile = path.join(ep.dir, 'prompts.json');
    if (!fs.existsSync(promptsFile)) fail(`missing ${promptsFile} - run the prompts command first`);
    const prompts = JSON.parse(fs.readFileSync(promptsFile, 'utf8'));
    const shotIds = values.shots ? values.shots.split(',').map((s) => s.trim().toUpperCase()).filter(Boolean) : null;
    const r = await runManualImages({
      episodeDir: ep.dir,
      series: ep.series,
      prompts,
      shotIds,
      force: Boolean(values.force),
      outputDir: config.outputDir,
      downloadsDir: config.downloadsDir,
    });
    if (r.total) console.log(`Done: ${r.done} saved, ${r.skipped} skipped, ${r.total - r.done - r.skipped} left.`);
    return;
  }

  if (command === 'voices') {
    const ep = loadEpisode(values.episode, values.series);
    const tts = createTts(values.tts || config.ttsProvider);
    console.log(`Voices for ${path.basename(ep.dir)} using ${tts.name}:`);
    const manifest = await generateVoices({ episodeDir: ep.dir, series: ep.series, screenplay: ep.screenplay, tts, force: Boolean(values.force) });
    const secs = manifest.reduce((s, m) => s + m.duration_s, 0);
    console.log(`\n${manifest.length} lines, ${secs.toFixed(1)}s of speech -> audio/. Next: node src/cli.js assemble --episode ${values.episode}`);
    return;
  }

  if (command === 'assemble') {
    const ep = loadEpisode(values.episode, values.series);
    const musicFile = values.music ? path.resolve(values.music) : findMusic(ep.dir, config.outputDir, ep.series.id);
    if (values.music && !fs.existsSync(musicFile)) fail(`music file not found: ${musicFile}`);
    const started = Date.now();
    const r = await assembleEpisode({ episodeDir: ep.dir, shotList: ep.shotList, screenplay: ep.screenplay, captions: !values['no-captions'], musicFile, bed: !values['no-bed'], tighten: !values['no-tighten'], clipAudio: !values['no-clip-audio'] });
    const episodeFile = path.join(ep.dir, 'episode.json');
    if (fs.existsSync(episodeFile)) {
      const e = JSON.parse(fs.readFileSync(episodeFile, 'utf8'));
      fs.writeFileSync(episodeFile, JSON.stringify({ ...e, status: 'assembled', final_seconds: r.seconds }, null, 2) + '\n');
    }
    console.log(`\nDone in ${((Date.now() - started) / 1000).toFixed(0)}s: ${r.finalFile} (${r.seconds}s${r.captionsBurned ? ', captions burned in' : ''})`);
    return;
  }

  if (command === 'models') {
    const provider = values.provider || config.provider;
    if (provider !== 'gemini') fail('models command currently supports --provider gemini');
    const models = await listGeminiModels(config.geminiApiKey);
    console.log(`Models your Gemini key can use (put one in LLM_MODEL):\n`);
    for (const m of models) console.log(`  ${m.id.padEnd(40)} ${m.displayName ?? ''}`);
    return;
  }

  fail(`unknown command "${command}"\n\n${HELP}`);
}

main().catch((err) => {
  console.error(`\nError: ${err.message}`);
  if (err.lastText) console.error(`\nLast LLM reply (first 1500 chars):\n${err.lastText.slice(0, 1500)}`);
  process.exit(1);
});
