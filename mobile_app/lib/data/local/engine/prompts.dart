// Phone-mode port of src/application/writerPrompts.js and generateSeries.js (keep the two in sync).
import 'json_util.dart';
import 'validation.dart';

const systemPrompt = '''You are the head writer and director of a vertical short-video series made with AI images and video.
You write tight, visual, emotional micro-episodes that hold attention from the first second, in the tone and for the audience the series bible describes.
Rules you always follow:
- Reply with ONE valid JSON object only. No markdown, no comments, no text before or after it.
- Use ONLY the character ids and location ids given in the series bible.
- Never include real people, real brands or real companies.
- Prefer showing over telling. Short, natural dialogue. Subtext over exposition.''';

const kokoroFemale = ['af_heart', 'af_bella', 'af_nicole', 'af_sarah', 'af_sky', 'bf_emma', 'bf_isabella'];
const kokoroMale = ['am_adam', 'am_michael', 'am_puck', 'am_eric', 'bm_george', 'bm_lewis'];

JsonMap _bibleForWriter(JsonMap series) => {
      'title': series['title'],
      'genre': series['genre'],
      'tone': series['tone'],
      'audience': series['audience'],
      'format': series['format'],
      'characters': [
        for (final c in mapsOf(series['characters']))
          {'id': c['id'], 'name': c['name'], 'age': c['age'], 'role': c['role'], 'personality': c['personality']}
      ],
      'locations': [
        for (final l in mapsOf(series['locations'])) {'id': l['id'], 'name': l['name'], 'visual': l['visual']}
      ],
      'rules': series['rules'],
    };

String _bible(JsonMap series) => prettyJson.convert(_bibleForWriter(series));

JsonMap _format(JsonMap series) => mapOf(series['format']);

String _dramaStructure(JsonMap series) {
  final f = _format(series);
  final target = intOf(f['target_duration_s'], 60);
  if (target < 90 || f['ending'] == 'lesson') return '';
  final min = (target / 60).toStringAsFixed(target % 60 == 0 ? 0 : 1);
  return '''
- This is a $min-minute drama. Viewers stay only if every 20-30 seconds something changes. Build it like this:
  1. Hook (first 3 s): a shocking image or line that raises a question.
  2. Setup: who wants what, and what they will lose (stakes) - fast, no slow introductions.
  3. Escalation: at least two reversals (a secret, a lie exposed, a betrayal, a deadline).
  4. Midpoint twist around the middle that changes what the viewer believed.
  5. Darkest moment: the main character is cornered.
  6. Ending: a SHOCKING reveal or cliffhanger that recontextualises the whole episode and makes the viewer
     desperate for the next part. Plant a small clue for it early in the episode.
- Use 5 to 9 scenes. Keep the cast to the characters in the bible.''';
}

String outlinePrompt({required JsonMap series, required String premise, required List<JsonMap> previousEpisodes}) {
  final f = _format(series);
  final target = intOf(f['target_duration_s'], 60);
  final maxScenes = (target / 12).ceil() < 2 ? 2 : (target / 12).ceil();
  final lesson = f['ending'] == 'lesson';
  final recent = previousEpisodes.length > 5 ? previousEpisodes.sublist(previousEpisodes.length - 5) : previousEpisodes;
  final previous = recent.isEmpty
      ? 'None - this is the first episode.'
      : recent.map((e) => 'Episode ${e['number']} "${e['title']}": ${e['logline']} | Ended on: ${e['cliffhanger']}').join('\n');
  final ending = lesson
      ? '''- "cliffhanger": here it means the ENDING: a warm, simple closing line that states the lesson in words a young child understands
  (e.g. "Sharing makes everyone happy!"). Happy ending, nothing scary, no open threat.
- Audience: ${str(series['audience']).isEmpty ? 'young children' : series['audience']}. Very simple words, short sentences, friendly emotions, repetition is good.'''
      : '- "cliffhanger": the final line or image. It must make viewers want the next episode.';
  final drama = _dramaStructure(series);
  return '''SERIES BIBLE:
${_bible(series)}

PREVIOUS EPISODES (${lesson ? 'each episode is a standalone story; keep the characters consistent and do not repeat a lesson' : 'stay consistent, continue from the last cliffhanger if it fits the premise'}):
$previous

EPISODE PREMISE:
$premise

TASK: Write the episode outline for a $target-second vertical episode.
- 2 to $maxScenes scenes. Each scene must turn the emotion (something changes).
- "hook": what the viewer sees/hears in the first 3 seconds. It must create a question.$drama
$ending
- At most 3 characters per scene.

Return JSON exactly in this shape:
{
  "title": "short episode title",
  "logline": "one sentence summary",
  "hook": "...",
  "beats": [
    { "scene_id": "S1", "location_id": "<location id>", "characters": ["<character id>"], "summary": "what happens", "emotional_turn": "from X to Y" }
  ],
  "cliffhanger": "..."
}''';
}

