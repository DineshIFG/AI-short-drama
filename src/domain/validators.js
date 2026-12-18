/**
 * Cross-reference checks that a JSON schema cannot express.
 * Each validator returns { errors: string[], warnings: string[] }.
 * Errors are sent back to the LLM for repair; warnings are only logged.
 */

export const NARRATOR = 'narrator';

const WORDS_PER_SECOND = 2.5;

export const MAX_STILL_S = 7;
export const MAX_VIDEO_S = 8;
const SPEECH_PADDING_S = 0.5;

/** Clip lengths Google Flow / Veo 3.1 Lite can make. */
export const FLOW_CLIP_LENGTHS = [4, 6, 8];

/** ai_video = every shot is a real AI clip with native dialogue + lip sync (Flow / Veo / Omni). */
export const isAiVideo = (series) => series?.format?.production === 'ai_video';

/** Smallest Flow clip length that fits the seconds (8 max). */
export const flowClipLength = (seconds) => FLOW_CLIP_LENGTHS.find((l) => l >= seconds) ?? FLOW_CLIP_LENGTHS.at(-1);

/**
 * Deterministic fix: make every shot at least as long as its dialogue (+ padding), within the kind's max.
 * Returns a new shot list and the list of changes made.
 */
export function fitShotDurations(shotList, screenplay, series) {
  const aiVideo = isAiVideo(series);
  const lines = new Map();
  for (const s of screenplay.scenes) for (const l of s.lines) lines.set(l.id, l);
  const speechOf = (ids) => ids.reduce((sum, id) => sum + (lines.has(id) ? estimateSpeechSeconds(lines.get(id).text) : 0), 0);
  const changes = [];

  // 1) A shot with 2 lines that cannot fit in one shot -> split into two shots, one line each.
  //    The second part is always a still, so the video-shot limit is never exceeded.
  let split = false;
  const expanded = shotList.shots.flatMap((shot) => {
    const max = shot.kind === 'video' ? MAX_VIDEO_S : MAX_STILL_S;
    if (shot.line_ids.length < 2 || speechOf(shot.line_ids) + SPEECH_PADDING_S <= max) return [shot];
    split = true;
    changes.push(`${shot.id} split into 2 shots`);
    return [
      { ...shot, line_ids: [shot.line_ids[0]] },
      { ...shot, id: `${shot.id}b`, kind: aiVideo ? 'video' : 'still', line_ids: shot.line_ids.slice(1), transition_in: 'cut', subject_action: `${shot.subject_action} (continued)` },
    ];
  });
  // Renumber SH01, SH02... so ids stay valid after a split
  const renumbered = split ? expanded.map((s, i) => ({ ...s, id: `SH${String(i + 1).padStart(2, '0')}` })) : expanded;

  // 2) Extend each shot to fit its dialogue, within the kind's max.
  const shots = renumbered.map((shot) => {
    const speech = speechOf(shot.line_ids);
    const max = shot.kind === 'video' ? MAX_VIDEO_S : MAX_STILL_S;
    let needed = Math.min(max, Math.ceil(speech + SPEECH_PADDING_S));
    // Flow clips come in 4 / 6 / 8 s: plan the shot at the length the clip will really have.
    if (aiVideo && shot.kind === 'video') needed = flowClipLength(Math.max(needed, shot.duration_s));
    if (needed !== shot.duration_s && (needed > shot.duration_s || aiVideo)) {
      changes.push(`${shot.id}: ${shot.duration_s}s -> ${needed}s`);
      return { ...shot, duration_s: needed };
    }
    return shot;
  });
  return { shotList: { ...shotList, shots }, changes };
}

// Shot sizes where a speaking character's mouth is too small to notice missing lip sync
const SPEAKER_SAFE_SIZES = new Set(['extreme_wide', 'wide', 'insert']);

export function estimateSpeechSeconds(text) {
  const clean = text.replace(/\[[^\]]*\]/g, ' '); // ignore ElevenLabs audio tags like [whispers]
  const words = clean.split(/\s+/).filter(Boolean).length;
  return words / WORDS_PER_SECOND + 0.3;
}

const ids = (arr) => new Set(arr.map((x) => x.id));

