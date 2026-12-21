import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/billing/pro_store.dart';
import '../pro/paywall_page.dart';
import '../session/session_cubit.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/media_actions.dart';
import '../../domain/entities/episode.dart';
import '../../domain/entities/series.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/credit_budget.dart';
import '../common/widgets.dart';
import '../episode/episode_page.dart';
import 'full_story_page.dart';
import 'character_sheet.dart';
import 'series_detail_cubit.dart';
import 'series_list_cubit.dart' show LoadStatus;

class SeriesDetailPage extends StatelessWidget {
  final String seriesId;

  const SeriesDetailPage({super.key, required this.seriesId});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (ctx) => SeriesDetailCubit(ctx.read<StudioRepository>(), seriesId)..load(),
        child: const _SeriesDetailView(),
      );
}

class _SeriesDetailView extends StatelessWidget {
  const _SeriesDetailView();

  Future<void> _openEpisode(BuildContext context, String episodeId) async {
    final cubit = context.read<SeriesDetailCubit>();
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => EpisodePage(seriesId: cubit.seriesId, episodeId: episodeId),
    ));
    cubit.load(silent: true);
  }

  Future<void> _newEpisode(BuildContext context, SeriesDetail series) async {
    final cubit = context.read<SeriesDetailCubit>();
    if (context.read<SessionCubit>().state.isPhone && series.episodes.length >= FreeLimits.episodesPerSeries) {
      final ok = await requirePro(context, 'The free version makes ${FreeLimits.episodesPerSeries} episodes per series. Go Pro to keep the story going.');
      if (!ok || !context.mounted) return;
    }
    final result = await showModalBottomSheet<(String, int)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _NewEpisodeSheet(series: series),
    );
    if (result != null) await cubit.createEpisode(result.$1, durationSeconds: result.$2);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SeriesDetailCubit, SeriesDetailState>(
      listenWhen: (a, b) => a.messageId != b.messageId || (b.createdEpisodeId != null && a.createdEpisodeId != b.createdEpisodeId),
      listener: (context, state) {
        final created = state.createdEpisodeId;
        if (created != null) {
          context.read<SeriesDetailCubit>().consumeCreated();
          _openEpisode(context, created);
        } else if (state.message != null) {
          showSnack(context, state.message!);
        }
      },
      builder: (context, state) {
        final s = state.series;
        final generating = state.generateJob?.isRunning ?? false;
        return Scaffold(
          appBar: studioAppBar(
            context,
            title: Text(s?.title ?? 'Series'),
            actions: [
              if (s != null)
                IconButton(
                  tooltip: 'Full story',
                  icon: const Icon(Icons.video_collection_rounded),
                  onPressed: () => _openFullStory(context, s),
                ),
              if (s != null)
                IconButton(
                  tooltip: 'Series settings',
                  icon: const Icon(Icons.tune_rounded),
                  onPressed: () => _showSettings(context, s),
                ),
            ],
          ),
          floatingActionButton: s == null
              ? null
              : FloatingActionButton.extended(
                  onPressed: generating ? null : () => _newEpisode(context, s),
                  backgroundColor: AppColors.violet,
                  foregroundColor: Colors.white,
                  icon: generating
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.auto_awesome_rounded),
                  label: Text(generating ? 'Writing...' : 'New episode', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
          body: _body(context, state),
        );
      },
    );
  }

  Widget _body(BuildContext context, SeriesDetailState state) {
    final cubit = context.read<SeriesDetailCubit>();
    final s = state.series;
    if (s == null) {
      if (state.status == LoadStatus.error) return ErrorView(message: state.error ?? 'Unknown error', onRetry: cubit.load);
      return const Center(child: CircularProgressIndicator());
    }
    final job = state.generateJob;
    final ai = s.production == Production.aiVideo;
    return RefreshIndicator(
      onRefresh: () => cubit.load(silent: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
        children: [
          // ---- header ----
          Panel(
            borderGradient: ai ? AppColors.brandGradient : AppColors.warmGradient,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Pill(s.production.label, color: ai ? AppColors.cyan : AppColors.orange, icon: ai ? Icons.movie_filter_rounded : Icons.photo),
                const SizedBox(width: 8),
                Pill('${s.targetSeconds}s · ${languageName(s.language)}', color: AppColors.violet),
              ]),
              const SizedBox(height: 10),
              Text(s.genre, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 2),
              Text(s.tone, style: const TextStyle(color: AppColors.textMuted)),
              if (s.visualStyle.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(s.visualStyle, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.35)),
              ],
            ]),
          ),
          if (ai) ...[const SizedBox(height: 12), const CreditBudgetCard()],
          // ---- cast ----
          SectionTitle('Cast', trailing: Text('${s.characters.where((c) => c.refCount > 0).length}/${s.characters.length} with photos',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted))),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: s.characters.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, i) {
                final c = s.characters[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => showCharacterSheet(context, seriesId: s.id, character: c, onChanged: () => cubit.load(silent: true)),
                  child: SizedBox(
                    width: 78,
                    child: Column(children: [
                      Stack(children: [
                        Avatar(name: c.name, url: c.avatarUrl, size: 66),
                        if (c.refCount == 0)
                          const Positioned(right: 0, top: 0, child: Icon(Icons.add_circle, color: AppColors.orange, size: 20)),
                      ]),
                      const SizedBox(height: 6),
                      Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(c.flowVoice.isEmpty ? 'tap to set up' : c.flowVoice,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    ]),
                  ),
                );
              },
            ),
          ),
          // ---- episodes ----
          SectionTitle('Episodes',
              trailing: s.episodes.where((e) => e.isRendered).length >= 2
                  ? TextButton.icon(
                      onPressed: () => _openFullStory(context, s),
                      icon: const Icon(Icons.video_collection_rounded, size: 18),
                      label: const Text('Full story'),
                    )
                  : null),
          if (job != null) ...[JobCard(job: job, onDismiss: cubit.dismissJob), const SizedBox(height: 12)],
          if (s.episodes.isEmpty && job == null)
            const EmptyState(
              icon: Icons.movie_creation_outlined,
              title: 'No episodes yet',
              message: 'Tap "New episode" and type what happens. The AI writes the script, the shots and every prompt.',
            ),
          for (final e in s.episodes) ...[
            _EpisodeCard(
              episode: e,
              onTap: () => _openEpisode(context, e.id),
              onDelete: () => _confirmDelete(context, e),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  void _openFullStory(BuildContext context, SeriesDetail s) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => FullStoryPage(series: s)));
  }

  Future<void> _confirmDelete(BuildContext context, EpisodeSummary e) async {
    final cubit = context.read<SeriesDetailCubit>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${e.title}"?'),
        content: const Text('It is moved to a .trash folder on your PC, so you can still get it back there.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await cubit.deleteEpisode(e.id);
  }

  Future<void> _showSettings(BuildContext context, SeriesDetail s) async {
    final cubit = context.read<SeriesDetailCubit>();
    var production = s.production;
    var omni = s.omniForTalking;
    var seconds = s.targetSeconds.toDouble().clamp(30, 300).toDouble();
    var language = s.language;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Series settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Text('Applies to new episodes. Episodes already written keep their shots.',
                style: TextStyle(color: AppColors.textMuted)),
            const SectionTitle('How it is made'),
            SegmentedButton<Production>(
              segments: const [
                ButtonSegment(value: Production.aiVideo, icon: Icon(Icons.movie_filter_rounded), label: Text('Real video')),
                ButtonSegment(value: Production.stills, icon: Icon(Icons.photo_library_rounded), label: Text('Images')),
              ],
              selected: {production},
              onSelectionChanged: (v) => setState(() => production = v.first),
            ),
            if (production == Production.aiVideo) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: omni,
                onChanged: (v) => setState(() => omni = v),
                title: const Text('Omni Flash for talking shots'),
                subtitle: const Text('Same voice every time, but 50 credits a clip instead of 10 (Veo 3.1 Lite also lip-syncs)'),
              ),
            ],
            const SectionTitle('Episode length'),
            Row(children: [
              Expanded(
                child: Slider(
                  value: seconds,
                  min: 30,
                  max: 300,
                  divisions: 18,
                  label: formatSeconds(seconds),
                  onChanged: (v) => setState(() => seconds = v),
                ),
              ),
              Text(formatSeconds(seconds), style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
            const SectionTitle('Dialogue language'),
            DropdownButtonFormField<String>(
              initialValue: languages.containsKey(language) ? language : 'en',
              decoration: fieldDecoration(),
              items: [for (final e in languages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => language = v ?? 'en'),
            ),
            const SizedBox(height: 22),
            GradientButton(label: 'Save', icon: Icons.check_rounded, onPressed: () => Navigator.pop(ctx, true)),
          ]),
        ),
      ),
    );
    if (saved == true) {
      await cubit.updateSettings(production: production, omniForTalking: omni, targetSeconds: seconds.round(), language: language);
    }
  }
}

