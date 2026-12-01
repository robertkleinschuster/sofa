// Playback sessions over HTTP with a deterministic fake SABR pump (no network):
// Range semantics, seek -> SABR restart without player request, pacing, eviction, language switch,
// failure handling, the watchdog and the session limit (opening: unit-open.test.ts).
import test from 'node:test';
import assert from 'node:assert/strict';
import { mod, expectedBytes, fakePumps, get, sleep, until, FakeRes, json, must, nth } from './helpers.ts';
import type { OpenFailure } from '../../res/sofa-yt/lib/engineapi.ts';
import type { SessionStatus } from '../../res/sofa-yt/lib/sessiontypes.ts';
import { ID, VINIT, AINIT, VLEN, ALEN, VSEGS, ASEGS, V, A, info, MEDIA, CFG, setup, openJson } from './sessionfixture.ts';

const { PlaybackSession } = await mod('lib/session.ts');
const { describeFormats, pickVideo, pickAudio, audioTracks } = await mod('lib/formats.ts');

test('predictive sessions are isolated from playback and closing one preserves the viewer', async () => {
  const { app } = await setup();
  try {
    const playback = await app.engine.open({ v: ID, prefetch: false });
    const prediction = await app.engine.open({ v: ID, bg: true, isolated: true, prefetch: false });
    assert.ok('sid' in playback && 'sid' in prediction);
    if (!('sid' in playback) || !('sid' in prediction)) return;
    assert.notEqual(prediction.sid, playback.sid);
    const predictiveSession = app.engine.sessions.get(prediction.sid);
    assert.ok(predictiveSession && predictiveSession.kind === 'sabr');
    if (predictiveSession?.kind === 'sabr') {
      assert.equal(predictiveSession.cfg.HIGH_MS, 12000);
      assert.equal(predictiveSession.cfg.MAX_BYTES.video + predictiveSession.cfg.MAX_BYTES.audio, 15 << 20);
    }
    const again = await app.engine.open({ v: ID, prefetch: false });
    assert.ok('sid' in again);
    if ('sid' in again) assert.equal(again.sid, playback.sid);
    assert.equal(app.engine.close(prediction.sid), true);
    assert.equal(app.engine.sessions.has(playback.sid), true);
    assert.equal(app.engine.sessions.has(prediction.sid), false);
  } finally { await app.close(); }
});

test('/open: dash-shaped answer with local URLs; reopen reuses the session, no second player request', async () => {
  const { app, youtube } = await setup();
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    assert.equal(r.id, ID);
    assert.equal(r.live, false);
    assert.equal(r.duration, 2134);
    assert.equal(r.height, 1080);
    assert.equal(r.vcodec, 'vp9');
    assert.equal(r.acodec, 'opus');
    assert.equal(r.alang, 'de');
    assert.equal(r.vitag, 248);
    assert.match(r.video, new RegExp(`^${app.base}/s/[0-9a-f]{16}/video$`));
    assert.equal(r.audio, `${app.base}/s/${r.sid}/audio/251-de.4`);
    assert.deepEqual(r.audios.map((a) => [a.lang, a.original, a.dubbed]), [['de', true, false], ['fr', false, true]]);
    assert.equal(nth(r.audios, 0).url, r.audio, 'original track URL == main audio URL');
    assert.deepEqual(r.subs.map((s) => [s.lang, s.kind]), [['de', 'auto']]);
    assert.match(nth(r.subs, 0).url, /\/subs\/a-de\.vtt$/);
    assert.equal(r.cached, false);
    const again = await openJson(app, `v=${ID}`);
    assert.equal(again.sid, r.sid);
    assert.equal(again.cached, true);
    assert.equal(youtube.requests, 1);
    const head = await fetch(r.video, { method: 'HEAD' });
    assert.equal(head.status, 200);
    assert.equal(head.headers.get('content-length'), String(VLEN));
    assert.equal(head.headers.get('accept-ranges'), 'bytes');
    assert.equal((await get(`${app.base}/s/${r.sid}/video`, { range: `bytes=${VLEN}-` })).status, 416);
    assert.equal((await get(`${app.base}/s/nope/video`)).status, 404);
    assert.equal((await openJson<OpenFailure>(app, 'v=bad')).error, 'invalid video ID');
  } finally { await app.close(); }
});

