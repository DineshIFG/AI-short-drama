import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/media_actions.dart';
import '../../common/widgets.dart';
import '../../session/session_cubit.dart';
import '../publish_kit_page.dart';
import '../episode_cubit.dart';
import 'studio_video_player.dart';

/// Voices, music, render options, the final video and sharing it.
class ProduceTab extends StatefulWidget {
  final EpisodeState state;

  const ProduceTab({super.key, required this.state});

  @override
  State<ProduceTab> createState() => _ProduceTabState();
}

class _ProduceTabState extends State<ProduceTab> {
  bool _captions = true;
  bool _clipAudio = true;
  bool? _ambience; // null = server default (on for stills, off for real video)
  bool _tighten = true;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final d = state.detail!;
    final cubit = context.read<EpisodeCubit>();
    final media = context.read<MediaActions>();
    final job = state.job;
    final running = state.jobRunning;
    final total = d.shots.length;
    final ready = d.isAiVideo ? d.videosDone : d.shots.where((s) => s.hasImage || s.hasVideo).length;
    final needVoices = d.linesNeedingVoices;
    final voicesOk = needVoices == 0 || d.voices.length >= d.scenes.fold<int>(0, (n, s) => n + s.lines.length);
    final ambience = _ambience ?? !d.isAiVideo;
    final name = 'ep${d.summary.number}_${d.summary.id}';
    final phone = context.read<SessionCubit>().state.isPhone;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        if (job != null) ...[JobCard(job: job), const SizedBox(height: 12)],

        // ---- final video ----
        if (d.finalUrl != null) ...[
          Center(
            child: SizedBox(
              height: MediaQuery.of(context).size.width * 1.1,
              child: StudioVideoPlayer(url: d.finalUrl!),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: Builder(
                builder: (btnContext) => GradientButton(
                  label: 'Share / Post',
                  icon: Icons.ios_share_rounded,
                  onPressed: () => media.share(btnContext, d.finalUrl!, name, text: d.outline.title),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => media.saveVideoToPhotos(context, d.finalUrl!, name),
                icon: const Icon(Icons.download_rounded),
                label: const Text('Save to Photos'),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          const Text('Share opens TikTok, YouTube, Instagram or WhatsApp with the video attached.',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
          if (phone) ...[
            const SizedBox(height: 10),
            Panel(
              borderGradient: AppColors.warmGradient,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PublishKitPage(seriesId: cubit.seriesId, episodeId: cubit.episodeId, episodeTitle: d.outline.title),
              )),
              child: const Row(children: [
                Icon(Icons.campaign_rounded, color: AppColors.orange),
                SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Post kit', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('Titles, captions, hashtags and thumbnails for every platform',
                        style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded),
              ]),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.orange),
              onPressed: running ? null : () => _freeSpace(context, cubit),
              icon: const Icon(Icons.cleaning_services_rounded),
              label: const Text('Posted? Free up space'),
            ),
          ],
        ],

        // ---- checklist ----
        const SectionTitle('Checklist'),
        _CheckRow(
          done: ready == total && total > 0,
          title: d.isAiVideo ? 'Clips: $ready of $total' : 'Shots: $ready of $total have an image or clip',
          subtitle: ready == total
              ? 'All shots are ready.'
              : d.isAiVideo
                  ? 'Missing clips render as black. ${d.flowCredits.remaining} Flow credits to finish.'
                  : 'Missing images render as black.',
        ),
        if (!phone) const SizedBox(height: 8),
        if (!phone)
          _CheckRow(
          done: voicesOk,
          optional: d.isAiVideo,
          title: d.isAiVideo
              ? (needVoices == 0 ? 'Voices: the clips speak the lines' : 'Voices: $needVoices line(s) have no clip yet')
              : 'Voices: ${d.voices.length} recorded',
          subtitle: d.isAiVideo
              ? 'Clips from Flow carry their own dialogue. Local voices are only a fallback for shots without a clip.'
              : 'Free local voices (Kokoro) on your PC, one per line.',
          action: OutlinedButton.icon(
            onPressed: running ? null : () => cubit.generateVoices(force: d.voices.isNotEmpty),
            icon: const Icon(Icons.record_voice_over_rounded, size: 18),
            label: Text(d.voices.isEmpty ? 'Make voices' : 'Remake voices'),
          ),
        ),
        const SizedBox(height: 8),
        _CheckRow(
          done: d.musicUrl != null,
          optional: true,
          title: d.musicUrl == null ? 'Music: none' : 'Music: added',
          subtitle: 'Royalty-free track from your phone (YouTube Audio Library, etc.). It plays quietly under the dialogue.',
          action: Row(children: [
            OutlinedButton.icon(
              onPressed: state.isBusy('music') ? null : cubit.uploadMusic,
              icon: state.isBusy('music')
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.music_note_rounded, size: 18),
              label: Text(d.musicUrl == null ? 'Add music' : 'Replace'),
            ),
            if (d.musicUrl != null) ...[
              const SizedBox(width: 6),
              TextButton(onPressed: state.isBusy('music') ? null : cubit.deleteMusic, child: const Text('Remove')),
            ],
          ]),
        ),

