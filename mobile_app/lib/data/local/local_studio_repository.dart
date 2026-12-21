import 'dart:io';

import '../../core/network/api_client.dart' show ApiException;
import '../../domain/entities/episode.dart';
import '../../domain/entities/job.dart';
import '../../domain/entities/publish_kit.dart';
import '../../domain/entities/series.dart';
import '../../domain/repositories/studio_repository.dart';
import '../mappers.dart';
import 'engine/json_util.dart';
import 'engine/llm.dart';
import 'engine/prompts.dart';
import 'engine/publish_prompts.dart';
import 'engine/shot_prompts.dart';
import 'engine/validation.dart';
import 'local_jobs.dart';
import 'local_store.dart';
import 'phone_renderer.dart';

/// Phone mode: the whole studio on the phone. Script by Gemini (your API key), clips from Google Flow in your Photos,
/// render with FFmpeg on the phone. It returns the same data shapes as the PC studio API, so every screen works as is.
class LocalStudioRepository implements StudioRepository {
  final LocalStore store;
  final Future<String?> Function() geminiKey;
  final bool Function() isPro; // free version: "Made with ScenaAI" watermark
  final List<String> Function() geminiModels;
  final LocalJobs _jobs = LocalJobs();
  final PhoneRenderer _renderer = PhoneRenderer();

  LocalStudioRepository({required this.store, required this.geminiKey, required this.geminiModels, bool Function()? isPro})
      : isPro = isPro ?? (() => false);

  static const _views = ['front', 'three_quarter', 'profile'];

  // ---------------------------------------------------------------- helpers

  Never _fail(String message, [int status = 400]) => throw ApiException(message, statusCode: status);

  Future<GeminiClient> _llm(void Function(String) log) async {
    final key = await geminiKey();
    if (key == null || key.isEmpty) _fail('Add your Gemini API key in Settings first (phone mode).');
    return GeminiClient(apiKey: key, models: geminiModels(), log: log);
  }

  JsonMap _seriesRaw(String sid) {
    final f = store.seriesFile(sid);
    if (!f.existsSync()) _fail('series "$sid" not found', 404);
    return store.readJson(f);
  }

  JsonMap _series(String sid) {
    final r = checkSeries(_seriesRaw(sid));
    if (!r.ok) _fail('series "$sid" is invalid: ${r.errors.join('; ')}');
    return r.data!;
  }

  Directory _epDir(String sid, String eid) {
    final d = store.episodeDir(sid, eid);
    if (!File('${d.path}/episode.json').existsSync()) _fail('episode "$eid" not found', 404);
    return d;
  }

  String _url(File? f) => f == null ? '' : LocalStore.url(f);
  String? _optUrl(File? f) => f == null ? null : LocalStore.url(f);

  List<File> _refFiles(String sid, String cid) {
    final out = <File>[];
    for (final v in _views) {
      final f = store.findMedia(store.refsDir(sid, cid), v, imageExts);
      if (f != null) out.add(f);
    }
    return out;
  }

  List<JsonMap> _characterRefs(JsonMap series, JsonMap c) {
    final sid = str(series['id']);
    final cid = str(c['id']);
    final existing = _refFiles(sid, cid);
    return [
      for (final v in _views)
        () {
          final f = store.findMedia(store.refsDir(sid, cid), v, imageExts);
          final others = existing.where((e) => f == null || e.path != f.path).isNotEmpty;
          return {'view': v, 'url': _optUrl(f), 'prompt': 'Generate an image. ${buildRefPrompt(c, v, others)}'};
        }(),
    ];
  }

  JsonMap _characterView(JsonMap series, JsonMap c) {
    final voice = mapOf(c['voice']);
    return {
      'id': c['id'],
      'name': c['name'],
      'role': c['role'],
      'visual': c['visual'],
      'wardrobe': c['wardrobe'],
      'voice': str(voice['kokoro_voice']),
      'voiceDescription': str(voice['description']),
      'flowVoice': str(voice['flow_voice']),
      'refs': _characterRefs(series, c),
    };
  }

