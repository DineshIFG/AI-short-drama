import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/media_actions.dart';
import '../../domain/entities/episode.dart';
import '../../domain/entities/series.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/widgets.dart';
import '../series/character_sheet.dart';
import 'episode_cubit.dart';
import 'widgets/studio_video_player.dart';

/// One shot at a time, swipe left/right through the episode. The production screen for each clip.
class ShotPage extends StatefulWidget {
  final int initialIndex;

  const ShotPage({super.key, required this.initialIndex});

  @override
  State<ShotPage> createState() => _ShotPageState();
}

class _ShotPageState extends State<ShotPage> {
  late final PageController _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) => _pages.animateToPage(i, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<EpisodeCubit, EpisodeState>(
      listenWhen: (a, b) => a.messageId != b.messageId && b.message != null,
      listener: (context, state) => showSnack(context, state.message!, error: state.messageIsError),
      builder: (context, state) {
        final d = state.detail!;
        final shots = d.shots;
        final i = _index.clamp(0, shots.isEmpty ? 0 : shots.length - 1);
        return Scaffold(
          appBar: studioAppBar(
            context,
            title: Text(shots.isEmpty ? 'Shot' : '${shots[i].id}  ·  ${i + 1}/${shots.length}'),
            actions: [
              IconButton(icon: const Icon(Icons.chevron_left_rounded), onPressed: i > 0 ? () => _go(i - 1) : null),
              IconButton(icon: const Icon(Icons.chevron_right_rounded), onPressed: i < shots.length - 1 ? () => _go(i + 1) : null),
            ],
          ),
          body: PageView.builder(
            controller: _pages,
            itemCount: shots.length,
            onPageChanged: (p) => setState(() => _index = p),
            itemBuilder: (context, p) => _ShotView(shot: shots[p], detail: d, state: state),
          ),
        );
      },
    );
  }
}

class _ShotView extends StatelessWidget {
  final Shot shot;
  final EpisodeDetail detail;
  final EpisodeState state;

  const _ShotView({required this.shot, required this.detail, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = shot;
    final ai = detail.isAiVideo;
    return ListView(
      key: PageStorageKey(s.id),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: [
        _Preview(shot: s, aiVideo: ai),
        const SizedBox(height: 14),
        _SceneCard(shot: s, detail: detail, state: state),
        if (ai) ...[
          const SectionTitle('1 · Make the clip in Google Flow'),
          _FlowKitCard(shot: s, detail: detail, state: state),
          const SectionTitle('Optional · First-frame image'),
          _ImageCard(shot: s, state: state, optional: true),
        ] else ...[
          const SectionTitle('1 · Make the image'),
          _ImageCard(shot: s, state: state, optional: false),
          const SectionTitle('Optional · Animate it in Google Flow'),
          _FlowKitCard(shot: s, detail: detail, state: state),
        ],
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  final Shot shot;
  final bool aiVideo;

  const _Preview({required this.shot, required this.aiVideo});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final h = width * 0.9;
    if (shot.videoUrl != null) {
      return Center(child: SizedBox(height: h, child: StudioVideoPlayer(url: shot.videoUrl!)));
    }
    if (shot.imageUrl != null) {
      return Center(child: StudioImage(url: shot.imageUrl, height: h, width: h * 9 / 16, radius: 16));
    }
    return Container(
      height: h * 0.55,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(aiVideo ? Icons.movie_creation_outlined : Icons.image_outlined, size: 44, color: AppColors.textMuted),
        const SizedBox(height: 8),
        Text(aiVideo ? 'No clip yet' : 'No image yet', style: const TextStyle(color: AppColors.textMuted)),
      ]),
    );
  }
}

/// What happens in the shot: framing, action, dialogue. Editable.
class _SceneCard extends StatelessWidget {
  final Shot shot;
  final EpisodeDetail detail;
  final EpisodeState state;

  const _SceneCard({required this.shot, required this.detail, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = shot;
    final busy = state.isBusy('${s.id}:edit');
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(humanize(s.shotSize), color: AppColors.violet),
              Pill(humanize(s.cameraMove), color: AppColors.cyan),
              Pill(formatSeconds(s.durationS), color: AppColors.orange),
            ]),
          ),
          busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : IconButton(
                  tooltip: 'Edit shot',
                  icon: const Icon(Icons.edit_rounded, size: 20),
                  onPressed: () => _editShot(context, s, detail),
                ),
        ]),
        const SizedBox(height: 10),
        Text(s.subjectAction, style: const TextStyle(fontSize: 15, height: 1.45)),
        if (s.settingOverride.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Setting: ${s.settingOverride}', style: const TextStyle(color: AppColors.orange, fontSize: 12.5, height: 1.35)),
        ],
        if (s.characters.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final c in s.characters)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Avatar(name: c.name, url: _avatarOf(detail, c.id), size: 24),
                const SizedBox(width: 6),
                Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
          ]),
        ],
        for (final l in s.dialogue) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(12),
              border: const Border(left: BorderSide(color: AppColors.cyan, width: 3)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${l.speaker.toUpperCase()}  ·  ${l.emotion}',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.cyan, letterSpacing: 0.6)),
              const SizedBox(height: 4),
              Text(l.text, style: const TextStyle(fontSize: 15, height: 1.4)),
            ]),
          ),
        ],
        if (s.sfx.isNotEmpty) ...[
          const SizedBox(height: 10),
          StatChip(icon: Icons.graphic_eq_rounded, text: s.sfx),
        ],
      ]),
    );
  }

  static String? _avatarOf(EpisodeDetail d, String id) {
    for (final c in d.characters) {
      if (c.id == id) return c.avatarUrl;
    }
    return null;
  }

  Future<void> _editShot(BuildContext context, Shot s, EpisodeDetail d) async {
    final cubit = context.read<EpisodeCubit>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => BlocProvider.value(value: cubit, child: _EditShotSheet(shot: s, detail: d)),
    );
  }
}

