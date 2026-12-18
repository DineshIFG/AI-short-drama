import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/job.dart';
import '../../domain/entities/series.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/job_poller.dart';
import 'series_list_cubit.dart' show LoadStatus;

class SeriesDetailState extends Equatable {
  final LoadStatus status;
  final SeriesDetail? series;
  final String? error;
  final Job? generateJob;
  final String? createdEpisodeId; // set once when a new episode is written; the page opens it
  final String? message;
  final int messageId;

  const SeriesDetailState({
    this.status = LoadStatus.loading,
    this.series,
    this.error,
    this.generateJob,
    this.createdEpisodeId,
    this.message,
    this.messageId = 0,
  });

  SeriesDetailState copyWith({
    LoadStatus? status,
    SeriesDetail? series,
    String? error,
    Job? generateJob,
    bool clearJob = false,
    String? createdEpisodeId,
    bool clearCreated = false,
    String? message,
  }) =>
      SeriesDetailState(
        status: status ?? this.status,
        series: series ?? this.series,
        error: error,
        generateJob: clearJob ? null : generateJob ?? this.generateJob,
        createdEpisodeId: clearCreated ? null : createdEpisodeId ?? this.createdEpisodeId,
        message: message ?? this.message,
        messageId: message != null ? messageId + 1 : messageId,
      );

  @override
  List<Object?> get props => [status, series, error, generateJob, createdEpisodeId, messageId];
}

class SeriesDetailCubit extends Cubit<SeriesDetailState> {
  final StudioRepository _repo;
  final String seriesId;
  late final JobPoller _poller = JobPoller(_repo);

  SeriesDetailCubit(this._repo, this.seriesId) : super(const SeriesDetailState());

  Future<void> load({bool silent = false}) async {
    if (!silent) emit(state.copyWith(status: LoadStatus.loading));
    try {
      emit(state.copyWith(status: LoadStatus.ready, series: await _repo.getSeries(seriesId)));
    } catch (e) {
      if (silent && state.series != null) {
        emit(state.copyWith(message: e.toString()));
      } else {
        emit(state.copyWith(status: LoadStatus.error, error: e.toString()));
      }
    }
  }

  Future<void> createEpisode(String premise, {int? durationSeconds}) async {
    try {
      final job = await _repo.createEpisode(seriesId, premise, durationSeconds: durationSeconds);
      _poller.watch(job, (j) async {
        if (isClosed) return;
        emit(state.copyWith(generateJob: j));
        if (j.isDone) {
          await load(silent: true);
          if (!isClosed) emit(state.copyWith(createdEpisodeId: j.result?['episodeId']?.toString()));
        }
      });
    } catch (e) {
      emit(state.copyWith(message: e.toString()));
    }
  }

  Future<void> updateSettings({Production? production, bool? omniForTalking, int? targetSeconds, String? language}) async {
    try {
      await _repo.updateSeries(seriesId,
          production: production, omniForTalking: omniForTalking, targetSeconds: targetSeconds, language: language);
      await load(silent: true);
      emit(state.copyWith(message: 'Series settings saved - applies to new episodes'));
    } catch (e) {
      emit(state.copyWith(message: e.toString()));
    }
  }

  Future<void> deleteEpisode(String episodeId) async {
    try {
      await _repo.deleteEpisode(seriesId, episodeId);
      await load(silent: true);
      emit(state.copyWith(message: 'Episode moved to the trash folder on your PC'));
    } catch (e) {
      emit(state.copyWith(message: e.toString()));
    }
  }

  void consumeCreated() => emit(state.copyWith(clearCreated: true, clearJob: true));
  void dismissJob() => emit(state.copyWith(clearJob: true));

  @override
  Future<void> close() {
    _poller.stop();
    return super.close();
  }
}
