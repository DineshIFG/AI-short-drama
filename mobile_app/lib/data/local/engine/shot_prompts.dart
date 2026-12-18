// Phone-mode port of src/application/buildPrompts.js (image prompts + Google Flow kits). Keep in sync.
import 'dart:math' as math;

import 'json_util.dart';
import 'validation.dart';

const shotSizeText = {
  'extreme_wide': 'extreme wide establishing shot',
  'wide': 'wide shot',
  'medium': 'medium shot, waist up',
  'medium_close': 'medium close-up, chest up',
  'close_up': 'close-up on the face',
  'extreme_close_up': 'extreme close-up on the eyes or a small detail',
  'over_the_shoulder': 'over-the-shoulder shot, foreground shoulder out of focus',
  'insert': 'insert shot of an object or hands, no faces',
};

const cameraText = {
  'static': 'locked-off static camera',
  'slow_zoom_in': 'slow zoom in',
  'slow_zoom_out': 'slow zoom out',
  'pan_left': 'slow pan left',
  'pan_right': 'slow pan right',
  'tilt_up': 'slow tilt up',
  'tilt_down': 'slow tilt down',
  'push_in': 'smooth dolly push in',
  'handheld': 'subtle handheld movement',
};

const orientationText = {
  '9:16': 'vertical 9:16 portrait composition, subject centered for mobile',
  '16:9': 'horizontal 16:9 widescreen composition',
  '1:1': 'square 1:1 composition',
};

const refViews = {
  'front': 'front view, looking straight at the camera, neutral expression',
  'three_quarter': 'three-quarter view, head turned 45 degrees, relaxed neutral expression',
  'profile': 'side profile view, 90 degrees, neutral expression',
};

const negativePrompt =
    'text, captions, subtitles, watermark, logo, extra fingers, deformed hands, distorted face, duplicate person, blurry, low quality, cartoon';

const flowModels = {
  'veo-3.1-lite': {'label': 'Veo 3.1 Lite', 'credits': 10},
  'omni-flash-1.2': {'label': 'Omni Flash 1.2', 'credits': 50},
};

const _languages = {'en': 'English', 'si': 'Sinhala', 'ta': 'Tamil', 'ar': 'Arabic', 'hi': 'Hindi'};

const retryFactor = 1.5;

String _clean(dynamic s) => str(s).trim().replaceAll(RegExp(r'[.\s]+$'), '');
String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _join(List<String> parts) {
  final kept = parts.map(_clean).where((p) => p.isNotEmpty).toList();
  return '${kept.join('. ')}.';
}

/// Text for speech: drop [audio tags] and *emphasis*, normalise quotes and spaces.
String cleanSpeechText(String text) => text
    .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
    .replaceAll('*', '')
    .replaceAll(RegExp('[\u2018\u2019]'), "'")
    .replaceAll(RegExp('[\u201C\u201D]'), '"')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String buildRefPrompt(JsonMap c, String view, bool hasExistingRef) => [
      'Character reference photo, ${refViews[view]}.',
      'Plain medium-grey studio background, soft even lighting, photorealistic, natural skin texture.',
      '${c['name']}: ${c['visual']}, wearing ${c['wardrobe']}.',
      'Head and shoulders, vertical 9:16, no text.',
      if (hasExistingRef) 'The attached image(s) show ${c['name']}. Keep exactly the same face, hair and clothing.',
    ].join(' ');

String buildShotImagePrompt(JsonMap p, List<String> referenceNames) => [
      if (referenceNames.isNotEmpty)
        'The attached reference images show ${referenceNames.join(' and ')}. Keep their faces, hair and clothing exactly the same as in the references.',
      str(p['image_prompt']),
      'Avoid: ${p['negative_prompt']}.',
    ].join('\n');