/// The Flow production kit: model + credits, voices, reference images, prompt, open Flow, add clip.
class _FlowKitCard extends StatelessWidget {
  final Shot shot;
  final EpisodeDetail detail;
  final EpisodeState state;

  const _FlowKitCard({required this.shot, required this.detail, required this.state});

  List<String> _refImages() {
    final urls = <String>[];
    final seen = <String>{};
    for (final r in shot.referenceImages) {
      if (seen.add(r.characterId)) urls.add(r.url); // one (best) reference per character
    }
    if (shot.imageUrl != null) urls.add(shot.imageUrl!);
    return urls;
  }

  @override
  Widget build(BuildContext context) {
    final s = shot;
    final f = s.flow;
    final cubit = context.read<EpisodeCubit>();
    final busy = state.isBusy('${s.id}:video');
    final refs = _refImages();
    final media = context.read<MediaActions>();
    return Panel(
      borderGradient: s.hasVideo ? null : AppColors.brandGradient,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Pill(f.modelLabel, color: f.talking ? AppColors.pink : AppColors.cyan, icon: f.talking ? Icons.record_voice_over_rounded : Icons.movie_rounded),
          const SizedBox(width: 6),
          Pill('${f.seconds}s', color: AppColors.violet),
          const SizedBox(width: 6),
          Pill('${f.credits} credits', color: AppColors.orange, icon: Icons.toll_rounded),
          if (f.continuesFrom != null) ...[
            const SizedBox(width: 6),
            Pill('Extend ${f.continuesFrom}', color: AppColors.green, icon: Icons.linear_scale_rounded),
          ],
          const Spacer(),
          if (s.hasVideo) const Icon(Icons.check_circle_rounded, color: AppColors.green),
        ]),
        if (f.speakers.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final sp in f.speakers)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _editVoice(context, sp.characterId),
                child: Row(children: [
                  const Icon(Icons.mic_rounded, size: 16, color: AppColors.pink),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '${sp.name}: ', style: const TextStyle(fontWeight: FontWeight.w800)),
                      TextSpan(
                        text: sp.flowVoice.isEmpty ? 'pick a Flow preset voice and save it (tap)' : 'voice "${sp.flowVoice}"',
                        style: TextStyle(color: sp.flowVoice.isEmpty ? AppColors.orange : AppColors.text),
                      ),
                    ])),
                  ),
                  const Icon(Icons.edit_rounded, size: 14, color: AppColors.textMuted),
                ]),
              ),
            ),
        ],
        const SizedBox(height: 12),
        _StepButton(
          n: 1,
          label: refs.isEmpty ? 'No reference images yet (Cast tab)' : 'Save ${refs.length} reference image${refs.length == 1 ? '' : 's'} to Photos',
          icon: Icons.download_rounded,
          onTap: refs.isEmpty ? null : () => media.saveImagesToPhotos(context, refs, '${s.id}_ref'),
        ),
        const SizedBox(height: 8),
        GradientButton(
          label: '2 · Copy Flow prompt',
          icon: Icons.copy_rounded,
          onPressed: () => copyText(context, f.prompt, 'Flow prompt'),
        ),
        const SizedBox(height: 8),
        _StepButton(n: 3, label: 'Open Google Flow', icon: Icons.open_in_new_rounded, onTap: () => openLink(context, Links.flow)),
        const SizedBox(height: 8),
        _StepButton(
          n: 4,
          label: s.hasVideo ? 'Replace the clip' : 'Add the clip from Photos',
          icon: Icons.video_library_rounded,
          busy: busy,
          strong: !s.hasVideo,
          onTap: () => cubit.pickAndUpload(s.id, ShotMedia.video),
        ),
        if (s.hasVideo)
          TextButton.icon(
            onPressed: busy ? null : () => cubit.deleteShotMedia(s.id, ShotMedia.video),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Remove clip'),
          ),
        const SizedBox(height: 10),
        Text(f.tip, style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.4)),
        const SizedBox(height: 8),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Show prompt', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(12)),
                child: SelectableText(f.prompt, style: const TextStyle(fontSize: 12.5, height: 1.45, fontFamily: 'monospace')),
              ),
            ],
          ),
        ),
      ]),
    );
  }

  void _editVoice(BuildContext context, String characterId) {
    final cubit = context.read<EpisodeCubit>();
    Character? character;
    for (final c in detail.characters) {
      if (c.id == characterId) character = c;
    }
    if (character == null) return;
    showCharacterSheet(context, seriesId: cubit.seriesId, character: character, onChanged: () => cubit.load(silent: true));
  }
}

