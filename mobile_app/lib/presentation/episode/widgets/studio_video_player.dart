import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:video_player/video_player.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';

/// Inline player for a clip or the final episode from the studio server. Tap to play / pause.
class StudioVideoPlayer extends StatefulWidget {
  final String url; // relative "/media/..." url
  final double aspectRatio; // fallback until the video reports its size
  final bool autoPlay;
  final bool loop;

  const StudioVideoPlayer({super.key, required this.url, this.aspectRatio = 9 / 16, this.autoPlay = false, this.loop = true});

  @override
  State<StudioVideoPlayer> createState() => _StudioVideoPlayerState();
}

class _StudioVideoPlayerState extends State<StudioVideoPlayer> {
  VideoPlayerController? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant StudioVideoPlayer old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _controller?.dispose();
      _controller = null;
      _error = null;
      _init();
    }
  }

  Future<void> _init() async {
    final c = widget.url.startsWith('file://')
        ? VideoPlayerController.file(File(Uri.parse(widget.url).toFilePath()))
        : VideoPlayerController.networkUrl(Uri.parse(context.read<ApiClient>().mediaUrl(widget.url)));
    _controller = c;
    try {
      await c.initialize();
      await c.setLooping(widget.loop);
      if (widget.autoPlay) await c.play();
      c.addListener(_onTick);
    } catch (e) {
      _error = 'Cannot play this video ($e)';
    }
    if (mounted) setState(() {});
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final ready = c != null && c.value.isInitialized;
    final ratio = ready && c.value.aspectRatio > 0 ? c.value.aspectRatio : widget.aspectRatio;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: ratio,
        child: Container(
          color: Colors.black,
          child: _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(_error!, textAlign: TextAlign.center)))
              : !ready
                  ? const Center(child: CircularProgressIndicator())
                  : GestureDetector(
                      onTap: () => c.value.isPlaying ? c.pause() : c.play(),
                      child: Stack(fit: StackFit.expand, children: [
                        VideoPlayer(c),
                        if (!c.value.isPlaying)
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                              child: const Icon(Icons.play_arrow_rounded, size: 44, color: Colors.white),
                            ),
                          ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: VideoProgressIndicator(
                            c,
                            allowScrubbing: true,
                            padding: const EdgeInsets.only(top: 12),
                            colors: const VideoProgressColors(playedColor: AppColors.cyan, bufferedColor: Colors.white24, backgroundColor: Colors.white10),
                          ),
                        ),
                      ]),
                    ),
        ),
      ),
    );
  }
}