export function validateSeries(series) {
  const errors = [];
  const dup = (arr, label) => {
    const seen = new Set();
    for (const x of arr) {
      if (seen.has(x.id)) errors.push(`duplicate ${label} id "${x.id}"`);
      seen.add(x.id);
    }
  };
  dup(series.characters, 'character');
  dup(series.locations, 'location');
  if (series.characters.some((c) => c.id === NARRATOR)) {
    errors.push(`"${NARRATOR}" is reserved, do not use it as a character id`);
  }
  return { errors, warnings: [] };
}

export function validateOutline(outline, series) {
  const errors = [];
  const warnings = [];
  const charIds = ids(series.characters);
  const locIds = ids(series.locations);
  const sceneIds = new Set();

  outline.beats.forEach((b, i) => {
    if (sceneIds.has(b.scene_id)) errors.push(`beat ${i + 1}: duplicate scene_id "${b.scene_id}"`);
    sceneIds.add(b.scene_id);
    if (!locIds.has(b.location_id)) {
      errors.push(`beat ${b.scene_id}: unknown location_id "${b.location_id}". Allowed: ${[...locIds].join(', ')}`);
    }
    for (const c of b.characters) {
      if (!charIds.has(c)) errors.push(`beat ${b.scene_id}: unknown character "${c}". Allowed: ${[...charIds].join(', ')}`);
    }
    if (b.characters.length > 3) warnings.push(`beat ${b.scene_id}: more than 3 characters is hard to keep consistent`);
  });

  const target = series.format.target_duration_s;
  const maxScenes = Math.max(2, Math.ceil(target / 12));
  if (outline.beats.length > maxScenes) {
    errors.push(`too many scenes (${outline.beats.length}) for ${target}s. Use at most ${maxScenes}.`);
  }
  return { errors, warnings };
}

export function validateScreenplay(screenplay, outline, series) {
  const errors = [];
  const warnings = [];
  const charIds = ids(series.characters);
  const locIds = ids(series.locations);
  const beatIds = new Set(outline.beats.map((b) => b.scene_id));
  const lineIds = new Set();
  let speechSeconds = 0;

  for (const scene of screenplay.scenes) {
    if (!beatIds.has(scene.id)) warnings.push(`scene ${scene.id} is not in the outline`);
    if (!locIds.has(scene.location_id)) errors.push(`scene ${scene.id}: unknown location_id "${scene.location_id}"`);
    for (const line of scene.lines) {
      if (lineIds.has(line.id)) errors.push(`duplicate line id "${line.id}"`);
      lineIds.add(line.id);
      if (line.character_id !== NARRATOR && !charIds.has(line.character_id)) {
        errors.push(`line ${line.id}: unknown character_id "${line.character_id}". Allowed: ${[...charIds].join(', ')}, ${NARRATOR}`);
      }
      speechSeconds += estimateSpeechSeconds(line.text);
    }
  }

  const target = series.format.target_duration_s;
  const maxSpeech = target * 0.75;
  if (speechSeconds > maxSpeech) {
    errors.push(
      `dialogue is too long: about ${speechSeconds.toFixed(0)}s of speech for a ${target}s episode. ` +
        `Cut lines so speech is under ${maxSpeech.toFixed(0)}s (about ${Math.floor(maxSpeech * WORDS_PER_SECOND)} words total).`
    );
  }
  if (lineIds.size === 0) errors.push('screenplay has no dialogue lines');
  return { errors, warnings, stats: { lines: lineIds.size, speechSeconds: Math.round(speechSeconds) } };
}

