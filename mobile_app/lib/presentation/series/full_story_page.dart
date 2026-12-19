import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../pro/paywall_page.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/media_actions.dart';
import '../../domain/entities/episode.dart';
import '../../domain/entities/job.dart';
import '../../domain/entities/series.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/job_poller.dart';
import '../common/widgets.dart';
import '../episode/widgets/studio_video_player.dart';

// ---------------------------------------------------------------- state

class FullStoryState extends Equatable {
  final bool loading;
  final List<Compilation> items;
  final Job? job;
  final String? message;
  final bool messageIsError;
  final int messageId;

  const FullStoryState({this.loading = true, this.items = const [], this.job, this.message, this.messageIsError = false, this.messageId = 0});

  FullStoryState copyWith({bool? loading, List<Compilation>? items, Job? job, String? message, bool messageIsError = false}) => FullStoryState(
        loading: loading ?? this.loading,
        items: items ?? this.items,
        job: job ?? this.job,
        message: message ?? this.message,
        messageIsError: message != null ? messageIsError : this.messageIsError,
        messageId: message != null ? messageId + 1 : messageId,
      );

  @override
  List<Object?> get props => [loading, items, job, messageId];
}

class FullStoryCubit extends Cubit<FullStoryState> {
  final StudioRepository _repo;
  final String seriesId;
  late final JobPoller _poller = JobPoller(_repo);

  FullStoryCubit(this._repo, this.seriesId) : super(const FullStoryState());

  Future<void> load() async {
    try {
      emit(state.copyWith(loading: false, items: await _repo.listCompilations(seriesId)));
    } catch (e) {
      emit(state.copyWith(loading: false, message: e.toString(), messageIsError: true));
    }
  }

  Future<void> make(List<String> episodeIds, {required String title, required bool vertical, required bool landscape}) async {
    try {
      final job = await _repo.createCompilation(seriesId, episodeIds, title: title, vertical: vertical, landscape: landscape);
      _poller.watch(job, (j) async {
        if (isClosed) return;
        emit(state.copyWith(job: j));
        if (!j.isRunning) {
          await load();
          if (!isClosed) {
            emit(state.copyWith(message: j.isDone ? 'Full story ready' : 'Failed: ${j.error ?? 'unknown error'}', messageIsError: !j.isDone));
          }
        }
      });
    } catch (e) {
      emit(state.copyWith(message: e.toString(), messageIsError: true));
    }
  }

  Future<void> delete(String name) async {
    try {
      emit(state.copyWith(items: await _repo.deleteCompilation(seriesId, name), message: 'Deleted'));
    } catch (e) {
      emit(state.copyWith(message: e.toString(), messageIsError: true));
    }
  }

  @override
  Future<void> close() {
    _poller.stop();
    return super.close();
  }
}

// ---------------------------------------------------------------- page

/// Several rendered episodes joined into one long video (vertical and/or 16:9 for normal YouTube). No Flow credits.
class FullStoryPage extends StatelessWidget {
  final SeriesDetail series;

  const FullStoryPage({super.key, required this.series});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (ctx) => FullStoryCubit(ctx.read<StudioRepository>(), series.id)..load(),
        child: _FullStoryView(series: series),
      );
}

class _FullStoryView extends StatefulWidget {
  final SeriesDetail series;

  const _FullStoryView({required this.series});

  @override
  State<_FullStoryView> createState() => _FullStoryViewState();
}

