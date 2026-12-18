import path from 'node:path';
import { OutlineSchema, ScreenplaySchema, ShotListSchema } from '../domain/schemas.js';
import { validateOutline, validateScreenplay, validateShotList, fitShotDurations } from '../domain/validators.js';
import { outlinePrompt, screenplayPrompt, shotlistPrompt } from './writerPrompts.js';
import { runStage } from './runStage.js';
import { buildShotPrompts, renderPromptsMarkdown, renderScreenplayMarkdown } from './buildPrompts.js';
import { createCostTracker } from '../infrastructure/costTracker.js';
import { slugify } from '../utils/json.js';

/**
 * Use case: premise -> outline -> screenplay -> shot list -> prompts, written to an episode folder.
 */
export async function generateEpisode({ series, premise, llm, store, config, episodeNumber, log = console.log }) {
  const cost = createCostTracker({
    inputPricePerMTok: config.inputPricePerMTok,
    outputPricePerMTok: config.outputPricePerMTok,
    providerName: llm.name,
  });

  const previousEpisodes = store.listEpisodes(series.id);
  const number = episodeNumber ?? store.nextEpisodeNumber(series.id);
  const common = { llm, maxRepairs: config.maxRepairs, cost, log };

  log(`Episode ${number} of "${series.title}" using ${llm.name}`);

  const outline = (
    await runStage({
      ...common,
      stage: 'outline',
      prompt: outlinePrompt({ series, premise, previousEpisodes }),
      schema: OutlineSchema,
      crossValidate: (d) => validateOutline(d, series),
      context: { series, premise },
    })
  ).data;

  const screenplay = (
    await runStage({
      ...common,
      stage: 'screenplay',
      prompt: screenplayPrompt({ series, outline }),
      schema: ScreenplaySchema,
      crossValidate: (d) => validateScreenplay(d, outline, series),
      context: { series, outline },
    })
  ).data;

  const shotStage = await runStage({
    ...common,
    stage: 'shotlist',
    prompt: shotlistPrompt({ series, screenplay }),
    schema: ShotListSchema,
    crossValidate: (d) => validateShotList(d, screenplay, series),
    context: { series, screenplay },
  });
  const fitted = fitShotDurations(shotStage.data, screenplay, series);
  const shotList = fitted.shotList;
  if (fitted.changes.length) log(`    extended to fit dialogue: ${fitted.changes.join(', ')}`);

  const prompts = buildShotPrompts({ series, screenplay, shotList });

  const dir = store.createEpisodeDir(series.id, number, slugify(outline.title));
  const totalSeconds = shotList.shots.reduce((s, x) => s + x.duration_s, 0);
  const episode = {
    number,
    series_id: series.id,
    title: outline.title,
    logline: outline.logline,
    cliffhanger: outline.cliffhanger,
    premise,
    status: 'scripted',
    total_seconds: totalSeconds,
    shots: shotList.shots.length,
    video_shots: shotList.shots.filter((s) => s.kind === 'video').length,
    created_at: new Date().toISOString(),
  };

  store.writeJson(path.join(dir, 'episode.json'), episode);
  store.writeJson(path.join(dir, 'series.snapshot.json'), series);
  store.writeJson(path.join(dir, 'outline.json'), outline);
  store.writeJson(path.join(dir, 'screenplay.json'), screenplay);
  store.writeText(path.join(dir, 'screenplay.md'), renderScreenplayMarkdown({ series, outline, screenplay }));
  store.writeJson(path.join(dir, 'shotlist.json'), shotList);
  store.writeJson(path.join(dir, 'prompts.json'), prompts);
  store.writeText(path.join(dir, 'prompts.md'), renderPromptsMarkdown({ series, outline, prompts }));
  const costSummary = cost.summary();
  store.writeJson(path.join(dir, 'cost.json'), costSummary);

  return { dir, episode, cost: costSummary, warnings: shotStage.warnings };
}