  JsonMap _seriesView(JsonMap s) {
    final f = mapOf(s['format']);
    return {
      'id': s['id'],
      'title': s['title'],
      'genre': s['genre'],
      'tone': s['tone'],
      'audience': str(s['audience']),
      'targetSeconds': f['target_duration_s'],
      'production': f['production'],
      'flowModel': f['flow_model'],
      'language': f['language'],
      'ending': f['ending'],
      'visualStyle': s['visual_style'],
    };
  }

  JsonMap _episodeSummary(String sid, Directory dir) {
    final ep = store.readJson(File('${dir.path}/episode.json'));
    final shotsFile = File('${dir.path}/shotlist.json');
    final ids = shotsFile.existsSync() ? mapsOf(store.readJson(shotsFile)['shots']).map((s) => str(s['id'])).toList() : <String>[];
    final shotsDir = Directory('${dir.path}/shots');
    final finalFile = store.findMedia(dir, 'final', const ['.mp4']);
    return {
      'id': LocalStore.nameOf(dir),
      'number': ep['number'],
      'title': ep['title'],
      'logline': ep['logline'],
      'status': ep['status'],
      'createdAt': ep['created_at'],
      'shots': ids.length,
      'images': ids.where((id) => store.findMedia(shotsDir, id, imageExts) != null).length,
      'videos': ids.where((id) => store.findMedia(shotsDir, id, videoExts) != null).length,
      'hasVoices': false,
      'finalUrl': _optUrl(finalFile),
    };
  }

  List<JsonMap> _episodes(String sid) {
    final list = store.episodeDirs(sid).map((d) => _episodeSummary(sid, d)).toList()
      ..sort((a, b) => intOf(b['number']).compareTo(intOf(a['number'])));
    return list;
  }

  ({JsonMap series, JsonMap outline, JsonMap screenplay, JsonMap shotList, Directory dir}) _loadEpisode(String sid, String eid) {
    final dir = _epDir(sid, eid);
    JsonMap series;
    try {
      series = _series(sid);
    } catch (_) {
      series = checkSeries(store.readJson(File('${dir.path}/series.snapshot.json'))).data ?? _fail('series bible missing');
    }
    JsonMap read(String name) => store.readJson(File('${dir.path}/$name'));
    return (series: series, outline: read('outline.json'), screenplay: read('screenplay.json'), shotList: read('shotlist.json'), dir: dir);
  }