class _EpisodeCard extends StatelessWidget {
  final EpisodeSummary episode;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _EpisodeCard({required this.episode, required this.onTap, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final e = episode;
    final progress = e.shots == 0 ? 0.0 : e.videos / e.shots;
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(children: [
        Container(
          width: 46,
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: e.isRendered ? AppColors.brandGradient : null,
            color: e.isRendered ? null : AppColors.surfaceHigh,
          ),
          child: Text('${e.number}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 2),
            Text(e.logline, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    backgroundColor: AppColors.surfaceHigh,
                    color: e.isRendered ? AppColors.green : AppColors.cyan,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(e.isRendered ? 'Ready' : '${e.videos}/${e.shots} clips',
                  style: TextStyle(fontSize: 11.5, color: e.isRendered ? AppColors.green : AppColors.textMuted, fontWeight: FontWeight.w700)),
            ]),
          ]),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded, color: AppColors.textMuted),
          onSelected: (v) {
            if (v == 'delete') onDelete();
          },
          itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete episode'))],
        ),
      ]),
    );
  }
}

/// Bottom sheet for a new episode premise; pops with (premise, seconds).
class _NewEpisodeSheet extends StatefulWidget {
  final SeriesDetail series;

  const _NewEpisodeSheet({required this.series});

