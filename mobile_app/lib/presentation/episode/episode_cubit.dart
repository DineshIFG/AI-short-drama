import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/storage/credit_store.dart';
import '../../core/utils/media_actions.dart';
import '../../domain/entities/episode.dart';
import '../../domain/entities/job.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/job_poller.dart';
import '../series/series_list_cubit.dart' show LoadStatus;

class EpisodeState extends Equatable {
  final LoadStatus status;
  final EpisodeDetail? detail;
  final String? error;
  final Set<String> busy; // e.g. "SH03:video", "SH03:edit", "music"
  final Job? job;
  final String? message; // one-shot snackbar text
  final bool messageIsError;
  final int messageId;

  const EpisodeState({
    this.status = LoadStatus.loading,
    this.detail,
    this.error,
    this.busy = const {},
    this.job,
    this.message,
    this.messageIsError = false,
    this.messageId = 0,
  });

  EpisodeState copyWith({
    LoadStatus? status,
    EpisodeDetail? detail,
    String? error,
    Set<String>? busy,
    Job? job,
    String? message,
    bool messageIsError = false,
  }) =>
      EpisodeState(
        status: status ?? this.status,
        detail: detail ?? this.detail,
        error: error,
        busy: busy ?? this.busy,
        job: job ?? this.job,
        message: message ?? this.message,
        messageIsError: message != null ? messageIsError : this.messageIsError,
        messageId: message != null ? messageId + 1 : messageId,
      );

  bool isBusy(String key) => busy.contains(key);
  bool get jobRunning => job?.isRunning ?? false;

  @override
  List<Object?> get props => [status, detail, error, busy, job, messageId];
}

class EpisodeCubit extends Cubit<EpisodeState> {
  final StudioRepository _repo;
  final String seriesId;
  final String episodeId;
  final CreditStore? _credits;
  late final JobPoller _poller = JobPoller(_repo);

  EpisodeCubit(this._repo, this.seriesId, this.episodeId, {CreditStore? credits})
      : _credits = credits,
        super(const EpisodeState());

  Future<void> load({bool silent = false}) async {
    if (!silent) emit(state.copyWith(status: LoadStatus.loading));
    try {
      final detail = await _repo.getEpisode(seriesId, episodeId);
      emit(state.copyWith(status: LoadStatus.ready, detail: detail));
      final running = detail.runningJob;
      if (running != null && running.isRunning && state.job?.id != running.id) _watch(running);
    } catch (e) {
      if (silent && state.detail != null) {
        emit(state.copyWith(message: e.toString(), messageIsError: true));
      } else {
        emit(state.copyWith(status: LoadStatus.error, error: e.toString()));
      }
    }
  }

  /// Run an action that returns a fresh EpisodeDetail, with a busy flag and a snackbar.
  Future<bool> _act(String key, Future<EpisodeDetail> Function() action, {String? success}) async {
    emit(state.copyWith(busy: {...state.busy, key}));
    try {
      final detail = await action();
      emit(state.copyWith(detail: detail, busy: {...state.busy}..remove(key), message: success));
      return true;
    } catch (e) {
      emit(state.copyWith(busy: {...state.busy}..remove(key), message: e.toString(), messageIsError: true));
      return false;
    }
  }

  // ---------- shots ----------
  Future<void> pickAndUpload(String shotId, ShotMedia media) async {
    final path = media == ShotMedia.image ? await pickImageFromGallery() : await pickVideoFromGallery();
    if (path == null) return;
    int credits = 0;
    for (final s in state.detail?.shots ?? const <Shot>[]) {
      if (s.id == shotId && !s.hasVideo) credits = s.flow.credits; // replacing a clip is not counted twice
    }
    final ok = await _act(
      '$shotId:${media.name}',
      () => _repo.uploadShotMedia(seriesId, episodeId, shotId, media, path),
      success: media == ShotMedia.video ? '$shotId clip added' : '$shotId image added',
    );
    final isAiVideo = state.detail?.isAiVideo ?? false;
    if (ok && media == ShotMedia.video && isAiVideo && credits > 0) await _credits?.addUsed(credits);
  }

