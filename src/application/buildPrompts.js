import { estimateSpeechSeconds, NARRATOR, isAiVideo, flowClipLength } from '../domain/validators.js';
import { cleanSpeechText } from './generateVoices.js';

/** Google Flow models and their credit cost per clip (Google AI Pro / Plus prices, Dec 2026). */
export const FLOW_MODELS = {
  'veo-3.1-lite': { label: 'Veo 3.1 Lite', credits: 10, lengths: [4, 6, 8] },
  'omni-flash-1.2': { label: 'Omni Flash 1.2', credits: 50, lengths: [4, 6, 8, 10] },
};

const LANGUAGES = { en: 'English', si: 'Sinhala', ta: 'Tamil', ar: 'Arabic', hi: 'Hindi' };

const SHOT_SIZE_TEXT = {
  extreme_wide: 'extreme wide establishing shot',
  wide: 'wide shot',
  medium: 'medium shot, waist up',
  medium_close: 'medium close-up, chest up',
  close_up: 'close-up on the face',
  extreme_close_up: 'extreme close-up on the eyes or a small detail',
  over_the_shoulder: 'over-the-shoulder shot, foreground shoulder out of focus',
  insert: 'insert shot of an object or hands, no faces',
};

const CAMERA_TEXT = {
  static: 'locked-off static camera',
  slow_zoom_in: 'slow zoom in',
  slow_zoom_out: 'slow zoom out',
  pan_left: 'slow pan left',
  pan_right: 'slow pan right',
  tilt_up: 'slow tilt up',
  tilt_down: 'slow tilt down',
  push_in: 'smooth dolly push in',
  handheld: 'subtle handheld movement',
};

const ORIENTATION = {
  '9:16': 'vertical 9:16 portrait composition, subject centered for mobile',
  '16:9': 'horizontal 16:9 widescreen composition',
  '1:1': 'square 1:1 composition',
};

/** Remove trailing punctuation/space so joined sentences never get "..". */
const clean = (s) => String(s ?? '').trim().replace(/[.\s]+$/, '');

const cap = (s) => (s ? s[0].toUpperCase() + s.slice(1) : s);

const joinSentences = (parts) => parts.map(clean).filter(Boolean).join('. ') + '.';

export const NEGATIVE_PROMPT =
  'text, captions, subtitles, watermark, logo, extra fingers, deformed hands, distorted face, duplicate person, blurry, low quality, cartoon';

/**
 * Build copy-paste-ready image / video prompts for every shot.
 * Character looks are injected from the bible (the "character passport"),
 * so every shot describes each person with exactly the same words.
 */
