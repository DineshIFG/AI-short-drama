import 'dart:io';
import 'dart:math' as math;

import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:flutter/services.dart';

import 'engine/shot_prompts.dart' show cleanSpeechText;
import 'engine/validation.dart' show estimateSpeechSeconds;

/// One shot of the timeline, with what the phone has for it.
class RenderShot {
  final String id;
  final double plannedSeconds;
  final String? clipPath;
  final String? imagePath;
  final List<String> lines; // dialogue text spoken in this shot (for captions)

  const RenderShot({required this.id, required this.plannedSeconds, this.clipPath, this.imagePath, this.lines = const []});
}

/// FFmpeg on the phone: clips (with their own Veo sound) -> one vertical video with captions and music.
/// 720x1280 (Flow clips are 720p) keeps renders fast on a phone.
class PhoneRenderer {
  static const w = 720;
  static const h = 1280;
  static const fps = 30;
  static const leadS = 0.3;
  static const gapS = 0.15;

  String? _fontDir;

  /// Caption font (Inter Bold, SIL OFL) copied out of the app bundle for libass.
  Future<String> _fonts(Directory work) async {
    if (_fontDir != null) return _fontDir!;
    final dir = Directory('${work.parent.path}/.fonts')..createSync(recursive: true);
    final file = File('${dir.path}/Inter_700Bold.ttf');
    if (!file.existsSync()) {
      final data = await rootBundle.load('assets/fonts/Inter_700Bold.ttf');
      file.writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    }
    await FFmpegKitConfig.setFontDirectory(dir.path);
    _fontDir = dir.path;
    return dir.path;
  }

  /// Shots are joined with `-c copy`, so every segment uses one codec that every build has (LGPL build: no x264).
  static const _segCodec = ['-c:v', 'mpeg4', '-q:v', '2', '-pix_fmt', 'yuv420p'];

  /// H.264 from the phone's own hardware encoder; MPEG-4 if that fails.
  static List<List<String>> get _finalCodecs => [
        if (Platform.isAndroid) ['-c:v', 'h264_mediacodec', '-b:v', '6M', '-pix_fmt', 'yuv420p'],
        if (Platform.isIOS) ['-c:v', 'h264_videotoolbox', '-b:v', '6M', '-pix_fmt', 'yuv420p', '-allow_sw', '1'],
        ['-c:v', 'mpeg4', '-q:v', '2', '-pix_fmt', 'yuv420p'],
      ];
  List<String>? _workingCodec;