  JsonMap _episodeDetail(String sid, String eid) {
    final ep = _loadEpisode(sid, eid);
    final prompts = buildShotPrompts(series: ep.series, screenplay: ep.screenplay, shotList: ep.shotList);
    final chars = {for (final c in mapsOf(ep.series['characters'])) str(c['id']): c};
    final shotsDir = Directory('${ep.dir.path}/shots');
    final shotById = {for (final s in mapsOf(ep.shotList['shots'])) str(s['id']): s};
    var creditsLeft = 0;

    final shots = prompts.map((p) {
      final id = str(p['shot_id']);
      final shot = shotById[id]!;
      final charIds = strsOf(p['reference_ids']);
      final refs = [
        for (final cid in charIds)
          for (final f in _refFiles(sid, cid)) {'characterId': cid, 'url': _url(f)}
      ];
      final names = charIds.where((cid) => refs.any((r) => r['characterId'] == cid)).map((cid) => str(chars[cid]?['name'] ?? cid)).toList();
      final image = store.findMedia(shotsDir, id, imageExts);
      final video = store.findMedia(shotsDir, id, videoExts);
      final flow = mapOf(p['flow']);
      if (video == null) creditsLeft += intOf(flow['credits']);
      return {
        'id': id,
        'sceneId': p['scene_id'],
        'kind': p['kind'],
        'animatePriority': p['animate_priority'],
        'startS': p['start_s'],
        'durationS': p['duration_s'],
        'shotSize': shot['shot_size'],
        'cameraMove': p['camera_move'],
        'subjectAction': shot['subject_action'],
        'settingOverride': str(shot['setting_override']),
        'characters': [for (final cid in charIds) {'id': cid, 'name': str(chars[cid]?['name'] ?? cid)}],
        'dialogue': [
          for (final d in mapsOf(p['dialogue'])) {'lineId': d['line_id'], 'speaker': d['speaker'], 'text': d['text'], 'emotion': d['emotion']}
        ],
        'sfx': p['sfx'],
        'imagePrompt': 'Generate an image. ${buildShotImagePrompt(p, names)}',
        'videoPrompt': p['video_prompt'],
        'flow': {
          'model': flow['model'],
          'modelLabel': flow['model_label'],
          'credits': flow['credits'],
          'seconds': flow['seconds'],
          'talking': flow['talking'],
          'prompt': flow['prompt'],
          'tip': flow['tip'],
          'continuesFrom': flow['continues_from'],
          'speakers': [
            for (final sp in mapsOf(flow['speakers']))
              {'characterId': sp['character_id'], 'name': sp['name'], 'flowVoice': sp['flow_voice'], 'description': sp['description']}
          ],
        },
        'referenceImages': refs,
        'imageUrl': _optUrl(image),
        'videoUrl': _optUrl(video),
      };
    }).toList();

    final total = flowCreditsEstimate(prompts);
    final running = _jobs.runningFor('$sid/$eid');
    return {
      'summary': _episodeSummary(sid, ep.dir),
      'series': _seriesView(ep.series),
      'flowCredits': {'total': total, 'remaining': creditsLeft, 'withRetries': (total * retryFactor).ceil()},
      'outline': ep.outline,
      'screenplay': ep.screenplay,
      'characters': [for (final c in chars.values) _characterView(ep.series, c)],
      'shots': shots,
      'voices': const <dynamic>[],
      'musicUrl': _optUrl(store.findMedia(ep.dir, 'music', audioExts)),
      'finalUrl': _optUrl(store.findMedia(ep.dir, 'final', const ['.mp4'])),
      'captionsUrl': null,
      'runningJob': running == null ? null : _jobJson(running),
      'options': {'shotSizes': shotSizes, 'cameraMoves': cameraMoves},
    };
  }

  JsonMap _jobJson(Job j) => {'id': j.id, 'type': j.type, 'status': j.status, 'logs': j.logs, 'error': j.error, 'result': j.result};

  EpisodeDetail _detail(String sid, String eid) => EpisodeMapper.detail(_episodeDetail(sid, eid));

  String _uniqueSeriesId(String wanted) {
    final taken = <String>{};
    for (final f in store.seriesFiles()) {
      taken.add(LocalStore.nameOf(f).replaceAll('.json', ''));
      try {
        taken.add(str(store.readJson(f)['id']));
      } catch (_) {}
    }
    final base = slugify(wanted.isEmpty ? 'series' : wanted, 32);
    var id = base;
    for (var i = 2; taken.contains(id); i++) {
      id = '$base-$i';
    }
    return id;
  }

  // ---------------------------------------------------------------- StudioRepository

  @override
  Future<ServerInfo> health() async =>
      ServerInfo(name: 'ScenaAI (phone)', host: 'This phone', provider: 'gemini', model: geminiModels().first);

  @override
  Future<List<SeriesSummary>> listSeries() async {
    return store.seriesFiles().map((f) {
      try {
        final r = checkSeries(store.readJson(f));
        if (!r.ok) return SeriesMapper.summary({'id': null, 'file': LocalStore.nameOf(f), 'error': r.errors.join('; ')});
        final s = r.data!;
        final sid = str(s['id']);
        return SeriesMapper.summary({
          ..._seriesView(s),
          'characters': [
            for (final c in mapsOf(s['characters']))
              {'id': c['id'], 'name': c['name'], 'refUrl': _optUrl(_refFiles(sid, str(c['id'])).firstOrNull)}
          ],
          'episodes': store.episodeDirs(sid).length,
          'file': LocalStore.nameOf(f),
        });
      } catch (e) {
        return SeriesMapper.summary({'id': null, 'file': LocalStore.nameOf(f), 'error': e.toString()});
      }
    }).toList();
  }