export function buildShotPrompts({ series, screenplay, shotList }) {
  const chars = new Map(series.characters.map((c) => [c.id, c]));
  const locs = new Map(series.locations.map((l) => [l.id, l]));
  const scenes = new Map(screenplay.scenes.map((s) => [s.id, s]));
  const lines = new Map();
  for (const s of screenplay.scenes) for (const l of s.lines) lines.set(l.id, l);

  let clock = 0;
  return shotList.shots.map((shot, index) => {
    const scene = scenes.get(shot.scene_id);
    const loc = scene ? locs.get(scene.location_id) : null;
    const visible = shot.characters.map((id) => chars.get(id)).filter(Boolean);

    // Insert shots show hands/objects only: describe clothing and accessories, never the face,
    // otherwise image models tend to add a face to the frame.
    const isInsert = shot.shot_size === 'insert';
    const people = visible.length
      ? visible
          .map((c) =>
            isInsert ? `${c.name}'s hands and sleeves only, ${c.wardrobe}, face not visible` : `${c.name}: ${clean(c.visual)}, wearing ${clean(c.wardrobe)}`
          )
          .join('. ')
      : 'no people in frame';

    // Image models weight early text more and ignore "override" instructions, so:
    //  - the action comes before the setting
    //  - a shot-level setting_override REPLACES the bible's location text (no conflicting words at all)
    const setting = shot.setting_override
      ? `Setting: ${loc ? `${loc.name}, ` : ''}${clean(shot.setting_override)}, ${scene?.time_of_day ?? ''}`
      : loc
        ? `Setting: ${clean(loc.visual)}, ${scene.time_of_day}`
        : '';
    const imagePrompt = joinSentences([
      series.visual_style,
      SHOT_SIZE_TEXT[shot.shot_size],
      `Action: ${shot.subject_action}`,
      people,
      setting,
      `Mood: ${shot.emotion}`,
      ORIENTATION[series.format.aspect_ratio],
      isInsert ? 'cinematic lighting, no faces, no text' : 'cinematic lighting, consistent character appearance, no text',
    ]);

    const dialogueLines = shot.line_ids.map((id) => lines.get(id)).filter(Boolean);
    const flow = buildFlowKit({ series, shot, scene, loc, visible, dialogueLines, chars, previous: shotList.shots[index - 1] });

    // Every shot gets a video prompt: any still can be animated in an image-to-video tool
    // (Kling, Flow/Veo, Dreamina...). Free tools make 5 s clips, so stills ask for 5 s.
    const clipSeconds = shot.kind === 'video' ? shot.duration_s : 5;
    const videoPrompt = joinSentences([
      `${SHOT_SIZE_TEXT[shot.shot_size]}, ${CAMERA_TEXT[shot.camera_move]}, ${clipSeconds} seconds`,
      `Action: ${shot.subject_action}`,
      'Natural, subtle realistic motion: breathing, blinking, small head and hand movements, hair and fabric moving',
      `Mood: ${shot.emotion}`,
      visible.length && !isInsert ? `Keep ${visible.map((c) => c.name).join(' and ')} identical to the start image` : '',
      shot.line_ids.length ? 'Mouths stay closed; nobody talks on camera' : '',
      'no text on screen, no camera cuts',
    ]);

    if (!isAiVideo(series)) flow.prompt = videoPrompt; // stills mode: animate the still, mouths closed

    const dialogue = dialogueLines.map((l) => ({
        line_id: l.id,
        speaker: l.character_id === NARRATOR ? 'Narrator' : chars.get(l.character_id)?.name ?? l.character_id,
        character_id: l.character_id,
        voice_id: chars.get(l.character_id)?.voice?.elevenlabs_voice_id || '',
        text: l.text,
        emotion: l.emotion,
        est_seconds: Number(estimateSpeechSeconds(l.text).toFixed(1)),
      }));

    const start = clock;
    clock += shot.duration_s;
    const isEdge = index === 0 || index === shotList.shots.length - 1;
    const animatePriority = shot.kind === 'video' || isEdge ? 1 : visible.length && !shot.line_ids.length ? 2 : 3;

    return {
      shot_id: shot.id,
      scene_id: shot.scene_id,
      kind: shot.kind,
      animate_priority: animatePriority,
      start_s: start,
      duration_s: shot.duration_s,
      camera_move: shot.camera_move,
      transition_in: shot.transition_in,
      reference_images: visible.map((c) => `refs/${c.id}/`),
      image_prompt: imagePrompt,
      video_prompt: flow.prompt,
      flow,
      negative_prompt: NEGATIVE_PROMPT,
      dialogue,
      sfx: shot.sfx || '',
      files: {
        image: `shots/${shot.id}.png`,
        video: `shots/${shot.id}.mp4`,
      },
    };
  });
}

/**
 * Copy-paste kit for Google Flow: one prompt that carries the scene, the characters' looks,
 * the action and the exact dialogue (Veo / Omni speak it with lip sync), plus model + credits.
 */