test('sequential read from 0 and a seek: correct bytes at the right offsets, seek restarts SABR (no player request)', async () => {
  const { app, youtube, pumps } = await setup();
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    const a = await get(r.video, { range: 'bytes=0-2999999' });
    assert.equal(a.status, 206);
    assert.equal(a.headers.get('content-range'), `bytes 0-2999999/${VLEN}`);
    assert.ok(a.body.equals(expectedBytes(VINIT, 0, 3000000)), 'prefix bytes identical (init + segments)');
    assert.equal(nth(pumps.log.starts, 0).startMs, 0);
    assert.equal(nth(pumps.log.starts, 0).video, '248');
    assert.equal(nth(pumps.log.starts, 0).audio, '251-de.4');
    const seekOff = V(100).start + 12345;
    const b = await get(r.video, { range: `bytes=${seekOff}-${seekOff + 999999}` });
    assert.equal(b.status, 206);
    assert.ok(b.body.equals(expectedBytes(VINIT, seekOff, seekOff + 1000000)), 'seek bytes identical');
    assert.ok(pumps.log.starts.some((s) => s.startMs === V(100).startMs && s.video === '248'), 'SABR restarted at the cue time');
    // audio follows the seek through the video pump (no separate audio-only run needed)
    const aOff = must(ASEGS.find((s) => s.startMs >= V(100).startMs)).start;
    const c = await get(r.audio, { range: `bytes=${aOff}-${aOff + 99999}` });
    assert.ok(c.body.equals(expectedBytes(AINIT, aOff, aOff + 100000)));
    assert.equal(youtube.requests, 1, 'seeking never costs a player request');
    // suffix range (some demuxers probe the end): served from the restarted tail
    const t = await get(r.video, { range: 'bytes=-1000' });
    assert.equal(t.status, 206);
    assert.ok(t.body.equals(expectedBytes(VINIT, VLEN - 1000, VLEN)));
  } finally { await app.close(); }
});

test('engine.read (media path of the browser engine): the same bytes in chunks, statuses as HTTP', async () => {
  const { app } = await setup();
  const { EngineError } = await mod('lib/engineapi.ts');
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    const first = await app.engine.read(r.sid, 'video', 0, 1 << 20);
    assert.equal(first.total, VLEN);
    assert.equal(first.mimeType, 'video/webm');
    assert.ok(first.bytes.length > 0 && first.bytes.length <= 1 << 20, 'a read never exceeds maxBytes');
    // a read answers what is buffered (possibly less): the caller reads on in a loop
    const parts = [first.bytes];
    for (let at = first.bytes.length; at < 2 << 20;) {
      const next = await app.engine.read(r.sid, 'video', at, (2 << 20) - at);
      parts.push(next.bytes); at += next.bytes.length;
    }
    assert.ok(Buffer.concat(parts).equals(expectedBytes(VINIT, 0, 2 << 20)), 'chunks join to the track bytes');
    const audio = await app.engine.read(r.sid, 'audio', 0, 1000);   // 'audio' = the main audio track
    assert.ok(Buffer.from(audio.bytes).equals(expectedBytes(AINIT, 0, 1000)));
    // 2026-11-07: a read waited for its whole range - 1 MB of audio is a minute, more than SABR pulls
    // ahead of a reader, so the player's first reads never came back. Now it answers what is there.
    const t0 = Date.now();
    const lead = await app.engine.read(r.sid, 'audio', 0, ALEN);
    assert.ok(lead.bytes.length > 0 && lead.bytes.length < ALEN, `answers the buffered lead (${lead.bytes.length} of ${ALEN})`);
    assert.ok(Date.now() - t0 < 2000, 'without waiting for the rest of the range');
    const status = (p: Promise<unknown>) => p.then(() => 0, (e: unknown) => (e instanceof EngineError ? e.status : -1));
    assert.equal(await status(app.engine.read(r.sid, 'video', VLEN, 10)), 416);
    assert.equal(await status(app.engine.read('nope', 'video', 0, 10)), 404);
    assert.equal(await status(app.engine.read(r.sid, '999', 0, 10)), 404);
  } finally { await app.close(); }
});

