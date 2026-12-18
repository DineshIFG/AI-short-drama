import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import express from 'express';
import cors from 'cors';
import multer from 'multer';
import { listSeriesFiles, loadEpisodeDir, parseSeries, NotFoundError, ValidationError } from '../application/loaders.js';
import { buildShotPrompts, renderPromptsMarkdown, flowCreditsEstimate, FLOW_MODELS, RETRY_FACTOR } from '../application/buildPrompts.js';
import { generateSeries } from '../application/generateSeries.js';
import { compileEpisodes, listCompilations, compilationsDir } from '../application/compileEpisodes.js';
import { buildRefPrompt, buildShotImagePrompt, findReferenceImages, REF_VIEWS, seriesRefsDir } from '../application/generateImages.js';
import { generateEpisode } from '../application/generateEpisode.js';
import { generateVoices } from '../application/generateVoices.js';
import { assembleEpisode, findMusic } from '../application/assembleEpisode.js';
import { ShotListSchema, SHOT_SIZES, CAMERA_MOVES } from '../domain/schemas.js';
import { validateShotList, fitShotDurations, isAiVideo } from '../domain/validators.js';
import { createLlm } from '../infrastructure/llm/index.js';
import { createTts } from '../infrastructure/tts/index.js';
import { createEpisodeStore } from '../infrastructure/storage/episodeStore.js';
import { formatZodError } from '../utils/json.js';
import { createJobManager } from './jobs.js';

const SAFE_ID = /^[A-Za-z0-9_-]{1,80}$/;
const IMAGE_EXTS = ['.png', '.jpg', '.jpeg', '.webp'];
const VIDEO_EXTS = ['.mp4', '.mov', '.webm'];
const AUDIO_EXTS = ['.mp3', '.wav', '.m4a', '.aac', '.ogg'];

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

const safeId = (value, label) => {
  if (!SAFE_ID.test(value || '')) throw new HttpError(400, `invalid ${label}`);
  return value;
};

const firstExisting = (base, exts) => exts.map((e) => base + e).find((f) => fs.existsSync(f)) || null;
const removeAll = (base, exts) => exts.forEach((e) => fs.existsSync(base + e) && fs.unlinkSync(base + e));

export const APP_NAME = 'AI Short Drama Studio';
export const API_VERSION = 2;

const LOOPBACK = new Set(['127.0.0.1', '::1', '::ffff:127.0.0.1']);

