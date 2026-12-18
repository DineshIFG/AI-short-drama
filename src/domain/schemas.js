import { z } from 'zod';

const id = z.string().min(1).max(40);

// ---------- Series bible (written by you) ----------
export const CharacterSchema = z.object({
  id,
  name: z.string().min(1),
  age: z.number().int().positive().optional(),
  role: z.string().min(1),
  visual: z.string().min(10, 'visual description is the character passport - be specific'),
  wardrobe: z.string().min(3),
  personality: z.string().optional(),
  voice: z
    .object({
      elevenlabs_voice_id: z.string().optional().default(''),
      kokoro_voice: z.string().optional().default(''), // free local TTS voice, e.g. af_heart, am_puck, bm_george
      description: z.string().optional().default(''),
      // Name of the preset voice you picked for this character in Google Flow (Omni Flash). Shown in every
      // Flow kit so the same character always gets the same voice.
      flow_voice: z.string().optional().default(''),
    })
    .optional(),
});

export const LocationSchema = z.object({
  id,
  name: z.string().min(1),
  visual: z.string().min(10),
});

export const SeriesSchema = z.object({
  id,
  title: z.string().min(1),
  genre: z.string().min(1),
  tone: z.string().min(1),
  audience: z.string().optional(),
  format: z.object({
    aspect_ratio: z.enum(['9:16', '16:9', '1:1']).default('9:16'),
    target_duration_s: z.number().int().min(15).max(600).default(60),
    max_video_shots: z.number().int().min(0).max(20).default(3),
    language: z.string().default('en'),
    // cliffhanger = drama series; lesson = kids / educational, ends on a warm takeaway line
    ending: z.enum(['cliffhanger', 'lesson']).default('cliffhanger'),
    // stills   = AI images + camera motion + local voices (cheapest, no lip sync)
    // ai_video = every shot is a real AI video clip with native dialogue and lip sync (Google Flow: Veo / Omni)
    production: z.enum(['stills', 'ai_video']).default('stills'),
    // lite = every clip on Veo 3.1 Lite (10 credits, speaks with lip sync); auto = Omni Flash (50) for talking shots
    flow_model: z.enum(['lite', 'auto']).default('lite'),
  }),
  visual_style: z.string().min(10),
  characters: z.array(CharacterSchema).min(1),
  locations: z.array(LocationSchema).min(1),
  rules: z.array(z.string()).default([]),
  narrator_voice: z.string().optional().default('am_michael'),
});

// ---------- Stage 1: outline ----------
export const OutlineSchema = z.object({
  title: z.string().min(1),
  logline: z.string().min(10),
  hook: z.string().min(5),
  beats: z
    .array(
      z.object({
        scene_id: z.string().regex(/^S\d+$/, 'scene_id must look like S1, S2...'),
        location_id: id,
        characters: z.array(id).min(1),
        summary: z.string().min(5),
        emotional_turn: z.string().min(3),
      })
    )
    .min(2),
  cliffhanger: z.string().min(5),
});

// ---------- Stage 2: screenplay ----------
export const DialogueLineSchema = z.object({
  id: z.string().regex(/^L\d+$/, 'line id must look like L1, L2...'),
  character_id: id, // a character id or "narrator"
  text: z.string().min(1).max(220),
  emotion: z.string().min(2),
});

export const ScreenplaySchema = z.object({
  title: z.string().min(1),
  scenes: z
    .array(
      z.object({
        id: z.string().regex(/^S\d+$/),
        location_id: id,
        time_of_day: z.enum(['day', 'evening', 'night', 'dawn']),
        description: z.string().min(5),
        lines: z.array(DialogueLineSchema),
      })
    )
    .min(1),
});

// ---------- Stage 3: shot list ----------
export const SHOT_SIZES = [
  'extreme_wide',
  'wide',
  'medium',
  'medium_close',
  'close_up',
  'extreme_close_up',
  'over_the_shoulder',
  'insert',
];

export const CAMERA_MOVES = [
  'static',
  'slow_zoom_in',
  'slow_zoom_out',
  'pan_left',
  'pan_right',
  'tilt_up',
  'tilt_down',
  'push_in',
  'handheld',
];

export const ShotSchema = z.object({
  id: z.string().regex(/^SH\d+$/, 'shot id must look like SH01, SH02...'),
  scene_id: z.string().regex(/^S\d+$/),
  kind: z.enum(['still', 'video']),
  duration_s: z.number().min(1).max(10),
  shot_size: z.enum(SHOT_SIZES),
  camera_move: z.enum(CAMERA_MOVES),
  characters: z.array(id),
  subject_action: z.string().min(5),
  emotion: z.string().min(2),
  line_ids: z.array(z.string().regex(/^L\d+$/)).max(2),
  sfx: z.string().optional().default(''),
  // When the story changes how the location looks in this shot (lights off, smoke...), this REPLACES
  // the bible's location description in the image prompt, so no conflicting words reach the image model.
  setting_override: z.string().optional().default(''),
  transition_in: z.enum(['cut', 'fade', 'dissolve']).default('cut'),
});

export const ShotListSchema = z.object({
  shots: z.array(ShotSchema).min(3),
});