export function validateShotList(shotList, screenplay, series) {
  const aiVideo = isAiVideo(series);
  const errors = [];
  const warnings = [];
  const charIds = ids(series.characters);
  const scenes = new Map(screenplay.scenes.map((s) => [s.id, s]));
  const allLines = new Map();
  for (const s of screenplay.scenes) for (const l of s.lines) allLines.set(l.id, { ...l, scene_id: s.id });

  const shotIds = new Set();
  const usedLines = new Map();
  let total = 0;
  let videoShots = 0;

  for (const shot of shotList.shots) {
    if (shotIds.has(shot.id)) errors.push(`duplicate shot id "${shot.id}"`);
    shotIds.add(shot.id);
    total += shot.duration_s;

    const scene = scenes.get(shot.scene_id);
    if (!scene) errors.push(`shot ${shot.id}: unknown scene_id "${shot.scene_id}"`);

    for (const c of shot.characters) {
      if (!charIds.has(c)) errors.push(`shot ${shot.id}: unknown character "${c}"`);
    }

    if (shot.kind === 'video') {
      videoShots += 1;
      if (shot.duration_s < 4 || shot.duration_s > MAX_VIDEO_S) errors.push(`shot ${shot.id}: video shots must be 4-${MAX_VIDEO_S}s (got ${shot.duration_s})`);
    } else if (shot.duration_s < 2 || shot.duration_s > MAX_STILL_S) {
      errors.push(`shot ${shot.id}: still shots must be 2-${MAX_STILL_S}s (got ${shot.duration_s})`);
    }

    let speech = 0;
    for (const lid of shot.line_ids) {
      const line = allLines.get(lid);
      if (!line) {
        errors.push(`shot ${shot.id}: unknown line id "${lid}"`);
        continue;
      }
      if (scene && line.scene_id !== scene.id) errors.push(`shot ${shot.id}: line ${lid} belongs to scene ${line.scene_id}, not ${scene.id}`);
      if (usedLines.has(lid)) errors.push(`line ${lid} is used in both ${usedLines.get(lid)} and ${shot.id}; use each line exactly once`);
      usedLines.set(lid, shot.id);
      speech += estimateSpeechSeconds(line.text);
    }
    // No lip sync in the low-cost pipeline: a VIDEO shot must not show the face of whoever is speaking.
    // ai_video clips are generated WITH the dialogue (native lip sync), so speakers may face the camera.
    if (!aiVideo && shot.kind === 'video' && !SPEAKER_SAFE_SIZES.has(shot.shot_size)) {
      for (const lid of shot.line_ids) {
        const line = allLines.get(lid);
        if (line && line.character_id !== NARRATOR && shot.characters.includes(line.character_id)) {
          errors.push(
            `shot ${shot.id}: video shot shows ${line.character_id} while they speak line ${lid} (no lip sync available). ` +
              `Fix: show the listener's reaction or an insert instead (remove ${line.character_id} from "characters"), ` +
              `or move line ${lid} to a "still" shot`
          );
        }
      }
    }

    if (aiVideo) {
      const speakers = [...new Set(shot.line_ids.map((lid) => allLines.get(lid)?.character_id).filter((c) => c && c !== NARRATOR))];
      if (speakers.length > 1) {
        errors.push(`shot ${shot.id}: ${speakers.join(' and ')} both talk in one clip; the video model may lip-sync the wrong face. Give each speaker their own shot`);
      }
      for (const sp of speakers) {
        if (!shot.characters.includes(sp)) warnings.push(`shot ${shot.id}: ${sp} speaks but is not in frame (off-screen voice)`);
      }
    }

    const maxForKind = shot.kind === 'video' ? MAX_VIDEO_S : MAX_STILL_S;
    const needed = speech + SPEECH_PADDING_S;
    if (needed > maxForKind) {
      errors.push(
        `shot ${shot.id}: its dialogue needs ~${needed.toFixed(1)}s but a ${shot.kind} shot can be at most ${maxForKind}s. ` +
          `Split the lines across two shots (max 1 line in this shot) or use a shorter line`
      );
    } else if (needed > shot.duration_s) {
      warnings.push(`shot ${shot.id}: dialogue needs ~${needed.toFixed(1)}s, shot is ${shot.duration_s}s (will be extended automatically)`);
    }
  }

  for (const lid of allLines.keys()) {
    if (!usedLines.has(lid)) errors.push(`line ${lid} is not assigned to any shot; every line must appear in exactly one shot`);
  }

  if (aiVideo) {
    const stills = shotList.shots.filter((s) => s.kind !== 'video').map((s) => s.id);
    if (stills.length) errors.push(`ai_video series: every shot must be kind "video" (change ${stills.join(', ')})`);
  }
  const max = series.format.max_video_shots;
  if (!aiVideo && videoShots > max) errors.push(`too many video shots (${videoShots}); maximum is ${max}. Change the rest to kind "still".`);

  const target = series.format.target_duration_s;
  if (total < target * 0.85 || total > target * 1.15) {
    errors.push(`total duration is ${total}s; it must be between ${Math.round(target * 0.85)}s and ${Math.round(target * 1.15)}s`);
  }

  return { errors, warnings, stats: { shots: shotList.shots.length, videoShots, totalSeconds: total } };
}
