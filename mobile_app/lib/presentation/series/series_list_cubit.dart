import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/job.dart';
import '../../domain/entities/series.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/job_poller.dart';

enum LoadStatus { loading, ready, error }

class SeriesListState extends Equatable {
  final LoadStatus status;
  final List<SeriesSummary> series;
  final String? error;
  final Job? createJob;
  final String? createdSeriesId; // set once when a new series is ready; the page opens it

  const SeriesListState({this.status = LoadStatus.loading, this.series = const [], this.error, this.createJob, this.createdSeriesId});

  SeriesListState copyWith({
    LoadStatus? status,
    List<SeriesSummary>? series,
    String? error,
    Job? createJob,
    bool clearJob = false,
    String? createdSeriesId,
    bool clearCreated = false,
  }) =>
      SeriesListState(
        status: status ?? this.status,
        series: series ?? this.series,
        error: error,
        createJob: clearJob ? null : createJob ?? this.createJob,
        createdSeriesId: clearCreated ? null : createdSeriesId ?? this.createdSeriesId,
      );

  @override
  List<Object?> get props => [status, series, error, createJob, createdSeriesId];
}

class SeriesListCubit extends Cubit<SeriesListState> {
  final StudioRepository _repo;
  late final JobPoller _poller = JobPoller(_repo);

  SeriesListCubit(this._repo) : super(const SeriesListState());

  Future<void> load({bool silent = false}) async {
    if (!silent) emit(state.copyWith(status: LoadStatus.loading));
    try {
      emit(state.copyWith(status: LoadStatus.ready, series: await _repo.listSeries()));
    } catch (e) {
      if (!silent || state.series.isEmpty) emit(state.copyWith(status: LoadStatus.error, error: e.toString()));
    }
  }

  Future<void> createSeries(NewSeriesRequest request) async {
    try {
      final job = await _repo.createSeries(request);
      _poller.watch(job, (j) async {
        if (isClosed) return;
        emit(state.copyWith(createJob: j));
        if (j.isDone) {
          await load(silent: true);
          if (!isClosed) emit(state.copyWith(createdSeriesId: j.result?['seriesId']?.toString()));
        }
      });
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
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
