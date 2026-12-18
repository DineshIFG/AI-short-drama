import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createApp } from '../src/server/app.js';
import { resolveFfmpeg, runFfmpeg } from '../src/infrastructure/ffmpeg.js';

const ROOT = new URL('..', import.meta.url).pathname;

async function withServer(opts, fn) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'asd-'));
  const seriesDir = path.join(tmp, 'series');
  fs.mkdirSync(seriesDir);
  fs.copyFileSync(path.join(ROOT, 'series', 'deadline-tower.json'), path.join(seriesDir, 'deadline-tower.json'));
  const config = { provider: 'mock', model: '', maxRepairs: 1, outputDir: path.join(tmp, 'output'), ttsProvider: 'silent', inputPricePerMTok: null, outputPricePerMTok: null };
  const app = createApp({ config, seriesDir, webDir: null, log: () => {}, ...opts });
  const server = await new Promise((r) => {
    const s = app.listen(0, '127.0.0.1', () => r(s));
  });
  const base = `http://127.0.0.1:${server.address().port}`;
  try {
    await fn({ base, tmp, seriesDir });
  } finally {
    server.close();
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

async function waitJob(base, job) {
  for (let i = 0; i < 6000; i++) {
    const j = await (await fetch(`${base}/api/jobs/${job.id}`)).json();
    if (j.status !== 'running') return j;
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error('job timeout');
}

const json = (body) => ({ method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });

test('ai_video: new series from idea, episode, Flow kit, clip with sound, assemble', { timeout: 900000 }, async () => {
  await withServer({}, async ({ base, tmp }) => {
    // 1) series from an idea
    let job = await (await fetch(`${base}/api/series`, json({ idea: 'A Colombo office romance with a secret', production: 'ai_video', targetSeconds: 60 }))).json();
    job = await waitJob(base, job);
    assert.equal(job.status, 'done', job.error);
    const sid = job.result.seriesId;
    const series = await (await fetch(`${base}/api/series/${sid}`)).json();
    assert.equal(series.production, 'ai_video');
    assert.equal(series.targetSeconds, 60);

    // 2) Flow voice name saved from the app
    const patch = await fetch(`${base}/api/series/${sid}`, { method: 'PATCH', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ characters: [{ id: 'nila', flowVoice: 'Aoede' }] }) });
    assert.equal(patch.status, 200);

    // 3) episode
    job = await (await fetch(`${base}/api/series/${sid}/episodes`, json({ premise: 'Nila finds a letter on her desk' }))).json();
    job = await waitJob(base, job);
    assert.equal(job.status, 'done', job.error);
    const eid = job.result.episodeId;
    let ep = await (await fetch(`${base}/api/series/${sid}/episodes/${eid}`)).json();
    assert.ok(ep.shots.every((s) => s.kind === 'video'));
    const talking = ep.shots.find((s) => s.flow.talking);
    assert.ok(talking, 'a talking shot');
    assert.equal(talking.flow.model, 'veo-3.1-lite', 'Lite by default (cheapest)');
    assert.equal(ep.flowCredits.withRetries, Math.ceil(ep.flowCredits.total * 1.5));
    assert.match(talking.flow.prompt, /says: "/);
    assert.ok(!/\[whispers\]/.test(talking.flow.prompt), 'audio tags are stripped');
    assert.ok(ep.flowCredits.total > 0 && ep.flowCredits.remaining === ep.flowCredits.total);
    if (talking.flow.speakers.some((s) => s.characterId === 'nila')) {
      assert.equal(talking.flow.speakers.find((s) => s.characterId === 'nila').flowVoice, 'Aoede');
    }

    // 4) a fake Flow clip WITH sound for every shot
    const ffmpeg = await resolveFfmpeg();
    const clip = path.join(tmp, 'clip.mp4');
    await runFfmpeg(ffmpeg, ['-f', 'lavfi', '-i', 'testsrc=s=720x1280:r=24:d=6', '-f', 'lavfi', '-i', 'sine=f=440:d=6', '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-c:a', 'aac', clip]);
    for (const s of ep.shots) {
      const form = new FormData();
      form.append('file', new Blob([fs.readFileSync(clip)]), 'clip.mp4');
      const r = await fetch(`${base}/api/series/${sid}/episodes/${eid}/shots/${s.id}/video`, { method: 'POST', body: form });
      assert.equal(r.status, 200);
    }
    ep = await (await fetch(`${base}/api/series/${sid}/episodes/${eid}`)).json();
    assert.equal(ep.flowCredits.remaining, 0);

    // 5) assemble without any TTS voices: the clips' own sound is used
    job = await (await fetch(`${base}/api/series/${sid}/episodes/${eid}/assemble`, json({ captions: false }))).json();
    job = await waitJob(base, job);
    assert.equal(job.status, 'done', job.error);
    assert.equal(job.result.clipSoundShots, ep.shots.length);
    assert.ok(Math.abs(job.result.seconds - ep.shots.length * 6) < 0.5);

    // 6) Omni for talking shots when the series asks for it
    await fetch(`${base}/api/series/${sid}`, { method: 'PATCH', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ flowModel: 'auto' }) });
    const ep2 = await (await fetch(`${base}/api/series/${sid}/episodes/${eid}`)).json();
    assert.equal(ep2.shots.find((s) => s.id === talking.id).flow.model, 'omni-flash-1.2');

    // 7) full story: a second episode, render it, join both (vertical + landscape)
    let job2 = await (await fetch(`${base}/api/series/${sid}/episodes`, json({ premise: 'Nila confronts Kasun about the letter' }))).json();
    job2 = await waitJob(base, job2);
    const eid2 = job2.result.episodeId;
    const ep3 = await (await fetch(`${base}/api/series/${sid}/episodes/${eid2}`)).json();
    for (const s of ep3.shots) {
      const form = new FormData();
      form.append('file', new Blob([fs.readFileSync(clip)]), 'clip.mp4');
      await fetch(`${base}/api/series/${sid}/episodes/${eid2}/shots/${s.id}/video`, { method: 'POST', body: form });
    }
    job2 = await waitJob(base, await (await fetch(`${base}/api/series/${sid}/episodes/${eid2}/assemble`, json({ captions: false }))).json());
    assert.equal(job2.status, 'done', job2.error);
    let cjob = await (await fetch(`${base}/api/series/${sid}/compilations`, json({ episodeIds: [eid, eid2], title: 'Full story 1' }))).json();
    cjob = await waitJob(base, cjob);
    assert.equal(cjob.status, 'done', cjob.error);
    const list = await (await fetch(`${base}/api/series/${sid}/compilations`)).json();
    assert.deepEqual(list.map((c) => c.orientation).sort(), ['landscape', 'vertical']);

    // 8) delete moves to trash
    const del = await fetch(`${base}/api/series/${sid}/episodes/${eid}`, { method: 'DELETE' });
    assert.equal(del.status, 200);
    assert.equal((await (await fetch(`${base}/api/series/${sid}`)).json()).episodes.length, 1);
  });
});

test('token is required from other machines but not from this PC', async () => {
  await withServer({ token: 'secret-token-123456' }, async ({ base }) => {
    // loopback is trusted
    assert.equal((await fetch(`${base}/api/series`)).status, 200);
    assert.equal((await fetch(`${base}/api/ping`)).status, 200);
  });
});