test('pacing: pull pauses ~HIGH ahead of a stalled reader, resumes below LOW; memory behind is evicted', async () => {
  const pumps = fakePumps(MEDIA);
  const formats = describeFormats(info.formats);
  const s = new PlaybackSession({ info, formats, video: must(pickVideo(formats)), audio: must(pickAudio(formats)),
    audioChoices: audioTracks(formats).map((t) => t.format), startPump: (o) => pumps.start(info, formats, o), cfg: CFG });
  const res = new FakeRes();
  res.limit = V(3).start; // consumer stalls (mpv paused / cache full) at ~18 s
  const done = s.serve(s.video, 0, s.video.file.total, res);
  try {
    assert.ok(await until(() => !!res.blocked && pumps.log.live === 0, 5000), 'pump stopped while the reader is stalled');
    const readerMs = s.video.file.timeAt(res.bytes);
    const ahead = must(s.video.file.contiguousFrom(res.bytes)).endMs - readerMs;
    assert.ok(ahead >= CFG.HIGH_MS, `buffered ahead ${ahead} >= HIGH`);
    assert.ok(ahead <= CFG.HIGH_MS + 3 * 6000, `buffered ahead ${ahead} bounded`);
    const emitted = pumps.log.emitted;
    await sleep(300);
    assert.equal(pumps.log.emitted, emitted, 'no pulling while paused');
    const starts = pumps.log.starts.length;
    // reader consumes until less than LOW is left -> a new run starts at the end of the buffer
    const endMs = must(s.video.file.contiguousFrom(res.bytes)).endMs;
    const target = must(VSEGS.find((x) => x.startMs >= endMs - CFG.LOW_MS + 2000));
    res.allow(target.start + 10);
    assert.ok(await until(() => pumps.log.starts.length > starts, 3000), 'pull resumed');
    const resumed = nth(pumps.log.starts, -1);
    assert.equal(resumed.startMs, endMs, 'resumed exactly at the buffered end');
    // eviction: nothing far behind the reader is held
    await until(() => !!res.blocked && pumps.log.live === 0, 5000);
    const rMs = s.video.file.timeAt(res.bytes);
    for (const e of s.video.file.entries) {
      if (!e.init) assert.ok(e.endMs >= rMs - CFG.KEEP_BEHIND_MS, `entry ${e.startMs}-${e.endMs} evicted (reader at ${rMs})`);
    }
    assert.ok(s.video.file.init, 'init kept');
  } finally {
    s.close('test');
    res.destroy();
    await done;
  }
});

test('a player reading one segment per request, with pauses between, is fed by one run (2026-11-28 browser stall)', async () => {
  // the browser's MediaSource player: a range per segment, then a pause while it appends; the run
  // feeding it must outlive the pauses - a run per range hit the start limit and stalled playback
  const pumps = fakePumps(MEDIA, { intervalMs: 150 });
  const formats = describeFormats(info.formats);
  const s = new PlaybackSession({ info, formats, video: must(pickVideo(formats)), audio: must(pickAudio(formats)),
    audioChoices: audioTracks(formats).map((t) => t.format), startPump: (o) => pumps.start(info, formats, o), cfg: CFG });
  s.video.file.add({ start: 0, buf: VINIT, init: true });
  try {
    for (let i = 5; i < 15; i++) {
      const res = new FakeRes();
      await s.serve(s.video, V(i).start, V(i).start + V(i).length, res);
      assert.equal(res.bytes, V(i).length, `segment ${i} served whole`);
      res.destroy();
      await sleep(250);   // > GRACE_MS, < LINGER_MS
    }
    assert.ok(pumps.log.starts.length <= 2, `one run, at most a paced restart: ${JSON.stringify(pumps.log.starts.map((x) => x.startMs))}`);
  } finally { s.close('test'); }
});