  /// Fills the shots that have no clip yet, in shot order, with the clips picked (in tap order).
  Future<void> addClipsInOrder() async {
    final d = state.detail;
    if (d == null) return;
    final targets = d.shots.where((s) => !s.hasVideo).toList();
    if (targets.isEmpty) {
      emit(state.copyWith(message: 'Every shot already has a clip. Open a shot to replace its clip.'));
      return;
    }
    final paths = await pickVideosFromGallery();
    if (paths.isEmpty) return;
    final n = paths.length < targets.length ? paths.length : targets.length;
    emit(state.copyWith(busy: {...state.busy, 'bulk'}));
    var added = 0;
    String? error;
    for (var i = 0; i < n; i++) {
      final shot = targets[i];
      emit(state.copyWith(busy: {...state.busy, '${shot.id}:video'}));
      try {
        final detail = await _repo.uploadShotMedia(seriesId, episodeId, shot.id, ShotMedia.video, paths[i]);
        added++;
        emit(state.copyWith(detail: detail, busy: {...state.busy}..remove('${shot.id}:video')));
        if (detail.isAiVideo && shot.flow.credits > 0) await _credits?.addUsed(shot.flow.credits);
      } catch (e) {
        error = '${shot.id}: $e';
        emit(state.copyWith(busy: {...state.busy}..remove('${shot.id}:video')));
        break;
      }
    }
    final parts = <String>[
      if (added > 0) 'Added $added clip${added == 1 ? '' : 's'} (${targets.first.id} to ${targets[added - 1].id})',
      if (paths.length > n) '${paths.length - n} extra ignored',
      if (targets.length > added && error == null) '${targets.length - added} shot${targets.length - added == 1 ? '' : 's'} still need a clip',
      if (error != null) error,
    ];
    emit(state.copyWith(busy: {...state.busy}..remove('bulk'), message: parts.join(' · '), messageIsError: error != null));
  }

  Future<void> deleteShotMedia(String shotId, ShotMedia media) => _act(
        '$shotId:${media.name}',
        () => _repo.deleteShotMedia(seriesId, episodeId, shotId, media),
        success: media == ShotMedia.video ? '$shotId clip removed' : '$shotId image removed',
      );

  Future<bool> updateShot(String shotId, {String? subjectAction, String? settingOverride, String? cameraMove, String? shotSize}) => _act(
        '$shotId:edit',
        () => _repo.updateShot(seriesId, episodeId, shotId,
            subjectAction: subjectAction, settingOverride: settingOverride, cameraMove: cameraMove, shotSize: shotSize),
        success: '$shotId updated - prompts rebuilt',
      );

  Future<void> freeSpace() => _act('free', () => _repo.freeSpace(seriesId, episodeId), success: 'Space freed - script kept');

  // ---------- music ----------
  Future<void> uploadMusic() async {
    final path = await pickAudioFile();
    if (path == null) return;
    await _act('music', () => _repo.uploadMusic(seriesId, episodeId, path), success: 'Music added');
  }

  Future<void> deleteMusic() => _act('music', () => _repo.deleteMusic(seriesId, episodeId), success: 'Music removed');

  // ---------- jobs ----------
  Future<void> generateVoices({bool force = false}) => _startJob(() => _repo.generateVoices(seriesId, episodeId, force: force));

  Future<void> assemble({bool tighten = true, bool? ambience, bool captions = true, bool clipAudio = true}) => _startJob(
        () => _repo.assemble(seriesId, episodeId, tighten: tighten, ambience: ambience, captions: captions, clipAudio: clipAudio),
      );

  Future<void> _startJob(Future<Job> Function() start) async {
    if (state.jobRunning) return;
    try {
      _watch(await start());
    } catch (e) {
      emit(state.copyWith(message: e.toString(), messageIsError: true));
    }
  }

  void _watch(Job job) {
    _poller.watch(job, (j) {
      if (isClosed) return;
      final prev = state.job; // read BEFORE emitting the new job state
      final finished = !j.isRunning && (prev == null || prev.id != j.id || prev.isRunning);
      emit(state.copyWith(job: j));
      if (finished) {
        emit(state.copyWith(
          message: j.isDone ? '${j.label}: done' : '${j.label} failed: ${j.error ?? 'unknown error'}',
          messageIsError: !j.isDone,
        ));
        load(silent: true);
      }
    });
  }

  @override
  Future<void> close() {
    _poller.stop();
    return super.close();
  }
}