export function buildFlowKit({ series, shot, scene, loc, visible, dialogueLines, chars, previous }) {
  const isInsert = shot.shot_size === 'insert';
  const talking = dialogueLines.some((l) => l.character_id !== NARRATOR && shot.characters.includes(l.character_id));
  const modelId = talking && series.format.flow_model === 'auto' ? 'omni-flash-1.2' : 'veo-3.1-lite';
  const model = FLOW_MODELS[modelId];
  const speech = dialogueLines.reduce((s, l) => s + estimateSpeechSeconds(cleanSpeechText(l.text)), 0);
  const seconds = flowClipLength(Math.max(shot.duration_s, Math.ceil(speech + 1)));

  const setting = shot.setting_override
    ? `${loc ? `${loc.name}, ` : ''}${clean(shot.setting_override)}`
    : loc
      ? clean(loc.visual)
      : '';
  const voiceOf = (c) => clean(c?.voice?.description || '');
  const lang = series.format.language || 'en';
  const spoken = dialogueLines.map((l) => {
    const text = cleanSpeechText(l.text).replace(/"/g, "'");
    if (l.character_id === NARRATOR) return `Narrator voice-over (${clean(l.emotion)}), off screen: "${text}"`;
    const c = chars.get(l.character_id);
    const how = [clean(l.emotion), voiceOf(c)].filter(Boolean).join(', ');
    return `${c?.name ?? l.character_id} (${how}) says: "${text}"`;
  });

  const prompt = [
    `${clean(series.visual_style)}.`,
    `${cap(SHOT_SIZE_TEXT[shot.shot_size])}, ${CAMERA_TEXT[shot.camera_move]}. ${cap(ORIENTATION[series.format.aspect_ratio])}, one continuous ${seconds}-second shot.`,
    setting ? `Setting: ${setting}, ${scene?.time_of_day ?? ''}.`.replace(', .', '.') : '',
    ...visible.map((c) =>
      isInsert ? `${c.name}'s hands only, ${clean(c.wardrobe)}, face not visible.` : `${c.name}: ${clean(c.visual)}, wearing ${clean(c.wardrobe)}.`
    ),
    `Action: ${clean(shot.subject_action)}. Mood: ${clean(shot.emotion)}.`,
    ...(spoken.length ? spoken : ['Nobody speaks.']),
    lang !== 'en' ? `All dialogue is spoken in ${LANGUAGES[lang] || lang}.` : '',
    `Sound: ${shot.sfx ? clean(shot.sfx) : 'natural ambient sound of the place'}. No background music. No subtitles, captions or on-screen text.`,
  ]
    .filter(Boolean)
    .join('\n');

  const speakers = [...new Set(dialogueLines.map((l) => l.character_id).filter((id) => id !== NARRATOR))]
    .map((id) => chars.get(id))
    .filter(Boolean)
    .map((c) => ({ character_id: c.id, name: c.name, flow_voice: c.voice?.flow_voice || '', description: voiceOf(c) }));

  const sameCast = (a, b) => a.length === b.length && a.every((c) => b.includes(c));
  const continues =
    previous && previous.scene_id === shot.scene_id && shot.transition_in === 'cut' && previous.shot_size === shot.shot_size && sameCast(previous.characters, shot.characters);
  const tips = [];
  if (modelId === 'omni-flash-1.2') {
    tips.push(`Use ${model.label} with Ingredients: add ${visible.map((c) => c.name).join(' and ')}'s reference image(s) and pick the same preset voice for each character every episode.`);
  } else if (talking) {
    tips.push(`Use ${model.label} with Frames to Video: the shot image (or ${visible.map((c) => c.name).join(' / ')}'s photo) as the first frame. Veo speaks the line itself with lip sync; the voice is described in the prompt so it stays similar.`);
  } else {
    tips.push(`Use ${model.label}. If this shot has an image, use Frames to Video with it as the first frame so the characters match.`);
  }
  if (continues) tips.push(`This shot continues ${previous.id}: in Flow you can Extend ${previous.id}'s clip instead of starting a new one (smoother, same credits).`);

  return { model: modelId, model_label: model.label, credits: model.credits, seconds, talking, prompt, speakers, tip: tips.join(' '), continues_from: continues ? previous.id : null };
}

/** Flow credits an episode needs (every shot one clip). */
export function flowCreditsEstimate(prompts) {
  return prompts.reduce((sum, p) => sum + (p.flow?.credits ?? 0), 0);
}

/** About 1 in 2 clips needs a second try: plan with 1.5x. */
export const RETRY_FACTOR = 1.5;

export function renderPromptsMarkdown({ series, outline, prompts }) {
  const out = [];
  out.push(`# ${outline.title} - shot prompts`, '');
  out.push(`Series: ${series.title} | Format: ${series.format.aspect_ratio}, ${series.format.target_duration_s}s`, '');
  out.push('Save each image as the file name shown. Put 3-5 reference images per character in `refs/<character_id>/`.', '');
  for (const p of prompts) {
    out.push(`## ${p.shot_id} - ${p.kind.toUpperCase()} - ${p.duration_s}s (at ${p.start_s}s)`, '');
    out.push(`Camera: ${p.camera_move} | Transition: ${p.transition_in}`, '');
    if (p.reference_images.length) out.push(`References: ${p.reference_images.join(', ')}`, '');
    out.push('**Image prompt**', '', '```', p.image_prompt, '```', '');
    out.push(`**Video prompt** - Google Flow: ${p.flow.model_label}, ${p.flow.seconds}s, ${p.flow.credits} credits (priority ${p.animate_priority})`, '', '```', p.video_prompt, '```', '');
    if (p.dialogue.length) {
      out.push('**Dialogue**', '');
      for (const d of p.dialogue) out.push(`- ${d.speaker} (${d.emotion}, ~${d.est_seconds}s): ${d.text}`);
      out.push('');
    }
    if (p.sfx) out.push(`SFX: ${p.sfx}`, '');
    out.push(`Save as: \`${p.files.image}\` (and \`${p.files.video}\` if animated)`, '');
  }
  out.push('---', '', `Negative prompt (all shots): ${NEGATIVE_PROMPT}`, '');
  return out.join('\n');
}

export function renderScreenplayMarkdown({ series, outline, screenplay }) {
  const chars = new Map(series.characters.map((c) => [c.id, c]));
  const locs = new Map(series.locations.map((l) => [l.id, l]));
  const out = [`# ${screenplay.title}`, '', `**Logline:** ${outline.logline}`, '', `**Hook:** ${outline.hook}`, ''];
  for (const s of screenplay.scenes) {
    out.push(`## ${s.id} - ${(locs.get(s.location_id)?.name ?? s.location_id).toUpperCase()} - ${s.time_of_day.toUpperCase()}`, '');
    out.push(`_${s.description}_`, '');
    for (const l of s.lines) {
      const who = l.character_id === NARRATOR ? 'NARRATOR (V.O.)' : (chars.get(l.character_id)?.name ?? l.character_id).toUpperCase();
      out.push(`**${who}** _(${l.emotion})_  `, `${l.text}`, '');
    }
  }
  out.push(`**Cliffhanger:** ${outline.cliffhanger}`, '');
  return out.join('\n');
}