  @override
  Future<SeriesDetail> getSeries(String seriesId) async {
    final s = _series(seriesId);
    return SeriesMapper.detail({
      ..._seriesView(s),
      'characters': [for (final c in mapsOf(s['characters'])) _characterView(s, c)],
      'locations': [for (final l in mapsOf(s['locations'])) {'id': l['id'], 'name': l['name'], 'visual': l['visual']}],
      'episodes': _episodes(seriesId),
    });
  }

  @override
  Future<Job> createSeries(NewSeriesRequest r) async {
    if (r.idea.trim().length < 10) _fail('describe the series idea in at least 10 characters');
    return _jobs.start(
      type: 'series',
      key: 'new-series',
      run: (log) async {
        final llm = await _llm(log);
        final production = productionToJson(r.production);
        log('New series from your idea using ${llm.name}');
        final data = await runStage(
          llm: llm,
          stage: 'series',
          log: log,
          prompt: seriesPrompt(
            idea: r.idea.trim(),
            production: production,
            targetSeconds: r.targetSeconds,
            language: r.language,
            ending: r.ending,
            audience: r.audience,
          ),
          check: checkSeries,
        );
        final id = _uniqueSeriesId(str(data['id']).isEmpty ? str(data['title']) : str(data['id']));
        final series = {
          ...data,
          'id': id,
          'format': {
            ...mapOf(data['format']),
            'target_duration_s': r.targetSeconds,
            'language': r.language,
            'ending': r.ending,
            'production': production,
          },
        };
        store.writeJson(store.seriesFile(id), series);
        log('Saved: ${mapsOf(series['characters']).map((c) => c['name']).join(', ')}');
        return {'seriesId': id, 'title': series['title']};
      },
    );
  }

  @override
  Future<void> updateSeries(String seriesId,
      {Production? production, bool? omniForTalking, int? targetSeconds, String? language, String? characterId, String? flowVoice}) async {
    final raw = _seriesRaw(seriesId);
    final f = mapOf(raw['format']);
    if (production != null) f['production'] = productionToJson(production);
    if (omniForTalking != null) f['flow_model'] = omniForTalking ? 'auto' : 'lite';
    if (targetSeconds != null) f['target_duration_s'] = targetSeconds;
    if (language != null) f['language'] = language;
    raw['format'] = f;
    if (characterId != null && flowVoice != null) {
      final chars = mapsOf(raw['characters']);
      final c = chars.where((x) => x['id'] == characterId).firstOrNull ?? _fail('character "$characterId" not found', 404);
      c['voice'] = {...mapOf(c['voice']), 'flow_voice': flowVoice};
      raw['characters'] = chars;
    }
    final check = checkSeries(raw);
    if (!check.ok) _fail(check.errors.join('; '));
    store.writeJson(store.seriesFile(seriesId), raw);
  }