/// Copy-paste prompts and the Google Flow kit for every shot.
List<JsonMap> buildShotPrompts({required JsonMap series, required JsonMap screenplay, required JsonMap shotList}) {
  final format = mapOf(series['format']);
  final chars = {for (final c in mapsOf(series['characters'])) str(c['id']): c};
  final locs = {for (final l in mapsOf(series['locations'])) str(l['id']): l};
  final scenes = {for (final s in mapsOf(screenplay['scenes'])) str(s['id']): s};
  final lines = <String, JsonMap>{};
  for (final s in scenes.values) {
    for (final l in mapsOf(s['lines'])) {
      lines[str(l['id'])] = l;
    }
  }
  final shots = mapsOf(shotList['shots']);
  final aspect = str(format['aspect_ratio']).isEmpty ? '9:16' : str(format['aspect_ratio']);
  var clock = 0.0;
  final out = <JsonMap>[];

  for (var index = 0; index < shots.length; index++) {
    final shot = shots[index];
    final scene = scenes[shot['scene_id']];
    final loc = scene == null ? null : locs[scene['location_id']];
    final visible = strsOf(shot['characters']).map((id) => chars[id]).whereType<JsonMap>().toList();
    final isInsert = shot['shot_size'] == 'insert';
    final people = visible.isEmpty
        ? 'no people in frame'
        : visible
            .map((c) => isInsert
                ? "${c['name']}'s hands and sleeves only, ${c['wardrobe']}, face not visible"
                : '${c['name']}: ${_clean(c['visual'])}, wearing ${_clean(c['wardrobe'])}')
            .join('. ');
    final override = str(shot['setting_override']);
    final setting = override.isNotEmpty
        ? 'Setting: ${loc != null ? '${loc['name']}, ' : ''}${_clean(override)}, ${str(scene?['time_of_day'])}'
        : loc != null
            ? 'Setting: ${_clean(loc['visual'])}, ${scene!['time_of_day']}'
            : '';
    final imagePrompt = _join([
      str(series['visual_style']),
      shotSizeText[shot['shot_size']] ?? '',
      'Action: ${shot['subject_action']}',
      people,
      setting,
      'Mood: ${shot['emotion']}',
      orientationText[aspect] ?? '',
      isInsert ? 'cinematic lighting, no faces, no text' : 'cinematic lighting, consistent character appearance, no text',
    ]);

    final dialogueLines = strsOf(shot['line_ids']).map((id) => lines[id]).whereType<JsonMap>().toList();
    final flow = buildFlowKit(
      series: series,
      shot: shot,
      scene: scene,
      loc: loc,
      visible: visible,
      dialogueLines: dialogueLines,
      chars: chars,
      previous: index > 0 ? shots[index - 1] : null,
    );
    if (!isAiVideo(series)) {
      final clipSeconds = shot['kind'] == 'video' ? numOf(shot['duration_s']) : 5;
      flow['prompt'] = _join([
        '${shotSizeText[shot['shot_size']]}, ${cameraText[shot['camera_move']]}, ${clipSeconds.round()} seconds',
        'Action: ${shot['subject_action']}',
        'Natural, subtle realistic motion: breathing, blinking, small head and hand movements, hair and fabric moving',
        'Mood: ${shot['emotion']}',
        visible.isNotEmpty && !isInsert ? 'Keep ${visible.map((c) => c['name']).join(' and ')} identical to the start image' : '',
        dialogueLines.isNotEmpty ? 'Mouths stay closed; nobody talks on camera' : '',
        'no text on screen, no camera cuts',
      ]);
    }

    final dialogue = [
      for (final l in dialogueLines)
        {
          'line_id': l['id'],
          'speaker': l['character_id'] == narrator ? 'Narrator' : str(chars[l['character_id']]?['name'] ?? l['character_id']),
          'character_id': l['character_id'],
          'text': l['text'],
          'emotion': l['emotion'],
        }
    ];

    final start = clock;
    final duration = numOf(shot['duration_s']);
    clock += duration;
    final isEdge = index == 0 || index == shots.length - 1;
    final priority = shot['kind'] == 'video' || isEdge ? 1 : (visible.isNotEmpty && dialogueLines.isEmpty ? 2 : 3);
    out.add({
      'shot_id': shot['id'],
      'scene_id': shot['scene_id'],
      'kind': shot['kind'],
      'animate_priority': priority,
      'start_s': start,
      'duration_s': duration,
      'camera_move': shot['camera_move'],
      'reference_ids': visible.map((c) => c['id']).toList(),
      'image_prompt': imagePrompt,
      'video_prompt': flow['prompt'],
      'negative_prompt': negativePrompt,
      'flow': flow,
      'dialogue': dialogue,
      'sfx': str(shot['sfx']),
    });
  }
  return out;
}