String screenplayPrompt({required JsonMap series, required JsonMap outline}) {
  final target = intOf(_format(series)['target_duration_s'], 60);
  final maxWords = (target * 0.75 * 2.5 * 0.85).floor();
  final delivery = isAiVideo(series)
      ? '''- Do NOT put [tags] or stage directions inside "text": the AI video model speaks the text exactly as written.
  Put the delivery (whispering, shouting, crying...) in "emotion".
- Every line is spoken ON CAMERA by a visible character (real lip sync), so write lines an actor can say in one breath.
  Use "$narrator" only for a rare voice-over.'''
      : '- You may add ElevenLabs v3 audio tags inside "text" for delivery, e.g. [whispers], [sighs], [laughs], [angry], [pause].';
  return '''SERIES BIBLE:
${_bible(series)}

APPROVED OUTLINE:
${prettyJson.convert(outline)}

TASK: Write the screenplay for this $target-second episode, scene by scene, following the outline.
- Total dialogue across ALL scenes: at most $maxWords words. Silence and reactions are powerful.
- Lines are short (max 15 words). Each line sounds like a real person, not exposition.
- "character_id" is one of the character ids, or "$narrator" for a voice-over (use sparingly).
$delivery
- Line ids run L1, L2, L3... across the whole episode. Scene ids match the outline (S1, S2...).
- "description" describes what we SEE in the scene (for the director), in one or two sentences.

Return JSON exactly in this shape:
{
  "title": "...",
  "scenes": [
    {
      "id": "S1",
      "location_id": "<location id>",
      "time_of_day": "day | evening | night | dawn",
      "description": "...",
      "lines": [ { "id": "L1", "character_id": "<character id>", "text": "...", "emotion": "..." } ]
    }
  ]
}''';
}

String _productionRules(JsonMap series) {
  final f = _format(series);
  final target = intOf(f['target_duration_s'], 60);
  final lo = (target * 0.9).round();
  final hi = (target * 1.1).round();
  if (isAiVideo(series)) {
    return '''Production: EVERY shot is a real AI video clip made in Google Flow (Veo 3.1 / Omni Flash) WITH its sound.
The video model generates the dialogue audio and moves the lips (real lip sync).
- Every shot has kind "video". duration_s is 4, 6 or 8 (the clip lengths Flow makes).
- Total of all duration_s must be between $lo and $hi seconds.
- Every dialogue line id must appear in exactly ONE shot. Prefer ONE line per shot, spoken by a character who is
  VISIBLE in that shot (list them in "characters"). Use medium, medium_close, close_up or over_the_shoulder framing
  for talking shots so the lip sync shows.
- Never two different characters talking in the same shot: the model may give the line to the wrong mouth.
- A talking shot needs about 2.5 words per second plus 1 second: a 12-word line needs a 6 s clip.
- Each clip is generated on its own: "subject_action" must say exactly what moves (walks in, turns, grabs the phone,
  tears up...). Real movement makes AI video look alive; avoid people just standing still.
- Mix in silent shots (reactions, establishing shots, physical action) between talking shots for rhythm.''';
  }
  return '''Production constraints (this is a low-cost pipeline):
- kind "still" = one AI image animated with a camera move. Duration 2-7 seconds. Most shots are stills.
- kind "video" = a real AI video clip. Duration 4-8 seconds. At most ${intOf(f['max_video_shots'], 3)} video shots in the whole episode.
  Use video only for the hook, physical action, or the emotional peak.
- Total of all duration_s must be between $lo and $hi seconds.
- Every dialogue line id must appear in exactly ONE shot. Max 2 lines per shot.
- Give a talking shot enough time: about 2.5 words per second, plus 0.5s.
- There is NO lip sync. A "video" shot must NEVER show the face of the character who is speaking in that shot.
  While a line plays in a video shot, show the LISTENER's reaction, an insert (hands, screens, objects) or a wide shot,
  and leave the speaker out of "characters". Speaking faces are allowed only in "still" shots.
- Prefer reactions, over_the_shoulder, inserts and wide shots while dialogue plays; it looks more cinematic too.''';
}

