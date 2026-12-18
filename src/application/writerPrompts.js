import { SHOT_SIZES, CAMERA_MOVES } from '../domain/schemas.js';
import { NARRATOR, isAiVideo } from '../domain/validators.js';

export const SYSTEM_PROMPT = `You are the head writer and director of a vertical short-video series made with AI images and video.
You write tight, visual, emotional micro-episodes that hold attention from the first second, in the tone and for the audience the series bible describes.
Rules you always follow:
- Reply with ONE valid JSON object only. No markdown, no comments, no text before or after it.
- Use ONLY the character ids and location ids given in the series bible.
- Never include real people, real brands or real companies.
- Prefer showing over telling. Short, natural dialogue. Subtext over exposition.`;

/** Bible without voice ids (the writer does not need them). */
function bibleForWriter(series) {
  return {
    title: series.title,
    genre: series.genre,
    tone: series.tone,
    audience: series.audience,
    format: series.format,
    characters: series.characters.map(({ id, name, age, role, personality }) => ({ id, name, age, role, personality })),
    locations: series.locations.map(({ id, name, visual }) => ({ id, name, visual })),
    rules: series.rules,
  };
}

/** Long episodes (90 s+) need a real dramatic arc to keep people watching to the end. */
function dramaStructure(series) {
  const target = series.format.target_duration_s;
  if (target < 90 || series.format.ending === 'lesson') return '';
  const min = (target / 60).toFixed(target % 60 ? 1 : 0);
  return `- This is a ${min}-minute drama. Viewers stay only if every 20-30 seconds something changes. Build it like this:
  1. Hook (first 3 s): a shocking image or line that raises a question.
  2. Setup: who wants what, and what they will lose (stakes) - fast, no slow introductions.
  3. Escalation: at least two reversals (a secret, a lie exposed, a betrayal, a deadline).
  4. Midpoint twist around the middle that changes what the viewer believed.
  5. Darkest moment: the main character is cornered.
  6. Ending: a SHOCKING reveal or cliffhanger that recontextualises the whole episode and makes the viewer
     desperate for the next part. Plant a small clue for it early in the episode.
- Use 5 to 9 scenes. Keep the cast to the characters in the bible.`;
}

export function outlinePrompt({ series, premise, previousEpisodes }) {
  const target = series.format.target_duration_s;
  const maxScenes = Math.max(2, Math.ceil(target / 12));
  const previous = previousEpisodes.length
    ? previousEpisodes
        .slice(-5)
        .map((e) => `Episode ${e.number} "${e.title}": ${e.logline} | Ended on: ${e.cliffhanger}`)
        .join('\n')
    : 'None - this is the first episode.';

  return `SERIES BIBLE:
${JSON.stringify(bibleForWriter(series), null, 2)}

PREVIOUS EPISODES (${series.format.ending === 'lesson' ? 'each episode is a standalone story; keep the characters consistent and do not repeat a lesson' : 'stay consistent, continue from the last cliffhanger if it fits the premise'}):
${previous}

EPISODE PREMISE:
${premise}

TASK: Write the episode outline for a ${target}-second vertical episode.
- 2 to ${maxScenes} scenes. Each scene must turn the emotion (something changes).
- "hook": what the viewer sees/hears in the first 3 seconds. It must create a question.
${dramaStructure(series)}
${
    series.format.ending === 'lesson'
      ? `- "cliffhanger": here it means the ENDING: a warm, simple closing line that states the lesson in words a young child understands
  (e.g. "Sharing makes everyone happy!"). Happy ending, nothing scary, no open threat.
- Audience: ${series.audience || 'young children'}. Very simple words, short sentences, friendly emotions, repetition is good.`
      : `- "cliffhanger": the final line or image. It must make viewers want the next episode.`
  }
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
}`;
}

export function screenplayPrompt({ series, outline }) {
  const target = series.format.target_duration_s;
  const maxWords = Math.floor(target * 0.75 * 2.5 * 0.85);
  return `SERIES BIBLE:
${JSON.stringify(bibleForWriter(series), null, 2)}

APPROVED OUTLINE:
${JSON.stringify(outline, null, 2)}

TASK: Write the screenplay for this ${target}-second episode, scene by scene, following the outline.
- Total dialogue across ALL scenes: at most ${maxWords} words. Silence and reactions are powerful.
- Lines are short (max 15 words). Each line sounds like a real person, not exposition.
- "character_id" is one of the character ids, or "${NARRATOR}" for a voice-over (use sparingly).
${
    isAiVideo(series)
      ? `- Do NOT put [tags] or stage directions inside "text": the AI video model speaks the text exactly as written.
  Put the delivery (whispering, shouting, crying...) in "emotion".
- Every line is spoken ON CAMERA by a visible character (real lip sync), so write lines an actor can say in one breath.
  Use "${NARRATOR}" only for a rare voice-over.`
      : `- You may add ElevenLabs v3 audio tags inside "text" for delivery, e.g. [whispers], [sighs], [laughs], [angry], [pause].`
  }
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
}`;
}