class _FullStoryViewState extends State<_FullStoryView> {
  late final List<EpisodeSummary> _rendered = widget.series.episodes.where((e) => e.isRendered).toList()
    ..sort((a, b) => a.number.compareTo(b.number));
  late final Set<String> _selected = {for (final e in _rendered) e.id};
  late final TextEditingController _title = TextEditingController(text: '${widget.series.title} - Full story');
  bool _vertical = true;
  bool _landscape = true;
  String? _playing;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _make(FullStoryCubit cubit) async {
    if (!await requirePro(context, 'The full-story video and the 16:9 YouTube version are Pro features.')) return;
    final ids = [for (final e in _rendered) if (_selected.contains(e.id)) e.id];
    cubit.make(ids, title: _title.text.trim(), vertical: _vertical, landscape: _landscape);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<FullStoryCubit, FullStoryState>(
      listenWhen: (a, b) => a.messageId != b.messageId && b.message != null,
      listener: (context, state) => showSnack(context, state.message!, error: state.messageIsError),
      builder: (context, state) {
        final cubit = context.read<FullStoryCubit>();
        final media = context.read<MediaActions>();
        final running = state.job?.isRunning ?? false;
        final canMake = !running && _selected.length >= 2 && (_vertical || _landscape);
        return Scaffold(
          appBar: studioAppBar(context, title: const Text('Full story')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            children: [
              const Panel(
                borderGradient: AppColors.brandGradient,
                child: Text(
                  'Join episodes into one long video for YouTube. Post the episodes as Shorts / Reels / TikTok during the '
                  'week, then the full story as a normal YouTube video. It reuses your clips, so it costs no Flow credits.',
                  style: TextStyle(height: 1.45),
                ),
              ),
              const SectionTitle('Episodes to join'),
              if (_rendered.length < 2)
                const EmptyState(
                  icon: Icons.video_collection_outlined,
                  title: 'Render 2 episodes first',
                  message: 'Only episodes with a rendered video can be joined.',
                )
              else ...[
                Panel(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(children: [
                    for (final e in _rendered)
                      CheckboxListTile(
                        value: _selected.contains(e.id),
                        onChanged: (v) => setState(() => v == true ? _selected.add(e.id) : _selected.remove(e.id)),
                        title: Text('Ep ${e.number} · ${e.title}', maxLines: 1, overflow: TextOverflow.ellipsis),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                  ]),
                ),
                const SizedBox(height: 12),
                TextField(controller: _title, decoration: fieldDecoration(label: 'Title')),
                const SizedBox(height: 12),
                Wrap(spacing: 8, children: [
                  FilterChip(
                    selected: _vertical,
                    onSelected: (v) => setState(() => _vertical = v),
                    avatar: const Icon(Icons.stay_current_portrait_rounded, size: 18),
                    label: const Text('Vertical 9:16'),
                  ),
                  FilterChip(
                    selected: _landscape,
                    onSelected: (v) => setState(() => _landscape = v),
                    avatar: const Icon(Icons.stay_current_landscape_rounded, size: 18),
                    label: const Text('YouTube 16:9'),
                  ),
                ]),
                const SizedBox(height: 14),
                if (state.job != null) ...[JobCard(job: state.job!), const SizedBox(height: 12)],
                GradientButton(
                  label: 'Make full story (${_selected.length} episodes)',
                  icon: Icons.movie_creation_rounded,
                  busy: running,
                  onPressed: canMake ? () => _make(cubit) : null,
                ),
              ],
              const SectionTitle('Your full stories'),
              if (state.loading)
                const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
              else if (state.items.isEmpty)
                const Text('None yet.', style: TextStyle(color: AppColors.textMuted))
              else
                for (final c in state.items) ...[
                  Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Pill(c.landscape ? 'YOUTUBE 16:9' : 'VERTICAL 9:16', color: c.landscape ? AppColors.red : AppColors.cyan),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(c.sizeLabel, style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
                        ),
                        IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => cubit.delete(c.name),
                        ),
                      ]),
                      Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      if (_playing == c.name)
                        StudioVideoPlayer(url: c.url, aspectRatio: c.landscape ? 16 / 9 : 9 / 16, autoPlay: true)
                      else
                        OutlinedButton.icon(
                          onPressed: () => setState(() => _playing = c.name),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Play'),
                        ),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                          child: Builder(
                            builder: (btn) => GradientButton(
                              label: 'Share / Post',
                              icon: Icons.ios_share_rounded,
                              onPressed: () => media.share(btn, c.url, c.name.replaceAll('.mp4', ''), text: _title.text.trim()),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => media.saveVideoToPhotos(context, c.url, c.name.replaceAll('.mp4', '')),
                            icon: const Icon(Icons.download_rounded),
                            label: const Text('Save'),
                          ),
                        ),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 12),
                ],
            ],
          ),
        );
      },
    );
  }
}
