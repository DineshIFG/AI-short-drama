import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../network/api_client.dart';

/// Links the app opens. Flow and Gemini open in the browser or their app.
class Links {
  Links._();

  static const flow = 'https://labs.google/fx/tools/flow';
  static const gemini = 'https://gemini.google.com/app';
}

final ImagePicker _picker = ImagePicker();

Future<String?> pickImageFromGallery() async => (await _picker.pickImage(source: ImageSource.gallery))?.path;

Future<String?> pickVideoFromGallery() async => (await _picker.pickVideo(source: ImageSource.gallery))?.path;

/// Several clips at once, in the order they were tapped in the picker.
Future<List<String>> pickVideosFromGallery() async {
  final files = await _picker.pickMultipleMedia();
  final video = RegExp(r'\.(mp4|mov|m4v|3gp|webm|mkv)$', caseSensitive: false);
  return files.map((f) => f.path).where(video.hasMatch).toList();
}

Future<String?> pickAudioFile() async {
  final result = await FilePicker.platform.pickFiles(type: FileType.audio);
  return result?.files.single.path;
}

void showSnack(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      duration: Duration(seconds: error ? 5 : 2),
      backgroundColor: error ? const Color(0xFF5B1D2A) : null,
    ));
}

Future<void> copyText(BuildContext context, String text, String what) async {
  await Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.lightImpact();
  if (context.mounted) showSnack(context, '$what copied');
}

Future<void> openLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showSnack(context, 'Could not open $url', error: true);
}

/// Media files from the studio, cached in the app's temp folder for sharing / saving.
class MediaActions {
  final ApiClient api;

  const MediaActions(this.api);

  Future<File> _download(String relativeUrl, String fileName) async {
    final dir = await getTemporaryDirectory();
    final target = File('${dir.path}/$fileName');
    if (relativeUrl.startsWith('file://')) {
      // phone mode: already on the phone; copy so shared files get a readable name
      return File(Uri.parse(relativeUrl).toFilePath()).copy(target.path);
    }
    return api.download(relativeUrl, target);
  }

  static String _ext(String url, String fallback) {
    final path = Uri.parse(url).path;
    final dot = path.lastIndexOf('.');
    return dot == -1 ? fallback : path.substring(dot);
  }

  Future<bool> _ensureGalleryAccess() async {
    if (await Gal.hasAccess()) return true;
    return Gal.requestAccess();
  }

  Future<void> saveVideoToPhotos(BuildContext context, String relativeUrl, String name) async {
    try {
      if (!await _ensureGalleryAccess()) throw Exception('Photos access was not allowed');
      final file = await _download(relativeUrl, '$name${_ext(relativeUrl, '.mp4')}');
      await Gal.putVideo(file.path, album: 'ScenaAI');
      if (context.mounted) showSnack(context, 'Saved to Photos');
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not save: $e', error: true);
    }
  }

  Future<void> saveImagesToPhotos(BuildContext context, List<String> relativeUrls, String name) async {
    try {
      if (!await _ensureGalleryAccess()) throw Exception('Photos access was not allowed');
      var i = 0;
      for (final url in relativeUrls) {
        i++;
        final file = await _download(url, '${name}_$i${_ext(url, '.png')}');
        await Gal.putImage(file.path, album: 'ScenaAI');
      }
      if (context.mounted) {
        showSnack(context, relativeUrls.length == 1 ? 'Image saved to Photos' : '${relativeUrls.length} images saved to Photos');
      }
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not save: $e', error: true);
    }
  }

  Future<void> share(BuildContext context, String relativeUrl, String name, {String? text}) async {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      final file = await _download(relativeUrl, '$name${_ext(relativeUrl, '.mp4')}');
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: text, sharePositionOrigin: origin));
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not share: $e', error: true);
    }
  }
}
