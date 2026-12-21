import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/media_actions.dart';
import '../../domain/entities/episode.dart';
import '../common/widgets.dart';
import 'episode_cubit.dart';

/// One prompt at a time: "Copy & next" copies this shot's prompt and moves on, so after pasting
/// in Google Flow you come back to the next one already waiting.
class PromptQueuePage extends StatefulWidget {
  const PromptQueuePage({super.key});

  @override
  State<PromptQueuePage> createState() => _PromptQueuePageState();
}

class _PromptQueuePageState extends State<PromptQueuePage> {
  int? _index;
  final _copied = <String>{};

  String _promptOf(Shot s, bool aiVideo) => aiVideo ? s.flow.prompt : s.imagePrompt;

  Future<void> _copy(Shot s, bool aiVideo, {required bool advance, required int total}) async {
    await Clipboard.setData(ClipboardData(text: _promptOf(s, aiVideo)));
    HapticFeedback.mediumImpact();
    setState(() {
      _copied.add(s.id);
      if (advance && _index! < total - 1) _index = _index! + 1;
    });
    if (mounted) showSnack(context, '${s.id} copied - paste it in Flow');
  }

  Future<void> _copyAll(List<Shot> shots, bool aiVideo) async {
    final text = [
      for (var i = 0; i < shots.length; i++)
        '=== ${i + 1}/${shots.length} · ${shots[i].id}${aiVideo ? ' · ${shots[i].flow.modelLabel} · ${shots[i].flow.seconds}s' : ''} ===\n${_promptOf(shots[i], aiVideo)}'
    ].join('\n\n');
    await copyText(context, text, '${shots.length} prompts');
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<EpisodeCubit, EpisodeState>(
      builder: (context, state) {
        final d = state.detail!;
        final shots = d.shots;
        final aiVideo = d.isAiVideo;
        _index ??= () {
          final i = shots.indexWhere((s) => aiVideo ? !s.hasVideo : !(s.hasImage || s.hasVideo));
          return i == -1 ? 0 : i;
        }();
        final i = _index!.clamp(0, shots.isEmpty ? 0 : shots.length - 1);
        final shot = shots.isEmpty ? null : shots[i];
        final done = shots.where((s) => aiVideo ? s.hasVideo : (s.hasImage || s.hasVideo)).length;
        return Scaffold(
          appBar: studioAppBar(context, title: const Text('Prompt queue'), actions: [
            IconButton(
              tooltip: 'Copy all prompts',
              onPressed: shots.isEmpty ? null : () => _copyAll(shots, aiVideo),
              icon: const Icon(Icons.copy_all_rounded),
            ),
          ]),
          body: shot == null
              ? const Center(child: Text('No shots'))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  children: [
                    Text('${i + 1} of ${shots.length} · $done ready',
                        style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(value: shots.isEmpty ? 0 : (i + 1) / shots.length, minHeight: 6),
                    ),
                    const SizedBox(height: 14),
                    Panel(
                      borderGradient: AppColors.brandGradient,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Wrap(spacing: 8, runSpacing: 6, children: [
                          Pill(shot.id),
                          if (aiVideo) Pill('${shot.flow.modelLabel} · ${shot.flow.seconds}s', color: AppColors.cyan),
                          if (aiVideo) Pill('${shot.flow.credits} credits', color: AppColors.orange),
                          if (_copied.contains(shot.id)) const Pill('copied', color: AppColors.green, icon: Icons.check_rounded),
                          if (aiVideo ? shot.hasVideo : (shot.hasImage || shot.hasVideo))
                            const Pill('clip added', color: AppColors.green, icon: Icons.movie_rounded),
                        ]),
                        const SizedBox(height: 12),
                        SelectableText(_promptOf(shot, aiVideo), style: const TextStyle(fontSize: 14, height: 1.45)),
                        if (aiVideo && shot.flow.continuesFrom != null) ...[
                          const SizedBox(height: 10),
                          Text('Tip: in Flow you can Extend ${shot.flow.continuesFrom}\'s clip for this shot.',
                              style: const TextStyle(color: AppColors.orange, fontSize: 12.5)),
                        ],
                      ]),
                    ),
                    const SizedBox(height: 16),
                    GradientButton(
                      label: i < shots.length - 1 ? 'Copy & next' : 'Copy (last shot)',
                      icon: Icons.content_copy_rounded,
                      onPressed: () => _copy(shot, aiVideo, advance: true, total: shots.length),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: i == 0 ? null : () => setState(() => _index = i - 1),
                          icon: const Icon(Icons.chevron_left_rounded),
                          label: const Text('Back'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => launchUrl(Uri.parse('https://labs.google/fx/tools/flow'), mode: LaunchMode.externalApplication),
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: const Text('Open Flow'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: i >= shots.length - 1 ? null : () => setState(() => _index = i + 1),
                          icon: const Icon(Icons.chevron_right_rounded),
                          label: const Text('Skip'),
                        ),
                      ),
                    ]),
                    if (aiVideo) ...[
                      const SizedBox(height: 22),
                      const Text(
                        'When the clips are done: download them from Flow to Photos, then tap "Add clips in order" and select them in shot order (first shot first).',
                        style: TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.4),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: state.isBusy('bulk') ? null : () => context.read<EpisodeCubit>().addClipsInOrder(),
                        icon: state.isBusy('bulk')
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.video_library_rounded),
                        label: const Text('Add clips in order'),
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }
}