  /// Runs an encode, trying the H.264 hardware encoder first. [build] gets the video codec arguments.
  Future<void> _encode(List<String> Function(List<String> codec) build) async {
    final options = [if (_workingCodec != null) _workingCodec!, ..._finalCodecs.where((c) => c != _workingCodec)];
    Object? lastError;
    for (final codec in options) {
      try {
        await _run(build(codec));
        _workingCodec = codec;
        return;
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? Exception('ffmpeg failed');
  }

  Future<void> _run(List<String> args) async {
    final session = await FFmpegKit.executeWithArguments(['-hide_banner', '-y', ...args]);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      final logs = await session.getAllLogsAsString() ?? '';
      final tail = logs.length > 1500 ? logs.substring(logs.length - 1500) : logs;
      throw Exception('ffmpeg failed: $tail');
    }
  }

  Future<({double? duration, bool hasAudio})> probe(String path) async {
    final session = await FFprobeKit.getMediaInformation(path);
    final info = session.getMediaInformation();
    final duration = double.tryParse(info?.getDuration() ?? '');
    final hasAudio = (info?.getStreams() ?? const []).any((s) => s.getType() == 'audio');
    return (duration: duration, hasAudio: hasAudio);
  }

  /// Renders [shots] into [outFile]. Returns the length in seconds.
  Future<double> renderEpisode({
    required List<RenderShot> shots,
    required File outFile,
    required Directory work,
    String? musicPath,
    bool captions = true,
    bool clipAudio = true,
    bool watermark = false,
    required void Function(String) log,
  }) async {
    if (work.existsSync()) work.deleteSync(recursive: true);
    work.createSync(recursive: true);
    final segs = <String>[];
    final cues = <({double start, double end, String text})>[];
    var t = 0.0;

    for (var i = 0; i < shots.length; i++) {
      final s = shots[i];
      final seg = '${work.path}/seg_$i.mp4';
      double dur;
      const vNorm = 'scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,fps=$fps,setsar=1,format=yuv420p';
      const encode = [..._segCodec, '-c:a', 'aac', '-b:a', '160k', '-ar', '48000', '-ac', '2'];
      if (s.clipPath != null) {
        final p = await probe(s.clipPath!);
        dur = math.min(p.duration ?? s.plannedSeconds, 15.0);
        final useSound = clipAudio && p.hasAudio;
        log('  ${s.id}: clip ${dur.toStringAsFixed(1)}s${useSound ? ' with its sound' : ''}');
        await _run([
          '-i', s.clipPath!,
          if (!useSound) ...['-f', 'lavfi', '-t', dur.toStringAsFixed(3), '-i', 'anullsrc=r=48000:cl=stereo'],
          '-t', dur.toStringAsFixed(3),
          '-map', '0:v:0', '-map', useSound ? '0:a:0' : '1:a:0',
          '-vf', vNorm,
          ...encode,
          seg,
        ]);
      } else if (s.imagePath != null) {
        dur = s.plannedSeconds;
        final n = (dur * fps).round();
        log('  ${s.id}: image ${dur.toStringAsFixed(1)}s');
        await _run([
          '-loop', '1', '-t', dur.toStringAsFixed(3), '-i', s.imagePath!,
          '-f', 'lavfi', '-t', dur.toStringAsFixed(3), '-i', 'anullsrc=r=48000:cl=stereo',
          '-vf',
          "scale=${w * 2}:${h * 2}:force_original_aspect_ratio=increase,crop=${w * 2}:${h * 2},"
              "zoompan=z='1+0.08*on/$n':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=$n:s=${w}x$h:fps=$fps,setsar=1,format=yuv420p",
          '-frames:v', '$n',
          ...encode,
          seg,
        ]);
      } else {
        dur = s.plannedSeconds;
        log('  ${s.id}: no clip yet - black ${dur.toStringAsFixed(1)}s');
        await _run([
          '-f', 'lavfi', '-i', 'color=c=black:s=${w}x$h:r=$fps:d=${dur.toStringAsFixed(3)}',
          '-f', 'lavfi', '-t', dur.toStringAsFixed(3), '-i', 'anullsrc=r=48000:cl=stereo',
          '-pix_fmt', 'yuv420p',
          ...encode,
          seg,
        ]);
      }
      // Captions: the lines of this shot, timed from the text length.
      var cursor = t + leadS;
      for (final line in s.lines) {
        final text = cleanSpeechText(line);
        if (text.isEmpty) continue;
        final d = math.min(estimateSpeechSeconds(text), math.max(0.6, t + dur - cursor - 0.1));
        final chunks = captionChunks(text);
        final total = chunks.fold<int>(0, (sum, c) => sum + c.length);
        var ct = cursor;
        for (final c in chunks) {
          final cd = d * c.length / (total == 0 ? 1 : total);
          cues.add((start: ct, end: ct + cd, text: c));
          ct += cd;
        }
        cursor += d + gapS;
      }
      segs.add(seg);
      t += dur;
    }

    log('Joining ${segs.length} shots (${t.toStringAsFixed(0)}s)...');
    final list = File('${work.path}/list.txt')..writeAsStringSync(segs.map((s) => "file '$s'").join('\n'));
    final joined = '${work.path}/joined.mp4';
    await _run(['-f', 'concat', '-safe', '0', '-i', list.path, '-c', 'copy', joined]);

    final srt = File('${work.path}/captions.srt')..writeAsStringSync(_srt(cues));
    final useSubs = captions && cues.isNotEmpty;
    final fontDir = (useSubs || watermark) ? await _fonts(work) : null;
    log('Final mix${useSubs ? ' + captions' : ''}${musicPath != null ? ' + music' : ''}...');
    const style = 'FontName=Inter,FontSize=13,Bold=1,PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,BorderStyle=1,Outline=2,Shadow=0,Alignment=2,MarginV=70';
    final filters = <String>[
      if (useSubs) "subtitles=${srt.path}:fontsdir=$fontDir:force_style='$style'",
      if (watermark)
        "drawtext=fontfile=$fontDir/Inter_700Bold.ttf:text='Made with ScenaAI':fontcolor=white@0.8:fontsize=26:"
            'box=1:boxcolor=black@0.35:boxborderw=10:x=w-tw-28:y=72',
    ];
    final video = '[0:v]${filters.isEmpty ? 'null' : filters.join(',')}[v]';
    final audio = musicPath != null
        ? "[1:a]aresample=48000,aformat=channel_layouts=stereo,volume=0.08,atrim=0:${t.toStringAsFixed(3)},"
            "afade=t=out:st=${math.max(0, t - 1.5).toStringAsFixed(3)}:d=1.5[mus];"
            '[0:a][mus]amix=inputs=2:normalize=0:dropout_transition=0,loudnorm=I=-14:TP=-1.5:LRA=11,aresample=48000[a]'
        : '[0:a]loudnorm=I=-14:TP=-1.5:LRA=11,aresample=48000[a]';
    final tmpOut = '${work.path}/final.mp4';
    await _encode((codec) => [
          '-i', joined,
          if (musicPath != null) ...['-stream_loop', '-1', '-i', musicPath],
          '-filter_complex', '$video;$audio',
          '-map', '[v]', '-map', '[a]',
          ...codec,
          '-c:a', 'aac', '-b:a', '192k',
          '-t', t.toStringAsFixed(3),
          '-movflags', '+faststart',
          tmpOut,
        ]);
    File(tmpOut).copySync(outFile.path);
    srt.copySync('${outFile.parent.path}/captions.srt');
    work.deleteSync(recursive: true);
    return t;
  }

  /// Several finished episodes -> one long video (vertical, and/or 16:9 on a blurred background).
  Future<List<File>> compile({
    required List<String> finals,
    required Directory outDir,
    required String baseName,
    required bool vertical,
    required bool landscape,
    required void Function(String) log,
  }) async {
    outDir.createSync(recursive: true);
    final v = File('${outDir.path}/$baseName-vertical.mp4');
    log('Joining ${finals.length} episodes...');
    final norm = [
      for (var i = 0; i < finals.length; i++)
        '[$i:v]scale=$w:$h:force_original_aspect_ratio=decrease,pad=$w:$h:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=$fps[v$i];'
            '[$i:a]aresample=48000,aformat=channel_layouts=stereo[a$i]'
    ].join(';');
    final concat = '${[for (var i = 0; i < finals.length; i++) '[v$i][a$i]'].join()}concat=n=${finals.length}:v=1:a=1[v][a]';
    await _encode((codec) => [
          for (final f in finals) ...['-i', f],
          '-filter_complex', '$norm;$concat',
          '-map', '[v]', '-map', '[a]',
          ...codec,
          '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart',
          v.path,
        ]);
    final out = <File>[];
    if (vertical) out.add(v);
    if (landscape) {
      log('Making the 16:9 version for YouTube...');
      final l = File('${outDir.path}/$baseName-landscape.mp4');
      await _encode((codec) => [
            '-i', v.path,
            '-filter_complex',
            '[0:v]split[a][b];[a]scale=320:180:force_original_aspect_ratio=increase,crop=320:180,boxblur=10:2,eq=brightness=-0.12,scale=1280:720[bg];'
                '[b]scale=-2:720[fg];[bg][fg]overlay=(W-w)/2:0,setsar=1[v]',
            '-map', '[v]', '-map', '0:a',
            ...codec,
            '-c:a', 'copy', '-movflags', '+faststart',
            l.path,
          ]);
      out.add(l);
    }
    if (!vertical) v.deleteSync();
    return out;
  }

  /// Thumbnails from one frame: a vertical cover (Shorts / Reels / TikTok) and a 16:9 YouTube thumbnail,
  /// both with the hook text. [source] is a clip, an image or the final video; [atSeconds] picks the frame.
  Future<void> makeThumbnails({
    required String source,
    required double atSeconds,
    required String text,
    required File vertical,
    required File landscape,
    required Directory work,
  }) async {
    work.createSync(recursive: true);
    final fontDir = await _fonts(work);
    final frame = '${work.path}/thumb_frame.png';
    final isImage = RegExp(r'\.(png|jpe?g|webp)$', caseSensitive: false).hasMatch(source);
    await _run([
      if (!isImage) ...['-ss', atSeconds.toStringAsFixed(2)],
      '-i', source,
      '-frames:v', '1',
      frame,
    ]);
    final textFile = File('${work.path}/thumb_text.txt')..writeAsStringSync(text);
    String draw(int size, String x, String y) =>
        "drawtext=fontfile=$fontDir/Inter_700Bold.ttf:textfile=${textFile.path}:fontsize=$size:fontcolor=white:"
        'line_spacing=${(size * 0.15).round()}:borderw=${(size / 14).round()}:bordercolor=black:'
        'shadowx=0:shadowy=${(size / 18).round()}:shadowcolor=black@0.6:x=$x:y=$y';
    // Vertical 1080x1920: frame fills, dark fade at the bottom, big text over it.
    await _run([
      '-i', frame,
      '-vf',
      'scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1,'
          'drawbox=x=0:y=ih*0.58:w=iw:h=ih*0.42:color=black@0.45:t=fill,'
          '${draw(110, '(w-text_w)/2', 'h*0.66')}',
      '-frames:v', '1', '-q:v', '2',
      vertical.path,
    ]);
    // Landscape 1280x720: blurred fill, the frame on the right, text on the left.
    await _run([
      '-i', frame,
      '-filter_complex',
      '[0:v]split[a][b];'
          '[a]scale=320:180:force_original_aspect_ratio=increase,crop=320:180,boxblur=8:2,eq=brightness=-0.25,scale=1280:720[bg];'
          '[b]scale=-2:720[fg];[bg][fg]overlay=W-w-40:0,setsar=1,'
          '${draw(78, '60', '(h-text_h)/2')}[v]',
      '-map', '[v]',
      '-frames:v', '1', '-q:v', '2',
      landscape.path,
    ]);
    File(frame).deleteSync();
    textFile.deleteSync();
  }

  static String _srt(List<({double start, double end, String text})> cues) {
    String ts(double s) {
      final ms = (s * 1000).round().clamp(0, 1 << 31);
      final hh = (ms ~/ 3600000).toString().padLeft(2, '0');
      final mm = ((ms % 3600000) ~/ 60000).toString().padLeft(2, '0');
      final ss = ((ms % 60000) ~/ 1000).toString().padLeft(2, '0');
      return '$hh:$mm:$ss,${(ms % 1000).toString().padLeft(3, '0')}';
    }

    final b = StringBuffer();
    for (var i = 0; i < cues.length; i++) {
      b.write('${i + 1}\n${ts(cues[i].start)} --> ${ts(cues[i].end)}\n${cues[i].text}\n\n');
    }
    return b.toString();
  }
}

/// Short caption chunks for vertical video (port of captionChunks in assembleEpisode.js).
List<String> captionChunks(String text, [int maxChars = 22]) {
  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  final chunks = <String>[];
  var cur = <String>[];
  final endSentence = RegExp('[.!?\u2026]["\')]?\$');
  final softBreak = RegExp('[,;:\u2014]\$');
  void flush() {
    if (cur.isNotEmpty) chunks.add(cur.join(' '));
    cur = [];
  }

  for (final w in words) {
    if (cur.isNotEmpty && [...cur, w].join(' ').length > maxChars) flush();
    cur.add(w);
    if (endSentence.hasMatch(w)) {
      flush();
    } else if (softBreak.hasMatch(w) && cur.join(' ').length >= maxChars * 0.45) {
      flush();
    }
  }
  flush();

  final out = <String>[];
  for (var i = 0; i < chunks.length; i++) {
    final c = chunks[i];
    final orphan = !c.contains(' ') && c.length <= 7 && chunks.length > 1;
    final prev = out.isEmpty ? null : out.last;
    if (orphan && prev != null && !endSentence.hasMatch(prev) && '$prev $c'.length <= maxChars + 6) {
      out[out.length - 1] = '$prev $c';
    } else if (orphan && !endSentence.hasMatch(c) && i + 1 < chunks.length && '$c ${chunks[i + 1]}'.length <= maxChars + 6) {
      chunks[i + 1] = '$c ${chunks[i + 1]}';
    } else {
      out.add(c);
    }
  }
  return out;
}
