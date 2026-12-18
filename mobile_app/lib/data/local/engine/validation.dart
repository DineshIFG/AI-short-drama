// Phone-mode port of src/domain/schemas.js + validators.js (same rules as the PC studio).
import 'dart:math' as math;

import 'json_util.dart';

const narrator = 'narrator';
const wordsPerSecond = 2.5;
const maxStillS = 7;
const maxVideoS = 8;
const speechPaddingS = 0.5;
const flowClipLengths = [4, 6, 8];

const shotSizes = ['extreme_wide', 'wide', 'medium', 'medium_close', 'close_up', 'extreme_close_up', 'over_the_shoulder', 'insert'];
const cameraMoves = ['static', 'slow_zoom_in', 'slow_zoom_out', 'pan_left', 'pan_right', 'tilt_up', 'tilt_down', 'push_in', 'handheld'];
const _speakerSafeSizes = {'extreme_wide', 'wide', 'insert'};

bool isAiVideo(JsonMap series) => mapOf(series['format'])['production'] == 'ai_video';

int flowClipLength(num seconds) => flowClipLengths.firstWhere((l) => l >= seconds, orElse: () => flowClipLengths.last);

double estimateSpeechSeconds(String text) {
  final clean = text.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
  final words = clean.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  return words / wordsPerSecond + 0.3;
}

class CheckResult {
  final List<String> errors;
  final List<String> warnings;
  final JsonMap? data; // normalised data when the schema check passed

  const CheckResult(this.errors, this.warnings, [this.data]);

  bool get ok => errors.isEmpty;
}

/// Small schema checker: collects readable errors like zod does ("beats.0.scene_id: ...").
class _Schema {
  final List<String> errors = [];

  String text(JsonMap m, String key, String path, {int min = 1, int? max, RegExp? pattern, String? def}) {
    final v = m[key];
    if (v == null && def != null) {
      m[key] = def;
      return def;
    }
    if (v is! String) {
      errors.add('$path.$key: expected a string');
      return '';
    }
    if (v.length < min) errors.add('$path.$key: too short (min $min characters)');
    if (max != null && v.length > max) errors.add('$path.$key: too long (max $max characters)');
    if (pattern != null && !pattern.hasMatch(v)) errors.add('$path.$key: invalid format ("$v")');
    return v;
  }

  String oneOf(JsonMap m, String key, String path, List<String> allowed, {String? def}) {
    final v = m[key];
    if (v == null && def != null) {
      m[key] = def;
      return def;
    }
    if (v is! String || !allowed.contains(v)) {
      errors.add('$path.$key: must be one of ${allowed.join(', ')} (got "$v")');
      return allowed.first;
    }
    return v;
  }

  num number(JsonMap m, String key, String path, {num? min, num? max, num? def, bool integer = false}) {
    final v = m[key];
    if (v == null && def != null) {
      m[key] = def;
      return def;
    }
    if (v is! num) {
      errors.add('$path.$key: expected a number');
      return min ?? 0;
    }
    if (integer && v != v.roundToDouble()) errors.add('$path.$key: expected a whole number');
    if (min != null && v < min) errors.add('$path.$key: must be >= $min');
    if (max != null && v > max) errors.add('$path.$key: must be <= $max');
    return v;
  }

  List<JsonMap> objects(JsonMap m, String key, String path, {int min = 0, bool optional = false}) {
    final v = m[key];
    if (v == null && optional) {
      m[key] = <dynamic>[];
      return [];
    }
    if (v is! List) {
      errors.add('$path.$key: expected a list');
      return [];
    }
    final list = <JsonMap>[];
    for (var i = 0; i < v.length; i++) {
      final e = v[i];
      if (e is Map) {
        final copy = JsonMap.from(e);
        v[i] = copy;
        list.add(copy);
      } else {
        errors.add('$path.$key.$i: expected an object');
      }
    }
    if (list.length < min) errors.add('$path.$key: needs at least $min item(s)');
    return list;
  }

  List<String> strings(JsonMap m, String key, String path, {int min = 0, int? max, RegExp? pattern, bool optional = false}) {
    final v = m[key];
    if (v == null && optional) {
      m[key] = <dynamic>[];
      return [];
    }
    if (v is! List || v.any((e) => e is! String)) {
      errors.add('$path.$key: expected a list of strings');
      return [];
    }
    final list = v.cast<String>().toList();
    if (list.length < min) errors.add('$path.$key: needs at least $min item(s)');
    if (max != null && list.length > max) errors.add('$path.$key: at most $max item(s)');
    if (pattern != null) {
      for (final s in list) {
        if (!pattern.hasMatch(s)) errors.add('$path.$key: invalid value "$s"');
      }
    }
    return list;
  }

