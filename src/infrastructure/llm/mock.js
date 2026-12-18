/**
 * Offline mock provider. Produces valid JSON for each stage from the series bible,
 * so you can test the whole pipeline with zero API cost.
 * Set MOCK_BREAK=1 to make the first shot-list answer invalid (tests the repair loop).
 */
export function createMockProvider() {
  let shotlistCalls = 0;

  const outline = (series, premise) => {
    const chars = series.characters.map((c) => c.id);
    const locs = series.locations.map((l) => l.id);
    const pick = (arr, i) => arr[i % arr.length];
    return {
      title: 'The Fake Demo',
      logline: `${premise}. Mock outline generated offline.`,
      hook: 'A red warning flashes on a screen at 2 AM.',
      beats: [0, 1, 2, 3].map((i) => ({
        scene_id: `S${i + 1}`,
        location_id: pick(locs, i),
        characters: [pick(chars, i), pick(chars, i + 1)],
        summary: `Mock scene ${i + 1} summary.`,
        emotional_turn: i === 3 ? 'shock' : 'rising tension',
      })),
      cliffhanger: 'The elevator stops between floors and the lights go out.',
    };
  };

  const screenplay = (outlineData) => ({
    title: outlineData.title,
    scenes: outlineData.beats.map((b, i) => ({
      id: b.scene_id,
      location_id: b.location_id,
      time_of_day: 'night',
      description: b.summary,
      lines: [
        { id: `L${i * 2 + 1}`, character_id: b.characters[0], text: '[whispers] This number is not real.', emotion: 'fear' },
        { id: `L${i * 2 + 2}`, character_id: b.characters[1], text: 'Then who changed it?', emotion: 'suspicion' },
      ],
    })),
  });

  const shotlist = (screenplayData, series) => {
    if (series.format.production === 'ai_video') return aiVideoShotlist(screenplayData, series);
    const target = series.format.target_duration_s;
    const shots = [];
    let n = 1;
    const nextId = () => `SH${String(n++).padStart(2, '0')}`;
    screenplayData.scenes.forEach((scene, si) => {
      shots.push({
        id: nextId(),
        scene_id: scene.id,
        kind: si === 0 ? 'video' : 'still',
        duration_s: si === 0 ? 5 : 3,
        shot_size: 'wide',
        camera_move: si === 0 ? 'push_in' : 'slow_zoom_in',
        characters: [],
        subject_action: 'establishing view of the location',
        emotion: 'tense',
        line_ids: [],
        sfx: 'low city hum',
        transition_in: si === 0 ? 'fade' : 'cut',
      });
      scene.lines.forEach((line, li) => {
        shots.push({
          id: nextId(),
          scene_id: scene.id,
          kind: 'still',
          duration_s: 4,
          shot_size: li === 0 ? 'close_up' : 'over_the_shoulder',
          camera_move: 'slow_zoom_in',
          characters: [line.character_id],
          subject_action: `${line.character_id} speaks while looking at a laptop`,
          emotion: line.emotion,
          line_ids: [line.id],
          sfx: '',
          transition_in: 'cut',
        });
      });
    });
    // stretch still shots until total is near target
    let total = shots.reduce((s, x) => s + x.duration_s, 0);
    for (let i = 0; total < target && i < 200; i++) {
      const s = shots[i % shots.length];
      if (s.kind === 'still' && s.duration_s < 7) {
        s.duration_s += 1;
        total += 1;
      }
    }
    if (process.env.MOCK_BREAK === '1' && shotlistCalls === 1) {
      const last = shots[shots.length - 1];
      last.line_ids = []; // leaves one line unassigned -> validator error -> repair
    }
    return { shots };
  };

  // Every shot a real clip, one line per talking shot, speaker in frame, 4/6/8 s lengths.
  const aiVideoShotlist = (screenplayData, series) => {
    const target = series.format.target_duration_s;
    const shots = [];
    let n = 1;
    const nextId = () => `SH${String(n++).padStart(2, '0')}`;
    for (const scene of screenplayData.scenes) {
      shots.push({
        id: nextId(), scene_id: scene.id, kind: 'video', duration_s: 4, shot_size: 'wide', camera_move: 'push_in', characters: [],
        subject_action: 'establishing view, a figure walks past the window', emotion: 'tense', line_ids: [], sfx: 'low city hum', transition_in: 'cut',
      });
      for (const line of scene.lines) {
        shots.push({
          id: nextId(), scene_id: scene.id, kind: 'video', duration_s: 6, shot_size: 'medium_close', camera_move: 'static',
          characters: line.character_id === 'narrator' ? [] : [line.character_id],
          subject_action: `${line.character_id} turns to camera and speaks, then looks away`, emotion: line.emotion, line_ids: [line.id], sfx: '', transition_in: 'cut',
        });
      }
    }
    let total = shots.reduce((s, x) => s + x.duration_s, 0);
    for (const s of shots) {
      if (total >= target * 0.95) break;
      if (s.duration_s < 8) {
        total += 8 - s.duration_s;
        s.duration_s = 8;
      }
    }
    return { shots };
  };

  const seriesBible = (idea) => ({
    id: 'mock-series',
    title: 'Mock Series',
    genre: 'drama',
    tone: 'tense, emotional',
    audience: '18-35',
    format: { aspect_ratio: '9:16', target_duration_s: 60, max_video_shots: 3, language: 'en', ending: 'cliffhanger', production: 'ai_video' },
    visual_style: `cinematic photoreal, soft natural light, shallow depth of field. Idea: ${idea}`.slice(0, 300),
    characters: [
      { id: 'nila', name: 'Nila', age: 27, role: 'the protagonist', visual: 'Sri Lankan woman, late 20s, long black hair in a low bun', wardrobe: 'mustard kurta, silver bangles', personality: 'brave', voice: { kokoro_voice: 'af_heart', description: 'warm, clear female voice' } },
      { id: 'kasun', name: 'Kasun', age: 30, role: 'her rival', visual: 'Sri Lankan man, about 30, short neat hair, thin moustache', wardrobe: 'white shirt, navy trousers', personality: 'proud', voice: { kokoro_voice: 'am_puck', description: 'calm, deep male voice' } },
    ],
    locations: [
      { id: 'home', name: 'Family home', visual: 'small Colombo house living room, wooden furniture, ceiling fan' },
      { id: 'office', name: 'Office', visual: 'busy open office, rows of desks, afternoon light' },
    ],
    rules: ['No real people, brands or companies.'],
    narrator_voice: 'am_michael',
  });

  return {
    name: 'mock',
    async complete({ stage, context }) {
      let data;
      if (stage === 'series') data = seriesBible(context.idea);
      else if (stage === 'outline') data = outline(context.series, context.premise);
      else if (stage === 'screenplay') data = screenplay(context.outline);
      else if (stage === 'shotlist') {
        shotlistCalls += 1;
        data = shotlist(context.screenplay, context.series);
      } else throw new Error(`mock: unknown stage ${stage}`);
      const text = '```json\n' + JSON.stringify(data, null, 2) + '\n```';
      return { text, usage: { inputTokens: 0, outputTokens: 0 } };
    },
  };
}
