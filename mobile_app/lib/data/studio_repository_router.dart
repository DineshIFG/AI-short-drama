import '../domain/entities/episode.dart';
import '../domain/entities/job.dart';
import '../domain/entities/publish_kit.dart';
import '../domain/entities/series.dart';
import '../domain/repositories/studio_repository.dart';

/// Sends every call to the active studio: the PC server or the on-phone studio. Screens never know which.
class StudioRepositoryRouter implements StudioRepository {
  StudioRepository active;

  StudioRepositoryRouter(this.active);

  @override
  Future<ServerInfo> health() => active.health();
  @override
  Future<List<SeriesSummary>> listSeries() => active.listSeries();
  @override
  Future<SeriesDetail> getSeries(String seriesId) => active.getSeries(seriesId);
  @override
  Future<Job> createSeries(NewSeriesRequest request) => active.createSeries(request);
  @override
  Future<void> updateSeries(String seriesId,
          {Production? production, bool? omniForTalking, int? targetSeconds, String? language, String? characterId, String? flowVoice}) =>
      active.updateSeries(seriesId,
          production: production,
          omniForTalking: omniForTalking,
          targetSeconds: targetSeconds,
          language: language,
          characterId: characterId,
          flowVoice: flowVoice);
  @override
  Future<Job> createEpisode(String seriesId, String premise, {int? durationSeconds}) =>
      active.createEpisode(seriesId, premise, durationSeconds: durationSeconds);
  @override
  Future<EpisodeDetail> getEpisode(String seriesId, String episodeId) => active.getEpisode(seriesId, episodeId);
  @override
  Future<void> deleteEpisode(String seriesId, String episodeId) => active.deleteEpisode(seriesId, episodeId);
  @override
  Future<EpisodeDetail> freeSpace(String seriesId, String episodeId) => active.freeSpace(seriesId, episodeId);
  @override
  Future<String> suggestEpisodeIdea(String seriesId) => active.suggestEpisodeIdea(seriesId);
  @override
  Future<PublishKit?> getPublishKit(String seriesId, String episodeId) => active.getPublishKit(seriesId, episodeId);
  @override
  Future<Job> createPublishKit(String seriesId, String episodeId) => active.createPublishKit(seriesId, episodeId);
  @override
  Future<EpisodeDetail> updateShot(String seriesId, String episodeId, String shotId,
          {String? subjectAction, String? settingOverride, String? cameraMove, String? shotSize}) =>
      active.updateShot(seriesId, episodeId, shotId,
          subjectAction: subjectAction, settingOverride: settingOverride, cameraMove: cameraMove, shotSize: shotSize);
  @override
  Future<EpisodeDetail> uploadShotMedia(String seriesId, String episodeId, String shotId, ShotMedia media, String filePath) =>
      active.uploadShotMedia(seriesId, episodeId, shotId, media, filePath);
  @override
  Future<EpisodeDetail> deleteShotMedia(String seriesId, String episodeId, String shotId, ShotMedia media) =>
      active.deleteShotMedia(seriesId, episodeId, shotId, media);
  @override
  Future<List<CharacterRef>> uploadCharacterRef(String seriesId, String characterId, String view, String filePath) =>
      active.uploadCharacterRef(seriesId, characterId, view, filePath);
  @override
  Future<List<CharacterRef>> deleteCharacterRef(String seriesId, String characterId, String view) =>
      active.deleteCharacterRef(seriesId, characterId, view);
  @override
  Future<EpisodeDetail> uploadMusic(String seriesId, String episodeId, String filePath) => active.uploadMusic(seriesId, episodeId, filePath);
  @override
  Future<EpisodeDetail> deleteMusic(String seriesId, String episodeId) => active.deleteMusic(seriesId, episodeId);
  @override
  Future<Job> generateVoices(String seriesId, String episodeId, {bool force = false}) =>
      active.generateVoices(seriesId, episodeId, force: force);
  @override
  Future<Job> assemble(String seriesId, String episodeId, {bool tighten = true, bool? ambience, bool captions = true, bool clipAudio = true}) =>
      active.assemble(seriesId, episodeId, tighten: tighten, ambience: ambience, captions: captions, clipAudio: clipAudio);
  @override
  Future<List<Compilation>> listCompilations(String seriesId) => active.listCompilations(seriesId);
  @override
  Future<Job> createCompilation(String seriesId, List<String> episodeIds, {required String title, required bool vertical, required bool landscape}) =>
      active.createCompilation(seriesId, episodeIds, title: title, vertical: vertical, landscape: landscape);
  @override
  Future<List<Compilation>> deleteCompilation(String seriesId, String name) => active.deleteCompilation(seriesId, name);
  @override
  Future<Job> getJob(String jobId) => active.getJob(jobId);
}