  JsonMap object(JsonMap m, String key, String path, {bool optional = false}) {
    final v = m[key];
    if (v == null && optional) {
      final created = <String, dynamic>{};
      m[key] = created;
      return created;
    }
    if (v is! Map) {
      errors.add('$path.$key: expected an object');
      return <String, dynamic>{};
    }
    final copy = JsonMap.from(v);
    m[key] = copy;
    return copy;
  }
}

final _id = RegExp(r'^.{1,40}$');
final _sceneId = RegExp(r'^S\d+$');
final _lineId = RegExp(r'^L\d+$');
final _shotId = RegExp(r'^SH\d+[a-z]?$');

// ---------------------------------------------------------------- series bible

CheckResult checkSeries(JsonMap raw) {
  final m = JsonMap.from(raw);
  final s = _Schema();
  s.text(m, 'id', 'series', pattern: _id);
  s.text(m, 'title', 'series');
  s.text(m, 'genre', 'series');
  s.text(m, 'tone', 'series');
  final f = s.object(m, 'format', 'series');
  s.oneOf(f, 'aspect_ratio', 'format', ['9:16', '16:9', '1:1'], def: '9:16');
  s.number(f, 'target_duration_s', 'format', min: 15, max: 600, def: 60, integer: true);
  s.number(f, 'max_video_shots', 'format', min: 0, max: 20, def: 3, integer: true);
  s.text(f, 'language', 'format', def: 'en');
  s.oneOf(f, 'ending', 'format', ['cliffhanger', 'lesson'], def: 'cliffhanger');
  s.oneOf(f, 'production', 'format', ['stills', 'ai_video'], def: 'stills');
  s.oneOf(f, 'flow_model', 'format', ['lite', 'auto'], def: 'lite');
  s.text(m, 'visual_style', 'series', min: 10);
  final chars = s.objects(m, 'characters', 'series', min: 1);
  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    final p = 'characters.$i';
    s.text(c, 'id', p, pattern: _id);
    s.text(c, 'name', p);
    s.text(c, 'role', p);
    s.text(c, 'visual', p, min: 10);
    s.text(c, 'wardrobe', p, min: 3);
    final v = s.object(c, 'voice', p, optional: true);
    for (final k in ['kokoro_voice', 'description', 'flow_voice', 'elevenlabs_voice_id']) {
      v[k] = str(v[k]);
    }
  }
  final locs = s.objects(m, 'locations', 'series', min: 1);
  for (var i = 0; i < locs.length; i++) {
    s.text(locs[i], 'id', 'locations.$i', pattern: _id);
    s.text(locs[i], 'name', 'locations.$i');
    s.text(locs[i], 'visual', 'locations.$i', min: 10);
  }
  s.strings(m, 'rules', 'series', optional: true);
  m['narrator_voice'] = str(m['narrator_voice']).isEmpty ? 'am_michael' : m['narrator_voice'];

  final errors = [...s.errors];
  final seen = <String>{};
  for (final c in chars) {
    if (!seen.add('c:${c['id']}')) errors.add('duplicate character id "${c['id']}"');
    if (c['id'] == narrator) errors.add('"$narrator" is reserved, do not use it as a character id');
  }
  for (final l in locs) {
    if (!seen.add('l:${l['id']}')) errors.add('duplicate location id "${l['id']}"');
  }
  return CheckResult(errors, const [], errors.isEmpty ? m : null);
}

// ---------------------------------------------------------------- outline