        // ---- options ----
        const SectionTitle('Render options'),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            SwitchListTile(
              value: _captions,
              onChanged: (v) => setState(() => _captions = v),
              title: const Text('Burn in captions'),
              subtitle: const Text('Most people watch Shorts muted'),
            ),
            if (d.isAiVideo)
              SwitchListTile(
                value: _clipAudio,
                onChanged: (v) => setState(() => _clipAudio = v),
                title: const Text("Use the clips' own sound"),
                subtitle: const Text('Dialogue + lip sync from Flow (recommended)'),
              ),
            SwitchListTile(
              value: ambience,
              onChanged: (v) => setState(() => _ambience = v),
              title: const Text('Ambience drone'),
              subtitle: const Text('Soft room tone when there is no music'),
            ),
            SwitchListTile(
              value: _tighten,
              onChanged: (v) => setState(() => _tighten = v),
              title: const Text('Tight pacing'),
              subtitle: const Text('Trims silent image shots so there is no dead air'),
            ),
          ]),
        ),
        const SizedBox(height: 18),
        GradientButton(
          label: d.finalUrl == null ? 'Render episode' : 'Render again',
          icon: Icons.movie_creation_rounded,
          busy: running && job?.type == 'assemble',
          onPressed: running
              ? null
              : () => cubit.assemble(tighten: _tighten, ambience: _ambience, captions: _captions, clipAudio: _clipAudio),
        ),
        const SizedBox(height: 8),
        Text(
            phone
                ? 'Rendering runs on this phone (720x1280, -14 LUFS). Keep the app open; a 3-minute episode takes a few minutes.'
                : 'Rendering runs on your PC (vertical 1080x1920, -14 LUFS). About 1 minute per minute of video.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
      ],
    );
  }
}

Future<void> _freeSpace(BuildContext context, EpisodeCubit cubit) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Free up space?'),
      content: const Text(
          'Deletes this episode\'s clips, images and video from the app. The script stays, so the next episodes still continue the story. '
          'Save the video to Photos first if you want to keep it. Clips you downloaded from Flow stay in Photos; delete them there.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete media')),
      ],
    ),
  );
  if (ok == true) await cubit.freeSpace();
}

class _CheckRow extends StatelessWidget {
  final bool done;
  final bool optional;
  final String title;
  final String subtitle;
  final Widget? action;

  const _CheckRow({required this.done, required this.title, required this.subtitle, this.optional = false, this.action});

  @override
  Widget build(BuildContext context) {
    final color = done ? AppColors.green : optional ? AppColors.textMuted : AppColors.orange;
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(done ? Icons.check_circle_rounded : optional ? Icons.radio_button_unchecked_rounded : Icons.error_outline_rounded, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 3),
            Text(subtitle, style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.35)),
            if (action != null) ...[const SizedBox(height: 10), action!],
          ]),
        ),
      ]),
    );
  }
}