String shotlistPrompt({required JsonMap series, required JsonMap screenplay}) {
  final f = _format(series);
  final target = intOf(f['target_duration_s'], 60);
  final ai = isAiVideo(series);
  return '''SERIES BIBLE (characters and locations):
${_bible(series)}

SCREENPLAY:
${prettyJson.convert(screenplay)}

TASK: You are the director. Break the screenplay into a shot list for a $target-second vertical (${f['aspect_ratio'] ?? '9:16'}) episode.
${_productionRules(series)}
- insert shots show hands or objects only, never faces.
- Shot 1 is the hook. The last shot delivers the ending ("cliffhanger" field: a cliffhanger, or the lesson line for kids series).
- "characters" lists only who is VISIBLE in the frame.
- The location's standard look (from the bible) is added automatically. If the story changes how the location looks
  in this shot (lights off, smoke, broken glass, rain, a door now open), write the FULL new look of the place in
  "setting_override" (it replaces the standard description), e.g.
  "narrow server room, every rack completely dark and powered off, only a phone flashlight". Otherwise use "".
  Keep every later shot in that scene consistent with the override.
- "subject_action" describes exactly what is visible: pose, action, props, framing. One or two sentences. Do not describe the characters' looks (that is added automatically).
- shot_size is one of: ${shotSizes.join(', ')}
- camera_move is one of: ${cameraMoves.join(', ')}
- Shot ids: SH01, SH02, ...

Return JSON exactly in this shape:
{
  "shots": [
    {
      "id": "SH01",
      "scene_id": "S1",
      "kind": "${ai ? 'video' : 'still | video'}",
      "duration_s": ${ai ? 6 : 4},
      "shot_size": "close_up",
      "camera_move": "slow_zoom_in",
      "characters": ["<character id>"],
      "subject_action": "...",
      "emotion": "...",
      "line_ids": ["L1"],
      "sfx": "short sound effect description or empty string",
      "setting_override": "",
      "transition_in": "cut | fade | dissolve"
    }
  ]
}''';
}

String repairPrompt(List<String> errors) => '''Your JSON has these problems:
${errors.map((e) => '- $e').join('\n')}

Fix ALL of them and return the complete corrected JSON object only.''';

String seriesPrompt({
  required String idea,
  required String production,
  required int targetSeconds,
  required String language,
  required String ending,
  required String audience,
}) =>
    '''TASK: Create the SERIES BIBLE for a new vertical short-video series from this idea:
"$idea"

Requirements:
- Production mode: "$production" (${production == 'ai_video' ? 'every shot is a real AI video clip with spoken dialogue and lip sync' : 'AI images with camera motion and voice-over'}).
- Episode length: $targetSeconds seconds. Dialogue language code: "$language". Ending style: "$ending".
${audience.isEmpty ? '' : '- Audience: $audience.'}
- 2 to 4 characters, 2 to 5 locations. Ids are short lowercase slugs (letters, digits, "-" or "_").
- "visual" is the character passport used in EVERY image and video prompt: age, ethnicity, face, hair, one distinctive detail.
  Be concrete and visual, 15-30 words. No celebrity look-alikes.
- "wardrobe" is one fixed outfit so the character looks the same in every episode.
- "voice.description" describes how the character sounds (e.g. "warm, low, slightly husky female voice").
- "voice.kokoro_voice" is one of: female ${kokoroFemale.join(', ')}; male ${kokoroMale.join(', ')}. Give each character a different one.
- "visual_style" is one line describing the look of the whole series (photoreal or animation style, lighting, lens, palette).
- "locations[].visual" describes the place visually in 10-25 words.
- "rules": 2-4 short rules that keep the series safe and consistent.

Return JSON exactly in this shape:
{
  "id": "short-slug",
  "title": "Series title",
  "genre": "...",
  "tone": "...",
  "audience": "...",
  "format": { "aspect_ratio": "9:16", "target_duration_s": $targetSeconds, "max_video_shots": 3, "language": "$language", "ending": "$ending", "production": "$production" },
  "visual_style": "...",
  "characters": [
    { "id": "...", "name": "...", "age": 30, "role": "...", "visual": "...", "wardrobe": "...", "personality": "...",
      "voice": { "kokoro_voice": "af_heart", "description": "..." } }
  ],
  "locations": [ { "id": "...", "name": "...", "visual": "..." } ],
  "rules": ["..."],
  "narrator_voice": "am_michael"
}''';

/// One idea for the next episode, written as the premise the user would type.
String episodeIdeaPrompt({required JsonMap series, required List<JsonMap> previousEpisodes}) {
  final f = _format(series);
  final lesson = f['ending'] == 'lesson';
  final recent = previousEpisodes.length > 8 ? previousEpisodes.sublist(previousEpisodes.length - 8) : previousEpisodes;
  final previous = recent.isEmpty
      ? 'None - this will be the first episode.'
      : recent.map((e) => 'Episode ${e['number']} "${e['title']}": ${e['logline']} | Ended on: ${e['cliffhanger']}').join('\n');
  return '''SERIES BIBLE:
${_bible(series)}

EPISODES SO FAR:
$previous

Invent the premise of the NEXT episode (${intOf(f['target_duration_s'], 60)} seconds).
- ${recent.isEmpty ? 'Introduce the main characters and the world with a strong first hook.' : 'Continue directly from how the last episode ended; do not repeat a plot that was already used.'}
- Use the existing characters by name. One clear goal, one problem, one turn.
- ${lesson ? 'Kids story: gentle conflict, a simple lesson (sharing, kindness, honesty, trying again...) and a happy ending.' : 'End on a moment that makes viewers need the next episode.'}
- 3 to 6 sentences, plain words, written as instructions to a screenwriter (what happens, in order, and how it ends).

Reply with JSON only: {"premise": "..."}''';
}