CheckResult checkOutline(JsonMap raw, JsonMap series) {
  final m = JsonMap.from(raw);
  final s = _Schema();
  s.text(m, 'title', 'outline');
  s.text(m, 'logline', 'outline', min: 10);
  s.text(m, 'hook', 'outline', min: 5);
  final beats = s.objects(m, 'beats', 'outline', min: 2);
  for (var i = 0; i < beats.length; i++) {
    final b = beats[i];
    s.text(b, 'scene_id', 'beats.$i', pattern: _sceneId);
    s.text(b, 'location_id', 'beats.$i');
    s.strings(b, 'characters', 'beats.$i', min: 1);
    s.text(b, 'summary', 'beats.$i', min: 5);
    s.text(b, 'emotional_turn', 'beats.$i', min: 3);
  }
  s.text(m, 'cliffhanger', 'outline', min: 5);
  if (s.errors.isNotEmpty) return CheckResult(s.errors, const []);

  final errors = <String>[];
  final warnings = <String>[];
  final charIds = mapsOf(series['characters']).map((c) => str(c['id'])).toSet();
  final locIds = mapsOf(series['locations']).map((l) => str(l['id'])).toSet();
  final sceneIds = <String>{};
  for (final b in beats) {
    final sid = str(b['scene_id']);
    if (!sceneIds.add(sid)) errors.add('beat $sid: duplicate scene_id');
    if (!locIds.contains(b['location_id'])) errors.add('beat $sid: unknown location_id "${b['location_id']}". Allowed: ${locIds.join(', ')}');
    for (final c in strsOf(b['characters'])) {
      if (!charIds.contains(c)) errors.add('beat $sid: unknown character "$c". Allowed: ${charIds.join(', ')}');
    }
    if (strsOf(b['characters']).length > 3) warnings.add('beat $sid: more than 3 characters is hard to keep consistent');
  }
  final target = intOf(mapOf(series['format'])['target_duration_s'], 60);
  final maxScenes = math.max(2, (target / 12).ceil());
  if (beats.length > maxScenes) errors.add('too many scenes (${beats.length}) for ${target}s. Use at most $maxScenes.');
  return CheckResult(errors, warnings, errors.isEmpty ? m : null);
}

// ---------------------------------------------------------------- screenplay

CheckResult checkScreenplay(JsonMap raw, JsonMap outline, JsonMap series) {
  final m = JsonMap.from(raw);
  final s = _Schema();
  s.text(m, 'title', 'screenplay');
  final scenes = s.objects(m, 'scenes', 'screenplay', min: 1);
  for (var i = 0; i < scenes.length; i++) {
    final sc = scenes[i];
    s.text(sc, 'id', 'scenes.$i', pattern: _sceneId);
    s.text(sc, 'location_id', 'scenes.$i');
    s.oneOf(sc, 'time_of_day', 'scenes.$i', ['day', 'evening', 'night', 'dawn']);
    s.text(sc, 'description', 'scenes.$i', min: 5);
    final lines = s.objects(sc, 'lines', 'scenes.$i');
    for (var j = 0; j < lines.length; j++) {
      final p = 'scenes.$i.lines.$j';
      s.text(lines[j], 'id', p, pattern: _lineId);
      s.text(lines[j], 'character_id', p);
      s.text(lines[j], 'text', p, max: 220);
      s.text(lines[j], 'emotion', p, min: 2);
    }
  }
  if (s.errors.isNotEmpty) return CheckResult(s.errors, const []);

  final errors = <String>[];
  final warnings = <String>[];
  final charIds = mapsOf(series['characters']).map((c) => str(c['id'])).toSet();
  final locIds = mapsOf(series['locations']).map((l) => str(l['id'])).toSet();
  final beatIds = mapsOf(outline['beats']).map((b) => str(b['scene_id'])).toSet();
  final lineIds = <String>{};
  var speech = 0.0;
  for (final sc in scenes) {
    if (!beatIds.contains(sc['id'])) warnings.add('scene ${sc['id']} is not in the outline');
    if (!locIds.contains(sc['location_id'])) errors.add('scene ${sc['id']}: unknown location_id "${sc['location_id']}"');
    for (final l in mapsOf(sc['lines'])) {
      if (!lineIds.add(str(l['id']))) errors.add('duplicate line id "${l['id']}"');
      final who = str(l['character_id']);
      if (who != narrator && !charIds.contains(who)) {
        errors.add('line ${l['id']}: unknown character_id "$who". Allowed: ${charIds.join(', ')}, $narrator');
      }
      speech += estimateSpeechSeconds(str(l['text']));
    }
  }
  final target = intOf(mapOf(series['format'])['target_duration_s'], 60);
  final maxSpeech = target * 0.75;
  if (speech > maxSpeech) {
    errors.add('dialogue is too long: about ${speech.round()}s of speech for a ${target}s episode. '
        'Cut lines so speech is under ${maxSpeech.round()}s (about ${(maxSpeech * wordsPerSecond).floor()} words total).');
  }
  if (lineIds.isEmpty) errors.add('screenplay has no dialogue lines');
  return CheckResult(errors, warnings, errors.isEmpty ? m : null);
}