test('media a running pump already passed but that is missing gets a run of its own (2026-11-07 audio switch hang)', async () => {
  const pumps = fakePumps(MEDIA, { intervalMs: 15 });
  const formats = describeFormats(info.formats);
  const s = new PlaybackSession({ info, formats, video: must(pickVideo(formats)), audio: must(pickAudio(formats)),
    audioChoices: audioTracks(formats).map((t) => t.format), startPump: (o) => pumps.start(info, formats, o), cfg: { ...CFG, WAIT_MS: 3000 } });
  const r1 = new FakeRes();
  const d1 = s.serve(s.video, V(100).start, s.video.file.total, r1);
  const r2 = new FakeRes();
  r2.keep = true;
  let d2: Promise<unknown> | null = null;
  try {
    assert.ok(await until(() => !!s.video.file.entryAt(V(112).start), 5000), 'the first run passed segment 112');
    // segments 102-105 gone (evicted / never kept) while the run is further on
    s.video.file.entries = s.video.file.entries.filter((e) => e.init || e.start < V(102).start || e.start > V(105).start);
    const starts = pumps.log.starts.length;
    d2 = s.serve(s.video, V(103).start, V(103).start + 1000, r2);
    assert.ok(await until(() => r2.bytes >= 1000, 2500), `the reader got the missing bytes (${r2.bytes})`);
    const fresh = pumps.log.starts.slice(starts);
    assert.ok(fresh.some((x) => x.video !== null && x.startMs === V(103).startMs), `a run at the missing segment: ${JSON.stringify(fresh)}`);
    assert.ok(Buffer.concat(r2.chunks).equals(expectedBytes(VINIT, V(103).start, V(103).start + 1000)), 'the right bytes');
  } finally {
    s.close('test');
    r1.destroy(); r2.destroy();
    await d1; if (d2) await d2;
  }
});

test('a run far ahead of every reader is stopped, whatever kept it alive', () => {
  const pumps = fakePumps(MEDIA, { stall: true });
  const formats = describeFormats(info.formats);
  const s = new PlaybackSession({ info, formats, video: must(pickVideo(formats)), audio: must(pickAudio(formats)),
    audioChoices: audioTracks(formats).map((t) => t.format), startPump: (o) => pumps.start(info, formats, o), cfg: CFG });
  try {
    const p = must(s.startPump(s.video, 0, Date.now()));
    s.video.readers.add({ pos: V(10).start, since: Date.now(), last: Date.now() } as never);
    p.frontier.set(s.video, V(10).startMs + CFG.HIGH_MS);
    assert.equal(s.ranAhead(p, Date.now()), false, 'within pacing');
    p.frontier.set(s.video, V(10).startMs + 2 * CFG.HIGH_MS + 1000);
    assert.equal(s.ranAhead(p, Date.now()), true, 'far beyond pacing');
    s.hint(V(10).startMs + 2 * CFG.HIGH_MS);   // a resume position further on: the foremost demand counts
    assert.equal(s.ranAhead(p, Date.now()), false, 'a pending resume hint near the front');
  } finally { s.close('test'); }
});

test('language switch: another audio track is fed by an audio-only SABR run', async () => {
  const { app, pumps } = await setup();
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    await get(r.video, { range: 'bytes=0-999999' });
    const fr = must(r.audios.find((a) => a.lang === 'fr'));
    const off = A(30).start;
    const b = await get(fr.url, { range: `bytes=${off}-${off + 199999}` });
    assert.equal(b.status, 206);
    assert.ok(b.body.equals(expectedBytes(AINIT, off, off + 200000)));
    // one audio-only run, inside segment 30: before the track's index arrives its start is an
    // estimate within that segment, and SABR delivers whole segments - a second run at the exact
    // segment start would be a wasted request to YouTube (seen 2026-11-07, test-all flake)
    const fr3 = pumps.log.starts.filter((x) => x.audio === '251-fr.3' && x.video === null);
    assert.equal(fr3.length, 1, JSON.stringify(pumps.log.starts));
    assert.ok(nth(fr3, 0).startMs >= A(30).startMs && nth(fr3, 0).startMs < A(31).startMs, JSON.stringify(fr3));
    // the next video run carries the language read most recently
    const vo = V(200).start;
    await get(r.video, { range: `bytes=${vo}-${vo + 99999}` });
    assert.equal(nth(pumps.log.starts, -1).audio, '251-fr.3');
  } finally { await app.close(); }
});

