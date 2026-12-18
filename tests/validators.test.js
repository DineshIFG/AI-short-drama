import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { SeriesSchema } from '../src/domain/schemas.js';
import { validateShotList, validateScreenplay, estimateSpeechSeconds } from '../src/domain/validators.js';
import { extractJson } from '../src/utils/json.js';

const series = SeriesSchema.parse(JSON.parse(fs.readFileSync(new URL('../series/deadline-tower.json', import.meta.url), 'utf8')));

const screenplay = {
  title: 't',
  scenes: [
    { id: 'S1', location_id: 'open_office', time_of_day: 'night', description: 'x', lines: [
      { id: 'L1', character_id: 'maya', text: 'This number is not real.', emotion: 'fear' },
      { id: 'L2', character_id: 'ravi', text: 'Then who changed it?', emotion: 'doubt' },
    ] },
  ],
};
const outline = { beats: [{ scene_id: 'S1' }] };

const shot = (id, extra) => ({
  id, scene_id: 'S1', kind: 'still', duration_s: 6, shot_size: 'medium', camera_move: 'static',
  characters: ['maya'], subject_action: 'looks at screen', emotion: 'tense', line_ids: [], sfx: '', transition_in: 'cut', ...extra,
});

test('audio tags are ignored in speech estimate', () => {
  assert.equal(estimateSpeechSeconds('[whispers] one two three four five'), estimateSpeechSeconds('one two three four five'));
});

test('valid shot list passes', () => {
  const shots = Array.from({ length: 10 }, (_, i) => shot(`SH${i + 1}`));
  shots[0].line_ids = ['L1'];
  shots[1].line_ids = ['L2'];
  const r = validateShotList({ shots }, screenplay, series);
  assert.deepEqual(r.errors, []);
});

test('missing line, unknown character, too many videos are errors', () => {
  const shots = Array.from({ length: 10 }, (_, i) => shot(`SH${i + 1}`, { kind: i < 4 ? 'video' : 'still' }));
  shots[0].line_ids = ['L1'];
  shots[1].characters = ['nobody'];
  const r = validateShotList({ shots }, screenplay, series);
  assert.ok(r.errors.some((e) => e.includes('L2 is not assigned')));
  assert.ok(r.errors.some((e) => e.includes('unknown character "nobody"')));
  assert.ok(r.errors.some((e) => e.includes('too many video shots')));
});

test('screenplay with unknown speaker fails', () => {
  const bad = structuredClone(screenplay);
  bad.scenes[0].lines[0].character_id = 'ghost';
  assert.ok(validateScreenplay(bad, outline, series).errors.length > 0);
});

test('extractJson handles fences and chatter', () => {
  assert.deepEqual(extractJson('Here you go:\n```json\n{"a":1}\n```\nthanks'), { a: 1 });
  assert.throws(() => extractJson('no json here'));
});