// ---------------------------------------------------------------- shot list

CheckResult checkShotListSchema(JsonMap raw) {
  final m = JsonMap.from(raw);
  final s = _Schema();
  final shots = s.objects(m, 'shots', 'shotlist', min: 3);
  for (var i = 0; i < shots.length; i++) {
    final sh = shots[i];
    final p = 'shots.$i';
    s.text(sh, 'id', p, pattern: _shotId);
    s.text(sh, 'scene_id', p, pattern: _sceneId);
    s.oneOf(sh, 'kind', p, ['still', 'video']);
    s.number(sh, 'duration_s', p, min: 1, max: 10);
    s.oneOf(sh, 'shot_size', p, shotSizes);
    s.oneOf(sh, 'camera_move', p, cameraMoves);
    s.strings(sh, 'characters', p);
    s.text(sh, 'subject_action', p, min: 5);
    s.text(sh, 'emotion', p, min: 2);
    s.strings(sh, 'line_ids', p, max: 2, pattern: _lineId);
    sh['sfx'] = str(sh['sfx']);
    sh['setting_override'] = str(sh['setting_override']);
    s.oneOf(sh, 'transition_in', p, ['cut', 'fade', 'dissolve'], def: 'cut');
  }
  return CheckResult(s.errors, const [], s.errors.isEmpty ? m : null);
}

CheckResult checkShotList(JsonMap raw, JsonMap screenplay, JsonMap series) {
  final schema = checkShotListSchema(raw);
  if (!schema.ok) return schema;
  final m = schema.data!;
  final aiVideo = isAiVideo(series);
  final errors = <String>[];
  final warnings = <String>[];
  final charIds = mapsOf(series['characters']).map((c) => str(c['id'])).toSet();
  final scenes = {for (final sc in mapsOf(screenplay['scenes'])) str(sc['id']): sc};
  final allLines = <String, JsonMap>{};
  for (final sc in scenes.values) {
    for (final l in mapsOf(sc['lines'])) {
      allLines[str(l['id'])] = {...l, 'scene_id': sc['id']};
    }
  }
  final shotIds = <String>{};
  final usedLines = <String, String>{};
  var total = 0.0;
  var videoShots = 0;

  for (final shot in mapsOf(m['shots'])) {
    final id = str(shot['id']);
    if (!shotIds.add(id)) errors.add('duplicate shot id "$id"');
    final dur = numOf(shot['duration_s']);
    total += dur;
    final scene = scenes[shot['scene_id']];
    if (scene == null) errors.add('shot $id: unknown scene_id "${shot['scene_id']}"');
    final chars = strsOf(shot['characters']);
    for (final c in chars) {
      if (!charIds.contains(c)) errors.add('shot $id: unknown character "$c"');
    }
    final kind = str(shot['kind']);
    if (kind == 'video') {
      videoShots++;
      if (dur < 4 || dur > maxVideoS) errors.add('shot $id: video shots must be 4-${maxVideoS}s (got $dur)');
    } else if (dur < 2 || dur > maxStillS) {
      errors.add('shot $id: still shots must be 2-${maxStillS}s (got $dur)');
    }
    var speech = 0.0;
    final lineIds = strsOf(shot['line_ids']);
    for (final lid in lineIds) {
      final line = allLines[lid];
      if (line == null) {
        errors.add('shot $id: unknown line id "$lid"');
        continue;
      }
      if (scene != null && line['scene_id'] != scene['id']) errors.add('shot $id: line $lid belongs to scene ${line['scene_id']}, not ${scene['id']}');
      if (usedLines.containsKey(lid)) errors.add('line $lid is used in both ${usedLines[lid]} and $id; use each line exactly once');
      usedLines[lid] = id;
      speech += estimateSpeechSeconds(str(line['text']));
    }
    if (!aiVideo && kind == 'video' && !_speakerSafeSizes.contains(shot['shot_size'])) {
      for (final lid in lineIds) {
        final who = str(allLines[lid]?['character_id']);
        if (who.isNotEmpty && who != narrator && chars.contains(who)) {
          errors.add('shot $id: video shot shows $who while they speak line $lid (no lip sync available). '
              'Show the listener or an insert instead, or move line $lid to a "still" shot');
        }
      }
    }
    if (aiVideo) {
      final speakers = lineIds.map((l) => str(allLines[l]?['character_id'])).where((c) => c.isNotEmpty && c != narrator).toSet();
      if (speakers.length > 1) {
        errors.add('shot $id: ${speakers.join(' and ')} both talk in one clip; the video model may lip-sync the wrong face. Give each speaker their own shot');
      }
      for (final sp in speakers) {
        if (!chars.contains(sp)) warnings.add('shot $id: $sp speaks but is not in frame (off-screen voice)');
      }
    }
    final maxForKind = kind == 'video' ? maxVideoS : maxStillS;
    final needed = speech + speechPaddingS;
    if (needed > maxForKind) {
      errors.add('shot $id: its dialogue needs ~${needed.toStringAsFixed(1)}s but a $kind shot can be at most ${maxForKind}s. '
          'Split the lines across two shots (max 1 line in this shot) or use a shorter line');
    }
  }
  for (final lid in allLines.keys) {
    if (!usedLines.containsKey(lid)) errors.add('line $lid is not assigned to any shot; every line must appear in exactly one shot');
  }
  if (aiVideo) {
    final stills = mapsOf(m['shots']).where((s) => s['kind'] != 'video').map((s) => s['id']).toList();
    if (stills.isNotEmpty) errors.add('ai_video series: every shot must be kind "video" (change ${stills.join(', ')})');
  }
  final f = mapOf(series['format']);
  final maxVideo = intOf(f['max_video_shots'], 3);
  if (!aiVideo && videoShots > maxVideo) errors.add('too many video shots ($videoShots); maximum is $maxVideo. Change the rest to kind "still".');
  final target = intOf(f['target_duration_s'], 60);
  if (total < target * 0.85 || total > target * 1.15) {
    errors.add('total duration is ${total.round()}s; it must be between ${(target * 0.85).round()}s and ${(target * 1.15).round()}s');
  }
  return CheckResult(errors, warnings, errors.isEmpty ? m : null);
}