function productionRules(series) {
  const { target_duration_s: target, max_video_shots: maxVideo } = series.format;
  if (isAiVideo(series)) {
    return `Production: EVERY shot is a real AI video clip made in Google Flow (Veo 3.1 / Omni Flash) WITH its sound.
The video model generates the dialogue audio and moves the lips (real lip sync).
- Every shot has kind "video". duration_s is 4, 6 or 8 (the clip lengths Flow makes).
- Total of all duration_s must be between ${Math.round(target * 0.9)} and ${Math.round(target * 1.1)} seconds.
- Every dialogue line id must appear in exactly ONE shot. Prefer ONE line per shot, spoken by a character who is
  VISIBLE in that shot (list them in "characters"). Use medium, medium_close, close_up or over_the_shoulder framing
  for talking shots so the lip sync shows.
- Never two different characters talking in the same shot: the model may give the line to the wrong mouth.
- A talking shot needs about 2.5 words per second plus 1 second: a 12-word line needs a 6 s clip.
- Each clip is generated on its own: "subject_action" must say exactly what moves (walks in, turns, grabs the phone,
  tears up...). Real movement makes AI video look alive; avoid people just standing still.
- Mix in silent shots (reactions, establishing shots, physical action) between talking shots for rhythm.`;
  }
  return `Production constraints (this is a low-cost pipeline):
- kind "still" = one AI image animated with a camera move. Duration 2-7 seconds. Most shots are stills.
- kind "video" = a real AI video clip. Duration 4-8 seconds. At most ${maxVideo} video shots in the whole episode.
  Use video only for the hook, physical action, or the emotional peak.
- Total of all duration_s must be between ${Math.round(target * 0.9)} and ${Math.round(target * 1.1)} seconds.
- Every dialogue line id must appear in exactly ONE shot. Max 2 lines per shot.
- Give a talking shot enough time: about 2.5 words per second, plus 0.5s.
- There is NO lip sync. A "video" shot must NEVER show the face of the character who is speaking in that shot.
  While a line plays in a video shot, show the LISTENER's reaction, an insert (hands, screens, objects) or a wide shot,
  and leave the speaker out of "characters". Speaking faces are allowed only in "still" shots.
- Prefer reactions, over_the_shoulder, inserts and wide shots while dialogue plays; it looks more cinematic too.`;
}

export function shotlistPrompt({ series, screenplay }) {
  const { target_duration_s: target } = series.format;
  return `SERIES BIBLE (characters and locations):
${JSON.stringify(bibleForWriter(series), null, 2)}

SCREENPLAY:
${JSON.stringify(screenplay, null, 2)}

TASK: You are the director. Break the screenplay into a shot list for a ${target}-second vertical (${series.format.aspect_ratio}) episode.
${productionRules(series)}
- insert shots show hands or objects only, never faces.
- Shot 1 is the hook. The last shot delivers the ending ("cliffhanger" field: a cliffhanger, or the lesson line for kids series).
- "characters" lists only who is VISIBLE in the frame.
- The location's standard look (from the bible) is added automatically. If the story changes how the location looks
  in this shot (lights off, smoke, broken glass, rain, a door now open), write the FULL new look of the place in
  "setting_override" (it replaces the standard description), e.g.
  "narrow server room, every rack completely dark and powered off, only a phone flashlight". Otherwise use "".
  Keep every later shot in that scene consistent with the override.
- "subject_action" describes exactly what is visible: pose, action, props, framing. One or two sentences. Do not describe the characters' looks (that is added automatically).
- shot_size is one of: ${SHOT_SIZES.join(', ')}
- camera_move is one of: ${CAMERA_MOVES.join(', ')}
- Shot ids: SH01, SH02, ...

Return JSON exactly in this shape:
{
  "shots": [
    {
      "id": "SH01",
      "scene_id": "S1",
      "kind": "${isAiVideo(series) ? 'video' : 'still | video'}",
      "duration_s": ${isAiVideo(series) ? 6 : 4},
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
}`;
}

export function repairPrompt(errors) {
  return `Your JSON has these problems:
${errors.map((e) => `- ${e}`).join('\n')}

Fix ALL of them and return the complete corrected JSON object only.`;
}
