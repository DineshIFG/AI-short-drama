import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/media_actions.dart';
import '../../domain/entities/episode.dart';
import '../../core/storage/credit_store.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/widgets.dart';
import '../series/series_list_cubit.dart' show LoadStatus;
import 'episode_cubit.dart';
import 'widgets/cast_tab.dart';
import 'widgets/produce_tab.dart';
import 'widgets/script_tab.dart';
import 'widgets/shots_tab.dart';

class EpisodePage extends StatelessWidget {
  final String seriesId;
  final String episodeId;

  const EpisodePage({super.key, required this.seriesId, required this.episodeId});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (ctx) => EpisodeCubit(ctx.read<StudioRepository>(), seriesId, episodeId, credits: ctx.read<CreditStore>())..load(),
        child: const _EpisodeView(),
      );
}

class _EpisodeView extends StatelessWidget {
  const _EpisodeView();

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<EpisodeCubit, EpisodeState>(
      listenWhen: (a, b) => a.messageId != b.messageId && b.message != null,
      listener: (context, state) => showSnack(context, state.message!, error: state.messageIsError),
      builder: (context, state) {
        final d = state.detail;
        if (d == null) {
          return Scaffold(
            appBar: studioAppBar(context, title: const Text('Episode')),
            body: state.status == LoadStatus.error
                ? ErrorView(message: state.error ?? 'Unknown error', onRetry: context.read<EpisodeCubit>().load)
                : const Center(child: CircularProgressIndicator()),
          );
        }
        return DefaultTabController(
          length: 4,
          child: Scaffold(
            appBar: studioAppBar(
              context,
              title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Ep ${d.summary.number} · ${d.outline.title.isEmpty ? d.summary.title : d.outline.title}',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(d.seriesTitle, style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w500)),
              ]),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(96),
                child: Column(children: [
                  _ProgressStrip(detail: d),
                  const TabBar(
                    indicatorColor: AppColors.cyan,
                    labelColor: AppColors.text,
                    unselectedLabelColor: AppColors.textMuted,
                    dividerColor: Colors.transparent,
                    labelStyle: TextStyle(fontWeight: FontWeight.w800),
                    tabs: [
                      Tab(text: 'Shots'),
                      Tab(text: 'Script'),
                      Tab(text: 'Cast'),
                      Tab(text: 'Produce'),
                    ],
                  ),
                ]),
              ),
            ),
            body: RefreshIndicator(
              onRefresh: () => context.read<EpisodeCubit>().load(silent: true),
              notificationPredicate: (n) => n.depth == 1,
              child: TabBarView(children: [
                ShotsTab(state: state),
                ScriptTab(detail: d),
                CastTab(detail: d, seriesId: context.read<EpisodeCubit>().seriesId),
                ProduceTab(state: state),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Clips done, Flow credits left, length, render state.
class _ProgressStrip extends StatelessWidget {
  final EpisodeDetail detail;

  const _ProgressStrip({required this.detail});

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final total = d.shots.length;
    final done = d.isAiVideo ? d.videosDone : d.shots.where((s) => s.hasVideo || s.hasImage).length;
    final progress = total == 0 ? 0.0 : done / total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Column(children: [
        Row(children: [
          StatChip(
            icon: d.isAiVideo ? Icons.movie_filter_rounded : Icons.image_rounded,
            text: d.isAiVideo ? '$done/$total clips' : '$done/$total shots ready',
            color: done == total && total > 0 ? AppColors.green : AppColors.cyan,
          ),
          const SizedBox(width: 14),
          if (d.isAiVideo)
            StatChip(icon: Icons.toll_rounded, text: '${d.flowCredits.remaining} credits left', color: AppColors.orange),
          const Spacer(),
          StatChip(icon: Icons.timer_outlined, text: formatSeconds(d.totalSeconds)),
          if (d.finalUrl != null) ...[
            const SizedBox(width: 10),
            const Pill('RENDERED', color: AppColors.green, icon: Icons.check),
          ],
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: progress, minHeight: 4, backgroundColor: AppColors.surfaceHigh, color: AppColors.cyan),
        ),
      ]),
    );
  }
}
