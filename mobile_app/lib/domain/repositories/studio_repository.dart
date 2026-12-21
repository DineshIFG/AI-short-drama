import '../entities/episode.dart';
import '../entities/job.dart';
import '../entities/publish_kit.dart';
import '../entities/series.dart';

enum ShotMedia { image, video }

class ServerInfo {
  final String name;
  final String host;
  final String provider;
  final String model;

  const ServerInfo({required this.name, required this.host, required this.provider, required this.model});
}

/// Everything the app needs from the studio server on your PC.
abstract class StudioRepository {
  Future<ServerInfo> health();

  Future<List<SeriesSummary>> listSeries();
  Future<SeriesDetail> getSeries(String seriesId);
  Future<Job> createSeries(NewSeriesRequest request);
  Future<void> updateSeries(
    String seriesId, {
    Production? production,
    bool? omniForTalking,
    int? targetSeconds,
    String? language,
    String? characterId,
    String? flowVoice,
  });

  Future<Job> createEpisode(String seriesId, String premise, {int? durationSeconds});
  Future<EpisodeDetail> getEpisode(String seriesId, String episodeId);
  Future<void> deleteEpisode(String seriesId, String episodeId);

  /// Phone mode: after posting, delete an episode's clips, images and video but keep its script.
  Future<EpisodeDetail> freeSpace(String seriesId, String episodeId);

  /// Post kit (titles, captions, hashtags, thumbnails). Null until it is made.
  Future<PublishKit?> getPublishKit(String seriesId, String episodeId);
  Future<Job> createPublishKit(String seriesId, String episodeId);

  /// The AI's idea for the next episode, as a premise the user can edit.
  Future<String> suggestEpisodeIdea(String seriesId);

  Future<EpisodeDetail> updateShot(
    String seriesId,
    String episodeId,
    String shotId, {
    String? subjectAction,
    String? settingOverride,
    String? cameraMove,
    String? shotSize,
  });

  Future<EpisodeDetail> uploadShotMedia(String seriesId, String episodeId, String shotId, ShotMedia media, String filePath);
  Future<EpisodeDetail> deleteShotMedia(String seriesId, String episodeId, String shotId, ShotMedia media);

  Future<List<CharacterRef>> uploadCharacterRef(String seriesId, String characterId, String view, String filePath);
  Future<List<CharacterRef>> deleteCharacterRef(String seriesId, String characterId, String view);

  Future<EpisodeDetail> uploadMusic(String seriesId, String episodeId, String filePath);
  Future<EpisodeDetail> deleteMusic(String seriesId, String episodeId);

  Future<Job> generateVoices(String seriesId, String episodeId, {bool force = false});
  Future<Job> assemble(
    String seriesId,
    String episodeId, {
    bool tighten = true,
    bool? ambience,
    bool captions = true,
    bool clipAudio = true,
  });

  Future<List<Compilation>> listCompilations(String seriesId);
  Future<Job> createCompilation(String seriesId, List<String> episodeIds, {required String title, required bool vertical, required bool landscape});
  Future<List<Compilation>> deleteCompilation(String seriesId, String name);

  Future<Job> getJob(String jobId);
}