  @override
  Future<Job> createEpisode(String seriesId, String premise, {int? durationSeconds}) async {
    if (premise.trim().length < 10) _fail('premise must be at least 10 characters');
    final series = _series(seriesId);
    final format = {...mapOf(series['format']), if (durationSeconds != null) 'target_duration_s': durationSeconds};
    final s = {...series, 'format': format};
    return _jobs.start(
      type: 'generate',
      key: '$seriesId/new',
      run: (log) async {
        final llm = await _llm(log);
        final previous = store.episodeDirs(seriesId).map((d) => store.readJson(File('${d.path}/episode.json'))).toList()
          ..sort((a, b) => intOf(a['number']).compareTo(intOf(b['number'])));
        final number = previous.isEmpty ? 1 : previous.map((e) => intOf(e['number'])).reduce((a, b) => a > b ? a : b) + 1;
        log('Episode $number of "${s['title']}" using ${llm.name}');

        final outline = await runStage(
          llm: llm,
          stage: 'outline',
          log: log,
          prompt: outlinePrompt(series: s, premise: premise.trim(), previousEpisodes: previous),
          check: (raw) => checkOutline(raw, s),
        );
        final screenplay = await runStage(
          llm: llm,
          stage: 'screenplay',
          log: log,
          prompt: screenplayPrompt(series: s, outline: outline),
          check: (raw) => checkScreenplay(raw, outline, s),
        );
        final rawShots = await runStage(
          llm: llm,
          stage: 'shotlist',
          log: log,
          prompt: shotlistPrompt(series: s, screenplay: screenplay),
          check: (raw) => checkShotList(raw, screenplay, s),
        );
        final shotList = fitShotDurations(rawShots, screenplay, s);
        final shots = mapsOf(shotList['shots']);

        final slug = slugify(str(outline['title']));
        final eid = 'ep-${number.toString().padLeft(2, '0')}-$slug';
        final dir = store.episodeDir(seriesId, eid);
        if (dir.existsSync()) _fail('episode folder already exists');
        Directory('${dir.path}/shots').createSync(recursive: true);
        store.writeJson(File('${dir.path}/episode.json'), {
          'number': number,
          'series_id': seriesId,
          'title': outline['title'],
          'logline': outline['logline'],
          'cliffhanger': outline['cliffhanger'],
          'premise': premise.trim(),
          'status': 'scripted',
          'total_seconds': shots.fold<double>(0, (sum, x) => sum + numOf(x['duration_s'])),
          'shots': shots.length,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
        store.writeJson(File('${dir.path}/series.snapshot.json'), s);
        store.writeJson(File('${dir.path}/outline.json'), outline);
        store.writeJson(File('${dir.path}/screenplay.json'), screenplay);
        store.writeJson(File('${dir.path}/shotlist.json'), shotList);
        log('Done: ${shots.length} shots');
        return {'episodeId': eid, 'title': outline['title']};
      },
    );
  }

  @override
  Future<EpisodeDetail> getEpisode(String seriesId, String episodeId) async => _detail(seriesId, episodeId);

  @override
  Future<void> deleteEpisode(String seriesId, String episodeId) async {
    if (_jobs.runningFor('$seriesId/$episodeId') != null) _fail('a job is running for this episode', 409);
    _epDir(seriesId, episodeId).deleteSync(recursive: true);
  }

  /// After posting: delete the clips, images and video of an episode but keep its script (for the next episodes).
  @override
  Future<EpisodeDetail> freeSpace(String seriesId, String episodeId) async {
    final dir = _epDir(seriesId, episodeId);
    final shots = Directory('${dir.path}/shots');
    if (shots.existsSync()) shots.deleteSync(recursive: true);
    shots.createSync();
    store.removeMedia(dir, 'final', const ['.mp4']);
    store.removeMedia(dir, 'music', audioExts);
    store.removeMedia(dir, 'cover', imageExts);
    store.removeMedia(dir, 'thumbnail', imageExts);
    final epFile = File('${dir.path}/episode.json');
    store.writeJson(epFile, {...store.readJson(epFile), 'status': 'posted'});
    return _detail(seriesId, episodeId);
  }

  @override
  Future<EpisodeDetail> updateShot(String seriesId, String episodeId, String shotId,
      {String? subjectAction, String? settingOverride, String? cameraMove, String? shotSize}) async {
    final ep = _loadEpisode(seriesId, episodeId);
    final shots = mapsOf(ep.shotList['shots']);
    final shot = shots.where((s) => s['id'] == shotId).firstOrNull ?? _fail('shot not found', 404);
    if (subjectAction != null) shot['subject_action'] = subjectAction;
    if (settingOverride != null) shot['setting_override'] = settingOverride;
    if (cameraMove != null) shot['camera_move'] = cameraMove;
    if (shotSize != null) shot['shot_size'] = shotSize;
    final updated = {...ep.shotList, 'shots': shots};
    final schema = checkShotListSchema(updated);
    if (!schema.ok) _fail(schema.errors.join('; '));
    final fitted = fitShotDurations(schema.data!, ep.screenplay, ep.series);
    final check = checkShotList(fitted, ep.screenplay, ep.series);
    final blocking = check.errors.where((e) => !e.contains('total duration')).toList();
    if (blocking.isNotEmpty) _fail(blocking.join('; '));
    store.writeJson(File('${ep.dir.path}/shotlist.json'), fitted);
    return _detail(seriesId, episodeId);
  }

  @override
  Future<EpisodeDetail> uploadShotMedia(String seriesId, String episodeId, String shotId, ShotMedia media, String filePath) async {
    final dir = Directory('${_epDir(seriesId, episodeId).path}/shots');
    store.saveMedia(filePath, dir, shotId, media == ShotMedia.image ? imageExts : videoExts);
    return _detail(seriesId, episodeId);
  }

  @override
  Future<EpisodeDetail> deleteShotMedia(String seriesId, String episodeId, String shotId, ShotMedia media) async {
    final dir = Directory('${_epDir(seriesId, episodeId).path}/shots');
    store.removeMedia(dir, shotId, media == ShotMedia.image ? imageExts : videoExts);
    return _detail(seriesId, episodeId);
  }

  List<CharacterRef> _refsOf(String seriesId, String characterId) {
    final s = _series(seriesId);
    final c = mapsOf(s['characters']).where((x) => x['id'] == characterId).firstOrNull ?? _fail('character not found', 404);
    return _characterRefs(s, c).map(SeriesMapper.ref).toList();
  }

  @override
  Future<List<CharacterRef>> uploadCharacterRef(String seriesId, String characterId, String view, String filePath) async {
    if (!_views.contains(view)) _fail('unknown view $view');
    store.saveMedia(filePath, store.refsDir(seriesId, characterId), view, imageExts);
    return _refsOf(seriesId, characterId);
  }

  @override
  Future<List<CharacterRef>> deleteCharacterRef(String seriesId, String characterId, String view) async {
    store.removeMedia(store.refsDir(seriesId, characterId), view, imageExts);
    return _refsOf(seriesId, characterId);
  }

  @override
  Future<EpisodeDetail> uploadMusic(String seriesId, String episodeId, String filePath) async {
    store.saveMedia(filePath, _epDir(seriesId, episodeId), 'music', audioExts);
    return _detail(seriesId, episodeId);
  }

  @override
  Future<EpisodeDetail> deleteMusic(String seriesId, String episodeId) async {
    store.removeMedia(_epDir(seriesId, episodeId), 'music', audioExts);
    return _detail(seriesId, episodeId);
  }

  @override
  Future<Job> generateVoices(String seriesId, String episodeId, {bool force = false}) async =>
      _fail('Local voices are made by the PC studio. In phone mode the Flow clips speak the dialogue themselves.');

  @override
  Future<Job> assemble(String seriesId, String episodeId,
      {bool tighten = true, bool? ambience, bool captions = true, bool clipAudio = true}) async {
    final ep = _loadEpisode(seriesId, episodeId);
    final lineText = <String, String>{};
    for (final sc in mapsOf(ep.screenplay['scenes'])) {
      for (final l in mapsOf(sc['lines'])) {
        lineText[str(l['id'])] = str(l['text']);
      }
    }
    final shotsDir = Directory('${ep.dir.path}/shots');
    final shots = [
      for (final s in mapsOf(ep.shotList['shots']))
        RenderShot(
          id: str(s['id']),
          plannedSeconds: numOf(s['duration_s'], 4),
          clipPath: store.findMedia(shotsDir, str(s['id']), videoExts)?.path,
          imagePath: store.findMedia(shotsDir, str(s['id']), imageExts)?.path,
          lines: strsOf(s['line_ids']).map((id) => lineText[id] ?? '').where((t) => t.isNotEmpty).toList(),
        )
    ];
    final music = store.findMedia(ep.dir, 'music', audioExts)?.path;
    return _jobs.start(
      type: 'assemble',
      key: '$seriesId/$episodeId',
      run: (log) async {
        log('Rendering ${shots.length} shots on the phone (keep the app open)...');
        final out = File('${ep.dir.path}/final.${DateTime.now().millisecondsSinceEpoch}.mp4');
        store.removeMedia(ep.dir, 'final', const ['.mp4']);
        final seconds = await _renderer.renderEpisode(
          shots: shots,
          outFile: out,
          work: Directory('${ep.dir.path}/.build'),
          musicPath: music,
          captions: captions,
          clipAudio: clipAudio,
          watermark: !isPro(),
          log: log,
        );
        final epFile = File('${ep.dir.path}/episode.json');
        store.writeJson(epFile, {...store.readJson(epFile), 'status': 'assembled', 'final_seconds': seconds});
        log('Done: ${seconds.toStringAsFixed(1)}s');
        // The post kit comes with the first render; a failure here never fails the render.
        if (!File('${ep.dir.path}/publish.json').existsSync()) {
          try {
            log('Writing titles, captions and thumbnails...');
            await _makePublishKit(seriesId, episodeId, log);
          } catch (e) {
            log('Post kit skipped: $e (make it from "Post kit")');
          }
        }
        return {'seconds': seconds, 'captionsBurned': captions};
      },
    );
  }

  // ---------------------------------------------------------------- auto idea

  @override
  Future<String> suggestEpisodeIdea(String seriesId) async {
    final series = _series(seriesId);
    final previous = store.episodeDirs(seriesId).map((d) => store.readJson(File('${d.path}/episode.json'))).toList()
      ..sort((a, b) => intOf(a['number']).compareTo(intOf(b['number'])));
    final llm = await _llm((_) {});
    final idea = await runStage(
      llm: llm,
      stage: 'idea',
      log: (_) {},
      maxRepairs: 1,
      prompt: episodeIdeaPrompt(series: series, previousEpisodes: previous),
      check: (raw) {
        final p = str(raw['premise']).trim();
        return p.length < 20
            ? CheckResult(const ['"premise" must be 3-6 sentences'], const [])
            : CheckResult(const [], const [], {'premise': p});
      },
    );
    return str(idea['premise']);
  }

  // ---------------------------------------------------------------- post kit

  @override
  Future<PublishKit?> getPublishKit(String seriesId, String episodeId) async {
    final dir = _epDir(seriesId, episodeId);
    final file = File('${dir.path}/publish.json');
    if (!file.existsSync()) return null;
    final j = store.readJson(file);
    final yt = mapOf(j['youtube']);
    final cover = store.findMedia(dir, 'cover', imageExts);
    final thumb = store.findMedia(dir, 'thumbnail', imageExts);
    return PublishKit(
      youtubeTitle: str(yt['title']),
      youtubeDescription: str(yt['description']),
      youtubeTags: strsOf(yt['tags']),
      tiktokCaption: str(mapOf(j['tiktok'])['caption']),
      facebookCaption: str(mapOf(j['facebook'])['caption']),
      instagramCaption: str(mapOf(j['instagram'])['caption']),
      pinnedComment: str(j['pinned_comment']),
      hookText: str(j['hook_text_en']),
      coverUrl: cover == null ? null : LocalStore.url(cover),
      thumbnailUrl: thumb == null ? null : LocalStore.url(thumb),
      createdAt: DateTime.tryParse(str(j['created_at'])),
    );
  }

  @override
  Future<Job> createPublishKit(String seriesId, String episodeId) async {
    _loadEpisode(seriesId, episodeId); // 404 early
    return _jobs.start(
      type: 'publish',
      key: '$seriesId/$episodeId',
      run: (log) async {
        await _makePublishKit(seriesId, episodeId, log);
        return {'done': true};
      },
    );
  }

  Future<void> _makePublishKit(String seriesId, String episodeId, void Function(String) log) async {
    final ep = _loadEpisode(seriesId, episodeId);
    final info = store.readJson(File('${ep.dir.path}/episode.json'));
    final shots = mapsOf(ep.shotList['shots']);
    final llm = await _llm(log);
    final kit = await runStage(
      llm: llm,
      stage: 'post kit',
      log: log,
      system: publishSystemPrompt,
      prompt: publishKitPrompt(
        series: ep.series,
        outline: ep.outline,
        screenplay: ep.screenplay,
        episodeNumber: intOf(info['number'], 1),
        shots: shots,
      ),
      check: (raw) => checkPublishKit(raw, shots.map((s) => str(s['id'])).toSet()),
    );
    store.writeJson(File('${ep.dir.path}/publish.json'), {...kit, 'created_at': DateTime.now().toUtc().toIso8601String()});

    // Thumbnail frame: the chosen shot's clip (middle) or image, else the final video.
    final shotsDir = Directory('${ep.dir.path}/shots');
    final shotId = str(kit['thumbnail_shot_id']);
    String? source;
    var at = 0.0;
    final clip = shotId.isEmpty ? null : store.findMedia(shotsDir, shotId, videoExts);
    final image = shotId.isEmpty ? null : store.findMedia(shotsDir, shotId, imageExts);
    if (clip != null) {
      source = clip.path;
      final shot = shots.where((s) => s['id'] == shotId).firstOrNull;
      at = numOf(shot?['duration_s'], 4) / 2;
    } else if (image != null) {
      source = image.path;
    } else {
      final fin = store.findMedia(ep.dir, 'final', const ['.mp4']);
      if (fin != null) {
        source = fin.path;
        at = numOf(info['final_seconds'], 20) * 0.35;
      }
    }
    if (source == null) {
      log('No clip, image or video yet: thumbnails are made after you add clips.');
      return;
    }
    log('Making thumbnails...');
    store.removeMedia(ep.dir, 'cover', imageExts);
    store.removeMedia(ep.dir, 'thumbnail', imageExts);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await _renderer.makeThumbnails(
      source: source,
      atSeconds: at,
      text: thumbnailLines(str(kit['hook_text_en'])),
      vertical: File('${ep.dir.path}/cover.$stamp.jpg'),
      landscape: File('${ep.dir.path}/thumbnail.$stamp.jpg'),
      work: Directory('${ep.dir.path}/.thumbs'),
    );
    log('Post kit ready.');
  }

  @override
  Future<List<Compilation>> listCompilations(String seriesId) async {
    final dir = store.compilationsDir(seriesId);
    if (!dir.existsSync()) return [];
    final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.mp4')).toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return [
      for (final f in files)
        CompilationMapper.compilation({
          'name': LocalStore.nameOf(f),
          'url': LocalStore.url(f),
          'bytes': f.lengthSync(),
          'createdAt': f.lastModifiedSync().toIso8601String(),
          'orientation': f.path.endsWith('-landscape.mp4') ? 'landscape' : 'vertical',
        })
    ];
  }

  @override
  Future<Job> createCompilation(String seriesId, List<String> episodeIds,
      {required String title, required bool vertical, required bool landscape}) async {
    if (episodeIds.length < 2) _fail('pick at least 2 episodes');
    final finals = <String>[];
    for (final eid in episodeIds) {
      final f = store.findMedia(_epDir(seriesId, eid), 'final', const ['.mp4']) ?? _fail('render $eid first');
      finals.add(f.path);
    }
    final stamp = DateTime.now().toIso8601String().substring(0, 16).replaceAll(RegExp('[-:T]'), '');
    return _jobs.start(
      type: 'compile',
      key: '$seriesId/compile',
      run: (log) async {
        final files = await _renderer.compile(
          finals: finals,
          outDir: store.compilationsDir(seriesId),
          baseName: '$stamp-${slugify(title.isEmpty ? 'full-story' : title, 40)}',
          vertical: vertical,
          landscape: landscape,
          log: log,
        );
        log('Done');
        return {'files': files.map(LocalStore.nameOf).toList()};
      },
    );
  }

  @override
  Future<List<Compilation>> deleteCompilation(String seriesId, String name) async {
    final f = File('${store.compilationsDir(seriesId).path}/$name');
    if (name.contains('/') || name.contains('..')) _fail('invalid name');
    if (f.existsSync()) f.deleteSync();
    return listCompilations(seriesId);
  }

  @override
  Future<Job> getJob(String jobId) async => _jobs.get(jobId) ?? _fail('job not found (the app was restarted)', 404);
}