test('SABR failures: bounded attempts, then 503 instead of retrying against YouTube', async () => {
  const { app, pumps } = await setup({ fail: 'Server returned 403' });
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    const a = await get(r.video, { range: 'bytes=0-' }).then((x) => ({ error: null as unknown, body: x.body }), (e: unknown) => ({ error: e, body: Buffer.alloc(0) }));
    assert.ok(a.error || a.body.length < 1000, 'response ended early');
    assert.ok(await until(async () => (await get(r.video, { range: 'bytes=0-' }).catch(() => ({ status: 0 }))).status === 503, 15000));
    const n = pumps.log.starts.length;
    assert.ok(n <= 3, `at most MAX_FAILURES runs (${n})`);
    await sleep(300);
    assert.equal(pumps.log.starts.length, n, 'no further attempts');
    const st = json<SessionStatus>((await get(`${app.base}/s/${r.sid}/status`)).body);
    assert.match(st.failed ?? '', /403/);
    // a failed session is not reused: a new /open creates a fresh one (cached player response)
    const r2 = await openJson(app, `v=${ID}&prefetch=0`);
    assert.notEqual(r2.sid, r.sid);
  } finally { await app.close(); }
});

test('seek storm: pump starts are rate limited', async () => {
  const { app, pumps } = await setup({ cfg: { START_BURST: 5, WAIT_MS: 200 } });
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    await get(r.video, { range: 'bytes=0-99999' });
    await Promise.all(Array.from({ length: 15 }, (_, i) => {
      const off = V(20 + i * 20).start;
      return get(r.video, { range: `bytes=${off}-${off + 9999}` }).catch(() => null);
    }));
    assert.ok(pumps.log.starts.length <= 5, `starts ${pumps.log.starts.length} <= burst`);
    assert.ok(pumps.log.live <= 3, 'concurrent runs capped');
  } finally { await app.close(); }
});


test('stalled SABR runs are restarted by the watchdog, then the session fails', async () => {
  const { app, pumps } = await setup({ stall: true, cfg: { STALL_MS: 200, WAIT_MS: 400 } });
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    assert.ok(await until(async () => (await get(r.video, { range: 'bytes=0-' }).catch(() => ({ status: 0 }))).status === 503, 15000));
    assert.equal(pumps.log.starts.length, 3, 'three attempts, no more');
    assert.equal(pumps.log.live, 0, 'stalled runs were aborted');
  } finally { await app.close(); }
});

test('session limit: a session in use is never evicted, a never-read preload goes first', async () => {
  const { app } = await setup({ appOpts: { maxSessions: 2 } });
  try {
    const a = await openJson(app, `v=${ID}&prefetch=0&maxHeight=1080`);
    assert.equal((await get(a.video, { range: 'bytes=0-999' })).status, 206);   // A is being played
    const b = await openJson(app, `v=${ID}&prefetch=0&maxHeight=720`);   // preload, never read
    const c = await openJson(app, `v=${ID}&prefetch=0&maxHeight=480`);
    assert.notEqual(c.sid, a.sid);
    assert.equal((await get(a.video, { range: 'bytes=0-999' })).status, 206, 'playing session survives');
    assert.equal((await get(b.video, { range: 'bytes=0-999' }).catch(() => ({ status: 0 }))).status, 404, 'preload evicted');
  } finally { await app.close(); }
});