  @override
  State<_NewEpisodeSheet> createState() => _NewEpisodeSheetState();
}

class _NewEpisodeSheetState extends State<_NewEpisodeSheet> {
  final _premise = TextEditingController();
  bool _thinking = false;
  late double _seconds = widget.series.targetSeconds.toDouble().clamp(30, 300).toDouble();

  @override
  void dispose() {
    _premise.dispose();
    super.dispose();
  }

  Future<void> _autoIdea() async {
    setState(() => _thinking = true);
    try {
      final idea = await context.read<StudioRepository>().suggestEpisodeIdea(widget.series.id);
      if (!mounted) return;
      _premise.text = idea;
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _thinking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    final last = s.episodes.isEmpty ? null : s.episodes.first;
    final valid = _premise.text.trim().length >= 10;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Episode ${(last?.number ?? 0) + 1}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(
            last == null ? 'What happens in the first episode?' : 'Continues after "${last.title}". What happens next?',
            style: const TextStyle(color: AppColors.textMuted, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _premise,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: fieldDecoration(
              label: 'Premise',
              hint: 'e.g. ${s.characters.isNotEmpty ? s.characters.first.name : 'She'} finds out the deal was fake',
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _thinking ? null : _autoIdea,
              icon: _thinking
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.lightbulb_outline_rounded, size: 18),
              label: Text(_thinking ? 'Thinking...' : (_premise.text.trim().isEmpty ? 'Auto idea' : 'Another idea')),
            ),
          ),
          const SectionTitle('Length'),
          Row(children: [
            Expanded(
              child: Slider(
                value: _seconds,
                min: 30,
                max: 300,
                divisions: 18,
                label: formatSeconds(_seconds),
                onChanged: (v) => setState(() => _seconds = v),
              ),
            ),
            Text(formatSeconds(_seconds), style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 16),
          GradientButton(
            label: 'Write the episode',
            icon: Icons.auto_awesome_rounded,
            onPressed: valid ? () => Navigator.pop(context, (_premise.text.trim(), _seconds.round())) : null,
          ),
          const SizedBox(height: 8),
          const Text('Takes about 1-2 minutes. You can leave this screen; it keeps going in the background.',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
        ]),
      ),
    );
  }
}
