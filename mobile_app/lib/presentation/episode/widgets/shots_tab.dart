import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../domain/entities/episode.dart';
import '../../common/credit_budget.dart';
import '../../common/widgets.dart';
import '../episode_cubit.dart';
import '../prompt_queue_page.dart';
import '../shot_page.dart';

class ShotsTab extends StatelessWidget {
  final EpisodeState state;

  const ShotsTab({super.key, required this.state});

  void _open(BuildContext context, int index) {
    final cubit = context.read<EpisodeCubit>();
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BlocProvider.value(value: cubit, child: ShotPage(initialIndex: index)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final d = state.detail!;
    final next = d.shots.indexWhere((s) => d.isAiVideo ? !s.hasVideo : !(s.hasImage || s.hasVideo));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        if (d.isAiVideo) ...[
          CreditBudgetCard(
            episodeCredits: d.flowCredits.withRetries,
            episodeRemaining: (d.flowCredits.remaining * 1.5).ceil(),
          ),
          const SizedBox(height: 12),
        ],
        Panel(
          borderGradient: AppColors.brandGradient,
          onTap: next == -1 ? null : () => _open(context, next),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.brandGradient),
              child: Icon(next == -1 ? Icons.check_rounded : Icons.play_arrow_rounded, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  next == -1 ? 'All shots are ready' : 'Next: ${d.shots[next].id}',
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text(
                  next == -1
                      ? 'Go to Produce to render the episode.'
                      : d.isAiVideo
                          ? 'Copy the Flow prompt, make the clip in Google Flow, then add it here.'
                          : 'Copy the image prompt, make the image in Gemini, then add it here.',
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.35),
                ),
              ]),
            ),
            if (next != -1) const Icon(Icons.chevron_right_rounded),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () {
                final cubit = context.read<EpisodeCubit>();
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => BlocProvider.value(value: cubit, child: const PromptQueuePage()),
                ));
              },
              icon: const Icon(Icons.queue_play_next_rounded, size: 18),
              label: const Text('Prompt queue'),
            ),
          ),
          if (d.isAiVideo) ...[
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: state.isBusy('bulk') ? null : () => context.read<EpisodeCubit>().addClipsInOrder(),
                icon: state.isBusy('bulk')
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.video_library_rounded, size: 18),
                label: const Text('Add clips'),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 14),
        for (var i = 0; i < d.shots.length; i++) ...[
          _ShotTile(shot: d.shots[i], aiVideo: d.isAiVideo, busy: state.isBusy('${d.shots[i].id}:video') || state.isBusy('${d.shots[i].id}:image'), onTap: () => _open(context, i)),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _ShotTile extends StatelessWidget {
  final Shot shot;
  final bool aiVideo;
  final bool busy;
  final VoidCallback onTap;

  const _ShotTile({required this.shot, required this.aiVideo, required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = shot;
    final done = aiVideo ? s.hasVideo : (s.hasVideo || s.hasImage);
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.all(10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Stack(children: [
          StudioImage(url: s.imageUrl, width: 72, height: 110, placeholderIcon: aiVideo ? Icons.movie_outlined : Icons.image_outlined),
          if (s.hasVideo)
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(color: AppColors.green, shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, size: 14, color: Colors.black),
              ),
            ),
          if (busy)
            const Positioned.fill(child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4)))),
        ]),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(s.id, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              const SizedBox(width: 6),
              Text('${formatSeconds(s.durationS)} · ${humanize(s.shotSize)}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const Spacer(),
              if (done)
                const Icon(Icons.check_circle_rounded, color: AppColors.green, size: 20)
              else if (aiVideo)
                Pill('${s.flow.credits} cr', color: s.flow.talking ? AppColors.pink : AppColors.cyan),
            ]),
            const SizedBox(height: 4),
            Text(s.subjectAction, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.35)),
            for (final l in s.dialogue.take(2))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '${l.speaker}: ', style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.cyan)),
                    TextSpan(text: l.text),
                  ]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, height: 1.35),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}