/// Make every shot long enough for its dialogue; split over-long 2-line shots; Flow lengths 4/6/8 in ai_video.
JsonMap fitShotDurations(JsonMap shotList, JsonMap screenplay, JsonMap series) {
  final aiVideo = isAiVideo(series);
  final lines = <String, String>{};
  for (final sc in mapsOf(screenplay['scenes'])) {
    for (final l in mapsOf(sc['lines'])) {
      lines[str(l['id'])] = str(l['text']);
    }
  }
  double speechOf(List<String> ids) => ids.fold(0.0, (sum, id) => sum + (lines.containsKey(id) ? estimateSpeechSeconds(lines[id]!) : 0.0));

  var split = false;
  final expanded = <JsonMap>[];
  for (final shot in mapsOf(shotList['shots'])) {
    final ids = strsOf(shot['line_ids']);
    final max = shot['kind'] == 'video' ? maxVideoS : maxStillS;
    if (ids.length < 2 || speechOf(ids) + speechPaddingS <= max) {
      expanded.add(shot);
      continue;
    }
    split = true;
    expanded.add({...shot, 'line_ids': [ids.first]});
    expanded.add({
      ...shot,
      'id': '${shot['id']}b',
      'kind': aiVideo ? 'video' : 'still',
      'line_ids': ids.sublist(1),
      'transition_in': 'cut',
      'subject_action': '${shot['subject_action']} (continued)',
    });
  }
  final renumbered = split
      ? [for (var i = 0; i < expanded.length; i++) {...expanded[i], 'id': 'SH${(i + 1).toString().padLeft(2, '0')}'}]
      : expanded;
  final shots = renumbered.map((shot) {
    final speech = speechOf(strsOf(shot['line_ids']));
    final max = shot['kind'] == 'video' ? maxVideoS : maxStillS;
    final current = numOf(shot['duration_s']);
    num needed = math.min(max, (speech + speechPaddingS).ceil());
    if (aiVideo && shot['kind'] == 'video') needed = flowClipLength(math.max(needed, current));
    if (needed != current && (needed > current || aiVideo)) return {...shot, 'duration_s': needed};
    return shot;
  }).toList();
  return {...shotList, 'shots': shots};
}
