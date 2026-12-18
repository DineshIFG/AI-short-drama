import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'engine/json_util.dart';

/// Files of phone mode, inside the app's private Documents folder:
///   studio/series/<id>.json                       series bibles
///   studio/output/<series>/refs/<character>/       reference photos
///   studio/output/<series>/ep-NN-<slug>/           episode.json, outline, screenplay, shotlist, shots/, final video
///   studio/output/<series>/compilations/           full stories
/// Media files get a timestamp in their name, so a replaced image or clip never shows a cached old version.
class LocalStore {
  final Directory root;

  LocalStore._(this.root);

  static Future<LocalStore> open() async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory('${docs.path}/studio');
    await Directory('${root.path}/series').create(recursive: true);
    await Directory('${root.path}/output').create(recursive: true);
    return LocalStore._(root);
  }

  Directory get seriesDir => Directory('${root.path}/series');
  Directory get outputDir => Directory('${root.path}/output');
  File seriesFile(String id) => File('${seriesDir.path}/$id.json');
  Directory seriesOutput(String sid) => Directory('${outputDir.path}/$sid');
  Directory refsDir(String sid, String cid) => Directory('${seriesOutput(sid).path}/refs/$cid');
  Directory episodeDir(String sid, String eid) => Directory('${seriesOutput(sid).path}/$eid');
  Directory compilationsDir(String sid) => Directory('${seriesOutput(sid).path}/compilations');

  JsonMap readJson(File f) => JsonMap.from(jsonDecode(f.readAsStringSync()) as Map);

  void writeJson(File f, Object data) {
    f.parent.createSync(recursive: true);
    f.writeAsStringSync('${prettyJson.convert(data)}\n');
  }

  List<File> seriesFiles() {
    if (!seriesDir.existsSync()) return [];
    return seriesDir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  List<Directory> episodeDirs(String sid) {
    final dir = seriesOutput(sid);
    if (!dir.existsSync()) return [];
    return dir
        .listSync()
        .whereType<Directory>()
        .where((d) => RegExp(r'^ep-\d+').hasMatch(_name(d.path)) && File('${d.path}/episode.json').existsSync())
        .toList();
  }

  /// Newest file named "<prefix>.<anything>.<ext>" or "<prefix>.<ext>".
  File? findMedia(Directory dir, String prefix, List<String> exts) {
    if (!dir.existsSync()) return null;
    final matches = dir.listSync().whereType<File>().where((f) {
      final n = _name(f.path).toLowerCase();
      return n.startsWith('${prefix.toLowerCase()}.') && exts.any((e) => n.endsWith(e));
    }).toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return matches.isEmpty ? null : matches.first;
  }

  void removeMedia(Directory dir, String prefix, List<String> exts) {
    if (!dir.existsSync()) return;
    for (final f in dir.listSync().whereType<File>()) {
      final n = _name(f.path).toLowerCase();
      if (n.startsWith('${prefix.toLowerCase()}.') && exts.any((e) => n.endsWith(e))) f.deleteSync();
    }
  }

  /// Copy a picked file in as "<prefix>.<timestamp>.<ext>", replacing older versions.
  File saveMedia(String sourcePath, Directory dir, String prefix, List<String> exts) {
    var ext = sourcePath.contains('.') ? sourcePath.substring(sourcePath.lastIndexOf('.')).toLowerCase() : '';
    if (ext == '.jpeg') ext = '.jpg';
    if (!exts.contains(ext)) throw Exception('File type $ext is not supported here (use ${exts.join(', ')})');
    dir.createSync(recursive: true);
    removeMedia(dir, prefix, exts);
    final target = File('${dir.path}/$prefix.${DateTime.now().millisecondsSinceEpoch}$ext');
    File(sourcePath).copySync(target.path);
    return target;
  }

  static String url(File f) => Uri.file(f.path).toString();
  static String _name(String path) => path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);
  static String nameOf(FileSystemEntity e) => _name(e.path);
}

const imageExts = ['.png', '.jpg', '.webp'];
const videoExts = ['.mp4', '.mov', '.m4v', '.webm'];
const audioExts = ['.mp3', '.m4a', '.aac', '.wav', '.ogg'];
