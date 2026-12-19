import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/media_actions.dart';
import '../../domain/entities/job.dart';
import '../../domain/entities/publish_kit.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/widgets.dart';

/// Titles, captions, hashtags and thumbnails for one episode, ready to copy and save.
class PublishKitPage extends StatefulWidget {
  final String seriesId;
  final String episodeId;
  final String episodeTitle;

  const PublishKitPage({super.key, required this.seriesId, required this.episodeId, required this.episodeTitle});

  @override
  State<PublishKitPage> createState() => _PublishKitPageState();
}

class _PublishKitPageState extends State<PublishKitPage> {
  PublishKit? _kit;
  bool _loading = true;
  String? _error;
  Job? _job;
  Timer? _poll;

  StudioRepository get _repo => context.read<StudioRepository>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final kit = await _repo.getPublishKit(widget.seriesId, widget.episodeId);
      if (!mounted) return;
      setState(() {
        _kit = kit;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _generate() async {
    try {
      final job = await _repo.createPublishKit(widget.seriesId, widget.episodeId);
      setState(() => _job = job);
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 1), (_) async {
        final j = await _repo.getJob(job.id);
        if (!mounted) return;
        setState(() => _job = j);
        if (!j.isRunning) {
          _poll?.cancel();
          if (j.status == 'error') showSnack(context, j.error ?? 'Post kit failed', error: true);
          await _load();
        }
      });
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final running = _job?.isRunning ?? false;
    return Scaffold(
      appBar: studioAppBar(context, title: const Text('Post kit'), actions: [
        if (_kit != null)
          IconButton(
            tooltip: 'Write again',
            onPressed: running ? null : _generate,
            icon: const Icon(Icons.auto_awesome_rounded),
          ),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  children: [
                    if (running) ...[
                      JobCard(job: _job!),
                      const SizedBox(height: 12),
                    ],
                    if (_kit == null && !running) _Empty(onGenerate: _generate),
                    if (_kit != null) ..._sections(context, _kit!),
                  ],
                ),
    );
  }

  List<Widget> _sections(BuildContext context, PublishKit k) {
    final media = context.read<MediaActions>();
    final name = widget.episodeTitle.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    return [
      if (k.coverUrl != null || k.thumbnailUrl != null) ...[
        const SectionTitle('Thumbnails'),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (k.coverUrl != null)
            Expanded(
              flex: 9,
              child: _ImageCard(
                url: k.coverUrl!,
                aspect: 9 / 16,
                label: 'Cover 9:16',
                onSave: () => media.saveImagesToPhotos(context, [k.coverUrl!], '${name}_cover'),
                onShare: () => media.share(context, k.coverUrl!, '${name}_cover.jpg'),
              ),
            ),
          const SizedBox(width: 12),
          if (k.thumbnailUrl != null)
            Expanded(
              flex: 16,
              child: _ImageCard(
                url: k.thumbnailUrl!,
                aspect: 16 / 9,
                label: 'YouTube 16:9',
                onSave: () => media.saveImagesToPhotos(context, [k.thumbnailUrl!], '${name}_thumbnail'),
                onShare: () => media.share(context, k.thumbnailUrl!, '${name}_thumbnail.jpg'),
              ),
            ),
        ]),
      ],
      const SectionTitle('YouTube'),
      _TextCard(label: 'Title', text: k.youtubeTitle, color: AppColors.red),
      _TextCard(label: 'Description', text: k.youtubeDescription, color: AppColors.red),
      if (k.youtubeTags.isNotEmpty) _TextCard(label: 'Tags', text: k.youtubeTags.join(', '), color: AppColors.red),
      const SectionTitle('TikTok'),
      _TextCard(label: 'Caption', text: k.tiktokCaption, color: AppColors.cyan),
      const SectionTitle('Facebook'),
      _TextCard(label: 'Caption', text: k.facebookCaption, color: AppColors.violet),
      const SectionTitle('Instagram'),
      _TextCard(label: 'Caption', text: k.instagramCaption, color: AppColors.pink),
      if (k.pinnedComment.isNotEmpty) ...[
        const SectionTitle('Pinned comment (all platforms)'),
        _TextCard(label: 'Comment', text: k.pinnedComment, color: AppColors.orange),
      ],
    ];
  }
}

class _Empty extends StatelessWidget {
  final VoidCallback onGenerate;
  const _Empty({required this.onGenerate});

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.campaign_rounded, size: 44, color: AppColors.orange),
          const SizedBox(height: 10),
          const Text('No post kit yet', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          const SizedBox(height: 6),
          const Text(
            'Titles, captions and hashtags for YouTube, TikTok, Facebook and Instagram, plus a 9:16 cover and a 16:9 thumbnail. '
            'It is made automatically after the first render.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          GradientButton(label: 'Make post kit', icon: Icons.auto_awesome_rounded, onPressed: onGenerate),
        ]),
      );
}

class _TextCard extends StatelessWidget {
  final String label;
  final String text;
  final Color color;
  const _TextCard({required this.label, required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Pill(label.toUpperCase(), color: color),
              const Spacer(),
              TextButton.icon(
                onPressed: () => copyText(context, text, label),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copy'),
              ),
            ]),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SelectableText(text, style: const TextStyle(fontSize: 14.5, height: 1.4)),
            ),
          ]),
        ),
      );
}

class _ImageCard extends StatelessWidget {
  final String url;
  final double aspect;
  final String label;
  final VoidCallback onSave;
  final VoidCallback onShare;

  const _ImageCard({required this.url, required this.aspect, required this.label, required this.onSave, required this.onShare});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(aspectRatio: aspect, child: StudioImage(url: url)),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
        Row(children: [
          IconButton(tooltip: 'Save to Photos', onPressed: onSave, icon: const Icon(Icons.download_rounded)),
          IconButton(tooltip: 'Share', onPressed: onShare, icon: const Icon(Icons.ios_share_rounded)),
        ]),
      ]);
}