JsonMap buildFlowKit({
  required JsonMap series,
  required JsonMap shot,
  required JsonMap? scene,
  required JsonMap? loc,
  required List<JsonMap> visible,
  required List<JsonMap> dialogueLines,
  required Map<String, JsonMap> chars,
  required JsonMap? previous,
}) {
  final format = mapOf(series['format']);
  final shotChars = strsOf(shot['characters']);
  final isInsert = shot['shot_size'] == 'insert';
  final talking = dialogueLines.any((l) => l['character_id'] != narrator && shotChars.contains(l['character_id']));
  final modelId = talking && format['flow_model'] == 'auto' ? 'omni-flash-1.2' : 'veo-3.1-lite';
  final model = flowModels[modelId]!;
  final speech = dialogueLines.fold<double>(0, (s, l) => s + estimateSpeechSeconds(cleanSpeechText(str(l['text']))));
  final seconds = flowClipLength(math.max(numOf(shot['duration_s']), (speech + 1).ceil()));

  final override = str(shot['setting_override']);
  final setting = override.isNotEmpty
      ? '${loc != null ? '${loc['name']}, ' : ''}${_clean(override)}'
      : loc != null
          ? _clean(loc['visual'])
          : '';
  String voiceOf(JsonMap? c) => _clean(mapOf(c?['voice'])['description']);
  final lang = str(format['language']).isEmpty ? 'en' : str(format['language']);
  final aspect = str(format['aspect_ratio']).isEmpty ? '9:16' : str(format['aspect_ratio']);

  final spoken = dialogueLines.map((l) {
    final text = cleanSpeechText(str(l['text'])).replaceAll('"', "'");
    if (l['character_id'] == narrator) return 'Narrator voice-over (${_clean(l['emotion'])}), off screen: "$text"';
    final c = chars[l['character_id']];
    final how = [_clean(l['emotion']), voiceOf(c)].where((s) => s.isNotEmpty).join(', ');
    return '${c?['name'] ?? l['character_id']} ($how) says: "$text"';
  }).toList();

  final prompt = [
    '${_clean(series['visual_style'])}.',
    '${_cap(shotSizeText[shot['shot_size']] ?? '')}, ${cameraText[shot['camera_move']]}. ${_cap(orientationText[aspect] ?? '')}, one continuous $seconds-second shot.',
    if (setting.isNotEmpty) 'Setting: $setting, ${str(scene?['time_of_day'])}.'.replaceAll(', .', '.'),
    ...visible.map((c) => isInsert
        ? "${c['name']}'s hands only, ${_clean(c['wardrobe'])}, face not visible."
        : '${c['name']}: ${_clean(c['visual'])}, wearing ${_clean(c['wardrobe'])}.'),
    'Action: ${_clean(shot['subject_action'])}. Mood: ${_clean(shot['emotion'])}.',
    ...(spoken.isEmpty ? ['Nobody speaks.'] : spoken),
    if (lang != 'en') 'All dialogue is spoken in ${_languages[lang] ?? lang}.',
    'Sound: ${str(shot['sfx']).isNotEmpty ? _clean(shot['sfx']) : 'natural ambient sound of the place'}. No background music. No subtitles, captions or on-screen text.',
  ].join('\n');

  final speakerIds = <String>{};
  for (final l in dialogueLines) {
    if (l['character_id'] != narrator) speakerIds.add(str(l['character_id']));
  }
  final speakers = [
    for (final id in speakerIds)
      if (chars[id] != null)
        {
          'character_id': id,
          'name': chars[id]!['name'],
          'flow_voice': str(mapOf(chars[id]!['voice'])['flow_voice']),
          'description': voiceOf(chars[id]),
        }
  ];

  bool sameCast(List<String> a, List<String> b) => a.length == b.length && a.every(b.contains);
  final previousId = previous == null ? null : str(previous['id']);
  final continues = previous != null &&
      previous['scene_id'] == shot['scene_id'] &&
      shot['transition_in'] == 'cut' &&
      previous['shot_size'] == shot['shot_size'] &&
      sameCast(strsOf(previous['characters']), shotChars);
  final names = visible.map((c) => c['name']).join(' and ');
  final tips = <String>[
    if (modelId == 'omni-flash-1.2')
      'Use ${model['label']} with Ingredients: add $names\'s reference image(s) and pick the same preset voice for each character every episode.'
    else if (talking)
      'Use ${model['label']} with Frames to Video: the shot image (or ${visible.map((c) => c['name']).join(' / ')}\'s photo) as the first frame. Veo speaks the line itself with lip sync; the voice is described in the prompt so it stays similar.'
    else
      'Use ${model['label']}. If this shot has an image, use Frames to Video with it as the first frame so the characters match.',
    if (continues)
      'This shot continues $previousId: in Flow you can Extend $previousId\'s clip instead of starting a new one (smoother, same credits).',
  ];

  return {
    'model': modelId,
    'model_label': model['label'],
    'credits': model['credits'],
    'seconds': seconds,
    'talking': talking,
    'prompt': prompt,
    'speakers': speakers,
    'tip': tips.join(' '),
    'continues_from': continues ? previousId : null,
  };
}

int flowCreditsEstimate(List<JsonMap> prompts) => prompts.fold<int>(0, (s, p) => s + intOf(mapOf(p['flow'])['credits']));