/** Constant-time compare so the token cannot be guessed byte by byte. */
function tokenMatches(given, expected) {
  const a = Buffer.from(String(given || ''));
  const b = Buffer.from(String(expected));
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

/**
 * Express app over the existing use cases.
 * token: when set (phone / LAN mode), every request that does not come from this PC must send it
 * as "Authorization: Bearer <token>" or "?token=<token>" (media links in the app use the query form).
 */
export function createApp({ config, seriesDir, webDir, token = null, log = console.log }) {
  const app = express();
  const jobs = createJobManager();
  const store = createEpisodeStore(config.outputDir);
  const upload = multer({ dest: path.join(os.tmpdir(), 'video-studio-uploads'), limits: { fileSize: 500 * 1024 * 1024 } });

  app.disable('x-powered-by');
  app.use(cors());
  app.use(express.json({ limit: '1mb' }));

  if (token) {
    app.use((req, res, next) => {
      if (LOOPBACK.has(req.socket.remoteAddress)) return next();
      if (req.path === '/api/ping') return next(); // lets the app tell "wrong address" from "wrong token"
      const header = req.headers.authorization || '';
      const given = header.startsWith('Bearer ') ? header.slice(7) : req.query.token;
      if (tokenMatches(given, token)) return next();
      res.status(401).json({ error: 'wrong or missing pairing token - scan the QR code shown by the server again' });
    });
  }

  // ---------- helpers ----------
  const mediaUrl = (file) => {
    const rel = path.relative(config.outputDir, file).split(path.sep).join('/');
    return `/media/${rel.split('/').map(encodeURIComponent).join('/')}?v=${Math.round(fs.statSync(file).mtimeMs)}`;
  };

  const seriesEntry = (sid) => {
    safeId(sid, 'series id');
    const found = listSeriesFiles(seriesDir).find((s) => s.series?.id === sid);
    if (!found) throw new HttpError(404, `series "${sid}" not found in ${seriesDir}`);
    return found;
  };

  const episodeDirOf = (sid, eid) => {
    safeId(sid, 'series id');
    safeId(eid, 'episode id');
    const dir = path.join(config.outputDir, sid, eid);
    if (!fs.existsSync(path.join(dir, 'episode.json'))) throw new HttpError(404, `episode "${eid}" not found`);
    return dir;
  };

  /** Bible from series/ (so edits to voices/looks apply), falling back to the episode snapshot. */
  const loadEp = (sid, eid) => {
    const dir = episodeDirOf(sid, eid);
    let series = null;
    try {
      series = seriesEntry(sid).series;
    } catch {
      /* use snapshot */
    }
    return loadEpisodeDir(dir, series);
  };

  const refsFor = (series, episodeDir, characterId) =>
    findReferenceImages({ outputDir: config.outputDir, seriesId: series.id, episodeDir, characterId });

  const characterRefs = (series, c) => {
    const dir = seriesRefsDir(config.outputDir, series.id, c.id);
    const existing = refsFor(series, null, c.id);
    return Object.keys(REF_VIEWS).map((view) => {
      const file = firstExisting(path.join(dir, view), IMAGE_EXTS);
      return {
        view,
        url: file ? mediaUrl(file) : null,
        prompt: `Generate an image. ${buildRefPrompt(c, view, existing.length > 0 && !(existing.length === 1 && file))}`,
      };
    });
  };

  const seriesView = (series) => ({
    id: series.id,
    title: series.title,
    genre: series.genre,
    tone: series.tone,
    audience: series.audience || '',
    targetSeconds: series.format.target_duration_s,
    production: series.format.production,
    flowModel: series.format.flow_model,
    language: series.format.language,
    ending: series.format.ending,
    visualStyle: series.visual_style,
  });

  const characterView = (series, c) => ({
    id: c.id,
    name: c.name,
    role: c.role,
    visual: c.visual,
    wardrobe: c.wardrobe,
    voice: c.voice?.kokoro_voice || '',
    voiceDescription: c.voice?.description || '',
    flowVoice: c.voice?.flow_voice || '',
    refs: characterRefs(series, c),
  });

  const episodeSummary = (sid, dirName) => {
    const dir = path.join(config.outputDir, sid, dirName);
    const ep = JSON.parse(fs.readFileSync(path.join(dir, 'episode.json'), 'utf8'));
    const shots = fs.existsSync(path.join(dir, 'shotlist.json')) ? JSON.parse(fs.readFileSync(path.join(dir, 'shotlist.json'), 'utf8')).shots : [];
    const has = (ids, exts) => ids.filter((id) => firstExisting(path.join(dir, 'shots', id), exts)).length;
    const ids = shots.map((s) => s.id);
    const final = path.join(dir, 'final.mp4');
    return {
      id: dirName,
      number: ep.number,
      title: ep.title,
      logline: ep.logline,
      status: ep.status,
      createdAt: ep.created_at,
      shots: ids.length,
      images: has(ids, IMAGE_EXTS),
      videos: has(ids, VIDEO_EXTS),
      hasVoices: fs.existsSync(path.join(dir, 'audio', 'voices.json')),
      finalUrl: fs.existsSync(final) ? mediaUrl(final) : null,
    };
  };

  const listEpisodes = (sid) => {
    const dir = path.join(config.outputDir, sid);
    if (!fs.existsSync(dir)) return [];
    return fs
      .readdirSync(dir, { withFileTypes: true })
      .filter((d) => d.isDirectory() && /^ep-\d+/.test(d.name) && fs.existsSync(path.join(dir, d.name, 'episode.json')))
      .map((d) => episodeSummary(sid, d.name))
      .sort((a, b) => b.number - a.number);
  };

  const episodeDetail = (sid, eid) => {
    const ep = loadEp(sid, eid);
    const prompts = buildShotPrompts(ep);
    const chars = new Map(ep.series.characters.map((c) => [c.id, c]));
    let creditsLeft = 0;

    const shots = prompts.map((p) => {
      const shot = ep.shotList.shots.find((s) => s.id === p.shot_id);
      const charIds = p.reference_images.map((r) => r.replace(/^refs\//, '').replace(/\/$/, ''));
      const refs = charIds.flatMap((id) => refsFor(ep.series, ep.dir, id).map((f) => ({ characterId: id, url: mediaUrl(f) })));
      const names = charIds.filter((id) => refs.some((r) => r.characterId === id)).map((id) => chars.get(id)?.name ?? id);
      const image = firstExisting(path.join(ep.dir, 'shots', p.shot_id), IMAGE_EXTS);
      const video = firstExisting(path.join(ep.dir, 'shots', p.shot_id), VIDEO_EXTS);
      if (!video) creditsLeft += p.flow.credits;
      return {
        id: p.shot_id,
        sceneId: p.scene_id,
        kind: p.kind,
        animatePriority: p.animate_priority,
        startS: p.start_s,
        durationS: p.duration_s,
        shotSize: shot.shot_size,
        cameraMove: p.camera_move,
        subjectAction: shot.subject_action,
        settingOverride: shot.setting_override || '',
        characters: charIds.map((id) => ({ id, name: chars.get(id)?.name ?? id })),
        dialogue: p.dialogue.map((d) => ({ lineId: d.line_id, speaker: d.speaker, text: d.text, emotion: d.emotion })),
        sfx: p.sfx,
        imagePrompt: `Generate an image. ${buildShotImagePrompt(p, names)}`,
        videoPrompt: p.video_prompt,
        flow: {
          model: p.flow.model,
          modelLabel: p.flow.model_label,
          credits: p.flow.credits,
          seconds: p.flow.seconds,
          talking: p.flow.talking,
          prompt: p.flow.prompt,
          tip: p.flow.tip,
          continuesFrom: p.flow.continues_from,
          speakers: p.flow.speakers.map((sp) => ({ characterId: sp.character_id, name: sp.name, flowVoice: sp.flow_voice, description: sp.description })),
        },
        referenceImages: refs,
        imageUrl: image ? mediaUrl(image) : null,
        videoUrl: video ? mediaUrl(video) : null,
      };
    });

    const voicesFile = path.join(ep.dir, 'audio', 'voices.json');
    const final = path.join(ep.dir, 'final.mp4');
    const captions = path.join(ep.dir, 'captions.srt');
    const music = findMusic(ep.dir, config.outputDir, ep.series.id);
    const running = jobs.runningFor(`${sid}/${eid}`);
    return {
      summary: episodeSummary(sid, eid),
      series: seriesView(ep.series),
      flowCredits: { total: flowCreditsEstimate(prompts), remaining: creditsLeft, withRetries: Math.ceil(flowCreditsEstimate(prompts) * RETRY_FACTOR), models: FLOW_MODELS },
      outline: ep.outline,
      screenplay: ep.screenplay,
      characters: ep.series.characters.map((c) => characterView(ep.series, c)),
      shots,
      voices: fs.existsSync(voicesFile) ? JSON.parse(fs.readFileSync(voicesFile, 'utf8')) : [],
      musicUrl: music ? mediaUrl(music) : null,
      finalUrl: fs.existsSync(final) ? mediaUrl(final) : null,
      captionsUrl: fs.existsSync(captions) ? mediaUrl(captions) : null,
      runningJob: running ? jobView(running) : null,
      options: { shotSizes: SHOT_SIZES, cameraMoves: CAMERA_MOVES },
    };
  };

  const jobView = (j) => ({ id: j.id, type: j.type, status: j.status, logs: j.logs, error: j.error, result: j.result, startedAt: j.startedAt, finishedAt: j.finishedAt });

  const writePrompts = (ep) => {
    const prompts = buildShotPrompts(ep);
    fs.writeFileSync(path.join(ep.dir, 'prompts.json'), JSON.stringify(prompts, null, 2) + '\n');
    fs.writeFileSync(path.join(ep.dir, 'prompts.md'), renderPromptsMarkdown({ ...ep, prompts }));
  };

  /** Move an uploaded temp file to base + its own extension, replacing any other version. */
  const saveUpload = (file, base, allowedExts, label) => {
    if (!file) throw new HttpError(400, `no ${label} file uploaded (form field "file")`);
    const ext = path.extname(file.originalname || '').toLowerCase().replace('.jpeg', '.jpg');
    if (!allowedExts.includes(ext)) {
      fs.unlink(file.path, () => {});
      throw new HttpError(400, `${label} must be one of: ${allowedExts.join(', ')}`);
    }
    removeAll(base, allowedExts.concat(['.jpeg']));
    fs.mkdirSync(path.dirname(base), { recursive: true });
    fs.copyFileSync(file.path, base + ext);
    fs.unlink(file.path, () => {});
    return base + ext;
  };

  const route = (fn) => (req, res, next) => Promise.resolve(fn(req, res)).catch(next);

  // ---------- API ----------
  app.get('/api/ping', (req, res) => res.json({ ok: true, name: APP_NAME, apiVersion: API_VERSION, requiresToken: Boolean(token) }));

  app.get('/api/health', (req, res) =>
    res.json({ ok: true, name: APP_NAME, apiVersion: API_VERSION, provider: config.provider, model: config.model, tts: config.ttsProvider, host: os.hostname() })
  );

  app.get('/api/series', route((req, res) => {
    res.json(
      listSeriesFiles(seriesDir).map((s) =>
        s.series
          ? { ...seriesView(s.series), characters: s.series.characters.map((c) => ({ id: c.id, name: c.name, refUrl: characterRefs(s.series, c).find((r) => r.url)?.url ?? null })), episodes: listEpisodes(s.series.id).length, file: path.basename(s.file) }
          : { id: null, file: path.basename(s.file), error: s.error }
      )
    );
  }));

  app.get('/api/series/:sid', route((req, res) => {
    const { series } = seriesEntry(req.params.sid);
    res.json({
      ...seriesView(series),
      characters: series.characters.map((c) => characterView(series, c)),
      locations: series.locations.map((l) => ({ id: l.id, name: l.name, visual: l.visual })),
      episodes: listEpisodes(series.id),
    });
  }));

  // New series bible from a one-line idea (AI writes characters, looks, voices, locations).
  app.post('/api/series', route((req, res) => {
    const idea = String(req.body?.idea || '').trim();
    if (idea.length < 10) throw new HttpError(400, 'describe the series idea in at least 10 characters');
    const production = req.body?.production === 'stills' ? 'stills' : 'ai_video';
    const targetSeconds = Number(req.body?.targetSeconds || 60);
    if (!Number.isInteger(targetSeconds) || targetSeconds < 15 || targetSeconds > 600) throw new HttpError(400, 'targetSeconds must be 15-600');
    const language = /^[a-z]{2}$/.test(req.body?.language || '') ? req.body.language : 'en';
    const ending = req.body?.ending === 'lesson' ? 'lesson' : 'cliffhanger';
    const audience = String(req.body?.audience || '').slice(0, 200);
    const llm = createLlm(config);
    const job = jobs.start({
      type: 'series',
      key: 'new-series',
      run: async (jlog) => {
        const r = await generateSeries({ idea, production, targetSeconds, language, ending, audience, llm, config, seriesDir, log: jlog });
        return { seriesId: r.series.id, title: r.series.title };
      },
    });
    res.status(202).json(jobView(job));
  }));

  // Small edits from the phone: production mode, length, language, Flow voice names.
  app.patch('/api/series/:sid', route((req, res) => {
    const { file, series } = seriesEntry(req.params.sid);
    const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
    const b = req.body || {};
    raw.format = raw.format || {};
    if (b.production !== undefined) raw.format.production = b.production;
    if (b.flowModel !== undefined) raw.format.flow_model = b.flowModel;
    if (b.targetSeconds !== undefined) raw.format.target_duration_s = Number(b.targetSeconds);
    if (b.language !== undefined) raw.format.language = String(b.language);
    if (b.ending !== undefined) raw.format.ending = b.ending;
    if (b.visualStyle !== undefined) raw.visual_style = String(b.visualStyle);
    for (const edit of Array.isArray(b.characters) ? b.characters : []) {
      const c = raw.characters.find((x) => x.id === edit?.id);
      if (!c) throw new HttpError(404, `character "${edit?.id}" not found`);
      c.voice = c.voice || {};
      if (edit.flowVoice !== undefined) c.voice.flow_voice = String(edit.flowVoice).slice(0, 60);
      if (edit.voiceDescription !== undefined) c.voice.description = String(edit.voiceDescription).slice(0, 200);
      if (edit.visual !== undefined) c.visual = String(edit.visual);
      if (edit.wardrobe !== undefined) c.wardrobe = String(edit.wardrobe);
    }
    parseSeries(raw, path.basename(file)); // throws a readable 400 if the edit breaks the bible
    fs.writeFileSync(file, JSON.stringify(raw, null, 2) + '\n');
    log(`series ${series.id} updated from the app`);
    res.json({ ok: true });
  }));

  app.post('/api/series/:sid/characters/:cid/refs/:view', upload.single('file'), route((req, res) => {
    const { series } = seriesEntry(req.params.sid);
    const c = series.characters.find((x) => x.id === safeId(req.params.cid, 'character id'));
    if (!c) throw new HttpError(404, 'character not found');
    if (!REF_VIEWS[req.params.view]) throw new HttpError(400, `view must be one of ${Object.keys(REF_VIEWS).join(', ')}`);
    saveUpload(req.file, path.join(seriesRefsDir(config.outputDir, series.id, c.id), req.params.view), IMAGE_EXTS, 'image');
    res.json({ refs: characterRefs(series, c) });
  }));

  app.delete('/api/series/:sid/characters/:cid/refs/:view', route((req, res) => {
    const { series } = seriesEntry(req.params.sid);
    const c = series.characters.find((x) => x.id === safeId(req.params.cid, 'character id'));
    if (!c || !REF_VIEWS[req.params.view]) throw new HttpError(404, 'not found');
    removeAll(path.join(seriesRefsDir(config.outputDir, series.id, c.id), req.params.view), IMAGE_EXTS.concat(['.jpeg']));
    res.json({ refs: characterRefs(series, c) });
  }));

  app.post('/api/series/:sid/episodes', route((req, res) => {
    const { series } = seriesEntry(req.params.sid);
    const premise = String(req.body?.premise || '').trim();
    if (premise.length < 10) throw new HttpError(400, 'premise must be at least 10 characters');
    const duration = req.body?.durationSeconds ? Number(req.body.durationSeconds) : null;
    if (duration !== null && (!Number.isInteger(duration) || duration < 15 || duration > 600)) throw new HttpError(400, 'durationSeconds must be 15-600');
    const s = structuredClone(series);
    if (duration) s.format.target_duration_s = duration;
    const llm = createLlm(config);
    const job = jobs.start({
      type: 'generate',
      key: `${series.id}/new`,
      run: async (jlog) => {
        const r = await generateEpisode({ series: s, premise, llm, store, config, log: jlog });
        return { episodeId: path.basename(r.dir), title: r.episode.title };
      },
    });
    res.status(202).json(jobView(job));
  }));

  app.get('/api/series/:sid/episodes/:eid', route((req, res) => res.json(episodeDetail(req.params.sid, req.params.eid))));

  // ---------- full story compilations (several episodes -> one long video) ----------
  const compilationView = (c) => ({ name: c.name, url: mediaUrl(c.file), bytes: c.bytes, createdAt: c.createdAt, orientation: c.orientation });

  app.get('/api/series/:sid/compilations', route((req, res) => {
    const { series } = seriesEntry(req.params.sid);
    res.json(listCompilations(config.outputDir, series.id).map(compilationView));
  }));

  app.post('/api/series/:sid/compilations', route((req, res) => {
    const { series } = seriesEntry(req.params.sid);
    const ids = Array.isArray(req.body?.episodeIds) ? req.body.episodeIds : [];
    if (ids.length < 2) throw new HttpError(400, 'pick at least 2 episodes');
    const dirs = ids.map((eid) => episodeDirOf(series.id, eid));
    const formats = ['vertical', 'landscape'].filter((f) => (req.body?.formats ?? ['vertical', 'landscape']).includes(f));
    if (!formats.length) throw new HttpError(400, 'formats must include vertical and/or landscape');
    const title = String(req.body?.title || '').slice(0, 80);
    const job = jobs.start({
      type: 'compile',
      key: `${series.id}/compile`,
      run: async (jlog) => {
        const r = await compileEpisodes({ episodeDirs: dirs, outputDir: config.outputDir, seriesId: series.id, title, formats, log: jlog });
        return { files: r.files.map((f) => path.basename(f)) };
      },
    });
    res.status(202).json(jobView(job));
  }));

  app.delete('/api/series/:sid/compilations/:name', route((req, res) => {
    const { series } = seriesEntry(req.params.sid);
    const name = req.params.name;
    if (!/^[A-Za-z0-9_-]+\.mp4$/.test(name)) throw new HttpError(400, 'invalid name');
    const file = path.join(compilationsDir(config.outputDir, series.id), name);
    if (fs.existsSync(file)) fs.unlinkSync(file);
    res.json(listCompilations(config.outputDir, series.id).map(compilationView));
  }));

  // "Delete" moves the folder to output/<series>/.trash so nothing is lost by a mis-tap.
  app.delete('/api/series/:sid/episodes/:eid', route((req, res) => {
    const { sid, eid } = req.params;
    const dir = episodeDirOf(sid, eid);
    if (jobs.runningFor(`${sid}/${eid}`)) throw new HttpError(409, 'a job is running for this episode');
    const trash = path.join(config.outputDir, sid, '.trash');
    fs.mkdirSync(trash, { recursive: true });
    fs.renameSync(dir, path.join(trash, `${eid}-${Date.now()}`));
    res.json({ ok: true });
  }));

  app.patch('/api/series/:sid/episodes/:eid/shots/:shotId', route((req, res) => {
    const ep = loadEp(req.params.sid, req.params.eid);
    const shot = ep.shotList.shots.find((s) => s.id === req.params.shotId);
    if (!shot) throw new HttpError(404, 'shot not found');
    const allowed = { subjectAction: 'subject_action', settingOverride: 'setting_override', cameraMove: 'camera_move', shotSize: 'shot_size', durationS: 'duration_s' };
    for (const [k, field] of Object.entries(allowed)) if (req.body?.[k] !== undefined) shot[field] = req.body[k];
    const parsed = ShotListSchema.safeParse(ep.shotList);
    if (!parsed.success) throw new HttpError(400, formatZodError(parsed.error).join('; '));
    const fitted = fitShotDurations(parsed.data, ep.screenplay, ep.series).shotList;
    const check = validateShotList(fitted, ep.screenplay, ep.series);
    const blocking = check.errors.filter((e) => !/total duration/.test(e));
    if (blocking.length) throw new HttpError(400, blocking.join('; '));
    fs.writeFileSync(path.join(ep.dir, 'shotlist.json'), JSON.stringify(fitted, null, 2) + '\n');
    writePrompts({ ...ep, shotList: fitted });
    res.json(episodeDetail(req.params.sid, req.params.eid));
  }));

  for (const [kind, exts] of [['image', IMAGE_EXTS], ['video', VIDEO_EXTS]]) {
    app.post(`/api/series/:sid/episodes/:eid/shots/:shotId/${kind}`, upload.single('file'), route((req, res) => {
      const dir = episodeDirOf(req.params.sid, req.params.eid);
      safeId(req.params.shotId, 'shot id');
      saveUpload(req.file, path.join(dir, 'shots', req.params.shotId), exts, kind);
      res.json(episodeDetail(req.params.sid, req.params.eid));
    }));
    app.delete(`/api/series/:sid/episodes/:eid/shots/:shotId/${kind}`, route((req, res) => {
      const dir = episodeDirOf(req.params.sid, req.params.eid);
      safeId(req.params.shotId, 'shot id');
      removeAll(path.join(dir, 'shots', req.params.shotId), exts.concat(['.jpeg']));
      res.json(episodeDetail(req.params.sid, req.params.eid));
    }));
  }

  app.post('/api/series/:sid/episodes/:eid/music', upload.single('file'), route((req, res) => {
    const dir = episodeDirOf(req.params.sid, req.params.eid);
    saveUpload(req.file, path.join(dir, 'audio', 'music'), AUDIO_EXTS, 'music');
    res.json(episodeDetail(req.params.sid, req.params.eid));
  }));

  app.delete('/api/series/:sid/episodes/:eid/music', route((req, res) => {
    const dir = episodeDirOf(req.params.sid, req.params.eid);
    removeAll(path.join(dir, 'audio', 'music'), AUDIO_EXTS);
    res.json(episodeDetail(req.params.sid, req.params.eid));
  }));

  app.post('/api/series/:sid/episodes/:eid/voices', route((req, res) => {
    const { sid, eid } = req.params;
    const ep = loadEp(sid, eid);
    const tts = createTts(req.body?.tts || config.ttsProvider);
    const job = jobs.start({
      type: 'voices',
      key: `${sid}/${eid}`,
      run: async (jlog) => {
        const manifest = await generateVoices({ episodeDir: ep.dir, series: ep.series, screenplay: ep.screenplay, tts, force: Boolean(req.body?.force), log: jlog });
        return { lines: manifest.length, seconds: Number(manifest.reduce((s, m) => s + m.duration_s, 0).toFixed(1)) };
      },
    });
    res.status(202).json(jobView(job));
  }));

  app.post('/api/series/:sid/episodes/:eid/assemble', route((req, res) => {
    const { sid, eid } = req.params;
    const ep = loadEp(sid, eid);
    const body = req.body || {};
    const job = jobs.start({
      type: 'assemble',
      key: `${sid}/${eid}`,
      run: async (jlog) => {
        const r = await assembleEpisode({
          episodeDir: ep.dir,
          shotList: ep.shotList,
          screenplay: ep.screenplay,
          captions: body.captions !== false,
          clipAudio: body.clipAudio !== false,
          bed: body.ambience !== undefined ? body.ambience !== false : !isAiVideo(ep.series),
          tighten: body.tighten !== false,
          musicFile: findMusic(ep.dir, config.outputDir, ep.series.id),
          log: jlog,
        });
        const file = path.join(ep.dir, 'episode.json');
        const e = JSON.parse(fs.readFileSync(file, 'utf8'));
        fs.writeFileSync(file, JSON.stringify({ ...e, status: 'assembled', final_seconds: r.seconds }, null, 2) + '\n');
        return { seconds: r.seconds, captionsBurned: r.captionsBurned, clipSoundShots: r.clipSoundShots };
      },
    });
    res.status(202).json(jobView(job));
  }));

  app.get('/api/jobs/:id', route((req, res) => {
    const job = jobs.get(req.params.id);
    if (!job) throw new HttpError(404, 'job not found (the server may have restarted)');
    res.json(jobView(job));
  }));

  // ---------- files ----------
  app.use('/media', express.static(config.outputDir, { fallthrough: false, dotfiles: 'deny' }));

  if (webDir && fs.existsSync(path.join(webDir, 'index.html'))) {
    app.use(express.static(webDir));
    app.get(/^\/(?!api\/|media\/).*/, (req, res) => res.sendFile(path.join(webDir, 'index.html')));
  }

  // ---------- errors ----------
  app.use((req, res) => res.status(404).json({ error: `no route ${req.method} ${req.path}` }));
  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, next) => {
    const status = err.status || (err instanceof NotFoundError ? 404 : err instanceof ValidationError ? 400 : err.code === 'LIMIT_FILE_SIZE' ? 413 : 500);
    if (status >= 500) log(`API error: ${err.stack || err.message}`);
    res.status(status).json({ error: err.message });
  });

  return app;
}
