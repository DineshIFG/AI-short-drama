import '../core/network/api_client.dart';
import '../domain/entities/episode.dart';
import '../domain/entities/job.dart';
import '../domain/entities/publish_kit.dart';
import '../domain/entities/series.dart';
import '../domain/repositories/studio_repository.dart';
import 'mappers.dart';

class StudioRepositoryImpl implements StudioRepository {
  final ApiClient _api;

  StudioRepositoryImpl(this._api);

  String _series(String s) => '/api/series/${Uri.encodeComponent(s)}';
  String _ep(String s, String e) => '${_series(s)}/episodes/${Uri.encodeComponent(e)}';
  Json _map(dynamic data) => data is Map ? Json.from(data) : <String, dynamic>{};
  List<CharacterRef> _refs(dynamic data) =>
      ((_map(data)['refs'] as List?) ?? const []).whereType<Map>().map((r) => SeriesMapper.ref(Json.from(r))).toList();

  @override
  Future<ServerInfo> health() async => ServerMapper.info(_map(await _api.get('/api/health', timeout: const Duration(seconds: 8))));

  @override
  Future<List<SeriesSummary>> listSeries() async {
    final data = await _api.get('/api/series');
    return (data as List).whereType<Map>().map((e) => SeriesMapper.summary(Json.from(e))).toList();
  }

  @override
  Future<SeriesDetail> getSeries(String seriesId) async => SeriesMapper.detail(_map(await _api.get(_series(seriesId))));

  @override
  Future<Job> createSeries(NewSeriesRequest r) async => JobMapper.job(_map(await _api.post('/api/series', {
        'idea': r.idea,
        'production': productionToJson(r.production),
        'targetSeconds': r.targetSeconds,
        'language': r.language,
        'ending': r.ending,
        'audience': r.audience,
      })));

  @override
  Future<void> updateSeries(String seriesId,
      {Production? production, bool? omniForTalking, int? targetSeconds, String? language, String? characterId, String? flowVoice}) async {
    await _api.patch(_series(seriesId), {
      if (production != null) 'production': productionToJson(production),
      if (omniForTalking != null) 'flowModel': omniForTalking ? 'auto' : 'lite',
      if (targetSeconds != null) 'targetSeconds': targetSeconds,
      if (language != null) 'language': language,
      if (characterId != null && flowVoice != null)
        'characters': [
          {'id': characterId, 'flowVoice': flowVoice}
        ],
    });
  }

  @override
  Future<Job> createEpisode(String seriesId, String premise, {int? durationSeconds}) async =>
      JobMapper.job(_map(await _api.post('${_series(seriesId)}/episodes', {
        'premise': premise,
        if (durationSeconds != null) 'durationSeconds': durationSeconds,
      })));

  @override
  Future<EpisodeDetail> getEpisode(String seriesId, String episodeId) async =>
      EpisodeMapper.detail(_map(await _api.get(_ep(seriesId, episodeId))));

  @override
  Future<void> deleteEpisode(String seriesId, String episodeId) => _api.delete(_ep(seriesId, episodeId));

  @override
  Future<String> suggestEpisodeIdea(String seriesId) async =>
      throw const ApiException('Auto idea works in phone mode for now. Type the premise here, or switch to phone mode in Settings.');

  @override
  Future<PublishKit?> getPublishKit(String seriesId, String episodeId) async => null;

  @override
  Future<Job> createPublishKit(String seriesId, String episodeId) async =>
      throw const ApiException('The post kit (titles, captions, thumbnails) is made in phone mode for now.');

  @override
  Future<EpisodeDetail> freeSpace(String seriesId, String episodeId) async =>
      throw const ApiException('Free up space is for phone mode. On the PC, delete the episode folder instead.');

  @override
  Future<EpisodeDetail> updateShot(String seriesId, String episodeId, String shotId,
      {String? subjectAction, String? settingOverride, String? cameraMove, String? shotSize}) async {
    final body = <String, dynamic>{
      if (subjectAction != null) 'subjectAction': subjectAction,
      if (settingOverride != null) 'settingOverride': settingOverride,
      if (cameraMove != null) 'cameraMove': cameraMove,
      if (shotSize != null) 'shotSize': shotSize,
    };
    return EpisodeMapper.detail(_map(await _api.patch('${_ep(seriesId, episodeId)}/shots/$shotId', body)));
  }

  @override
  Future<EpisodeDetail> uploadShotMedia(String seriesId, String episodeId, String shotId, ShotMedia media, String filePath) async =>
      EpisodeMapper.detail(_map(await _api.upload('${_ep(seriesId, episodeId)}/shots/$shotId/${media.name}', filePath)));

  @override
  Future<EpisodeDetail> deleteShotMedia(String seriesId, String episodeId, String shotId, ShotMedia media) async =>
      EpisodeMapper.detail(_map(await _api.delete('${_ep(seriesId, episodeId)}/shots/$shotId/${media.name}')));

  @override
  Future<List<CharacterRef>> uploadCharacterRef(String seriesId, String characterId, String view, String filePath) async =>
      _refs(await _api.upload('${_series(seriesId)}/characters/$characterId/refs/$view', filePath));

  @override
  Future<List<CharacterRef>> deleteCharacterRef(String seriesId, String characterId, String view) async =>
      _refs(await _api.delete('${_series(seriesId)}/characters/$characterId/refs/$view'));

  @override
  Future<EpisodeDetail> uploadMusic(String seriesId, String episodeId, String filePath) async =>
      EpisodeMapper.detail(_map(await _api.upload('${_ep(seriesId, episodeId)}/music', filePath)));

  @override
  Future<EpisodeDetail> deleteMusic(String seriesId, String episodeId) async =>
      EpisodeMapper.detail(_map(await _api.delete('${_ep(seriesId, episodeId)}/music')));

  @override
  Future<Job> generateVoices(String seriesId, String episodeId, {bool force = false}) async =>
      JobMapper.job(_map(await _api.post('${_ep(seriesId, episodeId)}/voices', {'force': force})));

  @override
  Future<Job> assemble(String seriesId, String episodeId,
          {bool tighten = true, bool? ambience, bool captions = true, bool clipAudio = true}) async =>
      JobMapper.job(_map(await _api.post('${_ep(seriesId, episodeId)}/assemble', {
        'tighten': tighten,
        if (ambience != null) 'ambience': ambience,
        'captions': captions,
        'clipAudio': clipAudio,
      })));

  List<Compilation> _compilations(dynamic data) =>
      (data is List ? data : const []).whereType<Map>().map((c) => CompilationMapper.compilation(Json.from(c))).toList();

  @override
  Future<List<Compilation>> listCompilations(String seriesId) async => _compilations(await _api.get('${_series(seriesId)}/compilations'));

  @override
  Future<Job> createCompilation(String seriesId, List<String> episodeIds,
          {required String title, required bool vertical, required bool landscape}) async =>
      JobMapper.job(_map(await _api.post('${_series(seriesId)}/compilations', {
        'episodeIds': episodeIds,
        'title': title,
        'formats': [if (vertical) 'vertical', if (landscape) 'landscape'],
      })));

  @override
  Future<List<Compilation>> deleteCompilation(String seriesId, String name) async =>
      _compilations(await _api.delete('${_series(seriesId)}/compilations/${Uri.encodeComponent(name)}'));

  @override
  Future<Job> getJob(String jobId) async => JobMapper.job(_map(await _api.get('/api/jobs/$jobId')));
}