/// Image for the shot: the still in stills mode, or the optional first frame for Flow.
class _ImageCard extends StatelessWidget {
  final Shot shot;
  final EpisodeState state;
  final bool optional;

  const _ImageCard({required this.shot, required this.state, required this.optional});

  @override
  Widget build(BuildContext context) {
    final s = shot;
    final cubit = context.read<EpisodeCubit>();
    final busy = state.isBusy('${s.id}:image');
    return Panel(
      borderGradient: !optional && !s.hasImage ? AppColors.warmGradient : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          optional
              ? 'An image of this shot used as the first frame keeps faces and places consistent (Frames to Video in Flow).'
              : 'Make this image in Gemini with the character reference photos attached, then add it here.',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.4),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => copyText(context, s.imagePrompt, 'Image prompt'),
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Image prompt'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => openLink(context, Links.gemini),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Gemini'),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        if (optional)
          OutlinedButton.icon(
            onPressed: busy ? null : () => cubit.pickAndUpload(s.id, ShotMedia.image),
            icon: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add_photo_alternate_rounded, size: 18),
            label: Text(s.hasImage ? 'Replace image' : 'Add image from Photos'),
          )
        else
          GradientButton(
            label: s.hasImage ? 'Replace image' : 'Add image from Photos',
            icon: Icons.add_photo_alternate_rounded,
            busy: busy,
            gradient: AppColors.warmGradient,
            onPressed: () => cubit.pickAndUpload(s.id, ShotMedia.image),
          ),
        if (s.hasImage)
          TextButton.icon(
            onPressed: busy ? null : () => cubit.deleteShotMedia(s.id, ShotMedia.image),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Remove image'),
          ),
      ]),
    );
  }
}

class _StepButton extends StatelessWidget {
  final int n;
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;
  final bool strong;

  const _StepButton({required this.n, required this.label, required this.icon, this.onTap, this.busy = false, this.strong = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !busy;
    return Material(
      color: strong ? AppColors.violet.withValues(alpha: 0.2) : AppColors.surfaceHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.outline)),
              child: Text('$n', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: TextStyle(fontWeight: FontWeight.w700, color: enabled ? AppColors.text : AppColors.textMuted)),
            ),
            busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(icon, size: 20, color: enabled ? AppColors.cyan : AppColors.textMuted),
          ]),
        ),
      ),
    );
  }
}

class _EditShotSheet extends StatefulWidget {
  final Shot shot;
  final EpisodeDetail detail;

  const _EditShotSheet({required this.shot, required this.detail});

  @override
  State<_EditShotSheet> createState() => _EditShotSheetState();
}

class _EditShotSheetState extends State<_EditShotSheet> {
  late final _action = TextEditingController(text: widget.shot.subjectAction);
  late final _setting = TextEditingController(text: widget.shot.settingOverride);
  late String _camera = widget.shot.cameraMove;
  late String _size = widget.shot.shotSize;
  bool _saving = false;

  @override
  void dispose() {
    _action.dispose();
    _setting.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = widget.shot;
    setState(() => _saving = true);
    final ok = await context.read<EpisodeCubit>().updateShot(
          s.id,
          subjectAction: _action.text.trim() != s.subjectAction ? _action.text.trim() : null,
          settingOverride: _setting.text.trim() != s.settingOverride ? _setting.text.trim() : null,
          cameraMove: _camera != s.cameraMove ? _camera : null,
          shotSize: _size != s.shotSize ? _size : null,
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Edit ${widget.shot.id}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          const Text('Prompts are rebuilt from your changes. Remake the clip afterwards.', style: TextStyle(color: AppColors.textMuted)),
          const SizedBox(height: 16),
          TextField(
            controller: _action,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: fieldDecoration(label: 'What happens (action, pose, framing)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _setting,
            minLines: 1,
            maxLines: 4,
            decoration: fieldDecoration(
              label: 'Setting change (optional)',
              helper: 'Only if the place looks different in this shot, e.g. "lights off, rain on the window".',
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: d.shotSizes.contains(_size) ? _size : null,
                isExpanded: true,
                decoration: fieldDecoration(label: 'Framing'),
                items: [for (final v in d.shotSizes) DropdownMenuItem(value: v, child: Text(humanize(v), overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => _size = v ?? _size),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: d.cameraMoves.contains(_camera) ? _camera : null,
                isExpanded: true,
                decoration: fieldDecoration(label: 'Camera'),
                items: [for (final v in d.cameraMoves) DropdownMenuItem(value: v, child: Text(humanize(v), overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => _camera = v ?? _camera),
              ),
            ),
          ]),
          const SizedBox(height: 20),
          GradientButton(label: 'Save changes', icon: Icons.check_rounded, busy: _saving, onPressed: _save),
        ]),
      ),
    );
  }
}
