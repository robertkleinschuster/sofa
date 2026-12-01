// Opening sessions with a fake SABR pump (no network): the open answer, start hints and the header
// parse of a resume, the track index, expiry, YouTube not answering, the breaker, pictures and oEmbed.
import test from 'node:test';
import assert from 'node:assert/strict';
import { mod, expectedBytes, fakePumps, get, sleep, until, json, must, nth } from './helpers.ts';
import type { OpenFailure } from '../../res/sofa-yt/lib/engineapi.ts';
import type { BlockState } from '../../res/sofa-yt/lib/breaker.ts';
import { ID, VINIT, base, VSEGS, V, info, MEDIA, CFG, setup, openJson } from './sessionfixture.ts';

const { PlaybackSession } = await mod('lib/session.ts');
const { describeFormats, pickVideo, pickAudio, audioTracks } = await mod('lib/formats.ts');
const { Breaker, MemoryBlocks } = await mod('lib/breaker.ts');

test('prefetch hint: /open starts pulling at the resume position before mpv connects', async () => {
  const { app, pumps } = await setup();
  try {
    const r = await openJson(app, `v=${ID}&start=600`);
    assert.ok(await until(() => pumps.log.starts.length > 0));
    assert.equal(nth(pumps.log.starts, 0).startMs, 600000);
    // header read is served from the hinted run (every run begins with the init segment)
    const h = await get(r.video, { range: `bytes=0-${VINIT.length - 1}` });
    assert.ok(h.body.equals(VINIT));
    // a failure says which runs started (flaked once under test-all load, 2026-11-07: 2 runs)
    const runs = (): string => JSON.stringify(pumps.log.starts);
    assert.equal(pumps.log.starts.length, 1, `no extra run for the header: ${runs()}`);
    const off = must(VSEGS.find((x) => x.startMs <= 600000 && 600000 < x.startMs + x.durationMs)).start;
    const b = await get(r.video, { range: `bytes=${off}-${off + 99999}` });
    assert.ok(b.body.equals(expectedBytes(VINIT, off, off + 100000)));
    // counted: runs with video. Once this video read is over (the test reads no audio), the combined
    // run is not needed any more and stops; if it had buffered less than LOW_MS of audio by then, the
    // audio hint (unconsumed) starts an audio-only run where that audio ends - correct, and timing-
    // dependent: under load (2026-11-07) the run had delivered two audio segments. Reproduced with
    // a 200-ms fake run and a pause before this check. mpv reads audio along with video, so in
    // playback the audio hint is consumed as well.
    const videoRuns = pumps.log.starts.filter((s) => s.video);
    assert.equal(videoRuns.length, 1, `resume position served by the prefetch run: ${runs()}`);
  } finally { await app.close(); }
});

test('startsAt: the player\'s start point starts pulling there before mpv seeks (no prefetch at open)', async () => {
  const { app, pumps } = await setup();
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);   // as Sofa opens: no prefetch
    assert.equal(pumps.log.starts.length, 0, 'open alone pulls nothing');
    assert.equal(app.engine.startsAt(r.sid, 600000), true);
    assert.ok(await until(() => pumps.log.starts.length > 0), 'a run starts at once');
    assert.equal(nth(pumps.log.starts, 0).startMs, 600000, 'at the start point');
    assert.equal(app.engine.startsAt('nope', 1000), false, 'unknown session');
  } finally { await app.close(); }
});

test('header parse with a start hint: init + the first Cluster ID at once, no run from 0 (mpv seeks next)', async () => {
  const { app, pumps } = await setup();
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    app.engine.startsAt(r.sid, 600000);
    // mpv's header parse: reads until the first cluster's ID, then seeks (here: the read is dropped)
    const h = await get(r.video, { range: 'bytes=0-', maxBytes: VINIT.length + 4, timeoutMs: 3000 });
    assert.ok(h.body.equals(Buffer.concat([VINIT, Buffer.from([0x1f, 0x43, 0xb6, 0x75])])), 'init + Cluster ID');
    await sleep(300);
    const runs = JSON.stringify(pumps.log.starts);
    assert.ok(pumps.log.starts.every((x) => x.startMs === 600000), `only the start point's run: ${runs}`);
  } finally { await app.close(); }
});

test('open: the answer names the track of its own audio URL (Sofa\'s store and downloads key on it)', async () => {
  // one audio language (most videos: no audio list - the track was missing, 2026-11-08) and two
  for (const [what, vi] of [['one audio language', base], ['two audio languages', info]] as const) {
    const { app } = await setup({ infos: { [ID]: vi } });
    try {
      const r = await openJson(app, `v=${ID}&prefetch=0`);
      const akey = decodeURIComponent(String(r.audio).split('/').pop()!);
      assert.ok(r.tracks.video, `${what}: video track`);
      assert.ok(r.tracks[akey], `${what}: the audio URL's track ${akey}: ${JSON.stringify(Object.keys(r.tracks))}`);
    } finally { await app.close(); }
  }
});

test('index: a track\'s Cues once its init arrived (Sofa\'s timeline maps stored bytes to time)', async () => {
  const { app } = await setup();
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    assert.deepEqual(app.engine.index(r.sid), {}, 'nothing before the init segment');
    app.engine.startsAt(r.sid, 0);
    await get(r.video, { range: 'bytes=0-', maxBytes: VINIT.length, timeoutMs: 3000 });
    const ix = app.engine.index(r.sid);
    const v = ix.video ?? [];
    assert.ok(v.length > 0, `video index: ${JSON.stringify(ix)}`);
    assert.ok(v.every((e, i) => i === 0 || (e.off > nth(v, i - 1).off && e.ms >= nth(v, i - 1).ms)), 'sorted by offset and time');
    assert.deepEqual(app.engine.index('nope'), {}, 'unknown session');
  } finally { await app.close(); }
});

test('header parse that waits for the first cluster anyway is served after PROBE_GRACE_MS (no hang)', async () => {
  const { app, pumps } = await setup({ cfg: { PROBE_GRACE_MS: 200 } });
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    app.engine.startsAt(r.sid, 600000);
    const first = must(VSEGS[0]);
    const h = await get(r.video, { range: `bytes=0-${first.start + first.length - 1}`, timeoutMs: 5000 });
    assert.ok(h.body.equals(expectedBytes(VINIT, 0, first.start + first.length)), 'the whole first cluster');
    assert.ok(pumps.log.starts.some((x) => x.startMs === 0), 'a run from 0 once the reader kept waiting');
  } finally { await app.close(); }
});

test('idle sessions expire; /close frees a session', async () => {
  const { app, pumps } = await setup({ appOpts: { idleMs: 150, sweepMs: 50 } });
  try {
    const r = await openJson(app, `v=${ID}&prefetch=0`);
    await get(r.video, { range: 'bytes=0-99999' });
    assert.ok(await until(async () => (await get(`${app.base}/s/${r.sid}/status`)).status === 404, 3000), 'expired');
    assert.ok(await until(() => pumps.log.live === 0, 2000), 'its pumps were stopped');
    const r2 = await openJson(app, `v=${ID}&prefetch=0`);
    assert.equal(json<{ closed: boolean }>((await get(`${app.base}/close?sid=${r2.sid}`)).body).closed, true);
    assert.equal((await get(r2.video)).status, 404);
  } finally { await app.close(); }
});

test('open: YouTube not answering is marked unanswered (the app then asks no one else), not bot', async () => {
  const { app } = await setup({ infos: { bbbbbbbbbbb: 'unanswered', [ID]: 'bot' } });
  try {
    const r = await openJson<OpenFailure>(app, 'v=bbbbbbbbbbb');
    assert.deepEqual([r.unanswered, r.bot], [true, false]);
    assert.equal((await openJson<OpenFailure>(app, `v=${ID}`)).unanswered, undefined, 'a bot check is an answer');
  } finally { await app.close(); }
});

test('breaker: bg=1 sends nothing while blocked; bot answers open it; live is refused', async () => {
  // as in the browser engine: the state in memory, every change reported to Sofa (which writes the file)
  const reported: BlockState[] = [];
  const blocks = new MemoryBlocks(null, (b) => reported.push(b));
  const breaker = new Breaker(blocks);
  const { app, youtube } = await setup({ breaker, infos: { [ID]: info, jNQXAC9IVRw: 'bot', aaaaaaaaaaa: 'live' } });
  try {
    const bot = await openJson<OpenFailure>(app, 'v=jNQXAC9IVRw');
    assert.equal(bot.bot, true);
    assert.ok(bot.blocked_until > Date.now() / 1000 + 3500, 'breaker opened (1 h)');
    const state = must(reported.at(-1));
    assert.deepEqual(Object.keys(state).sort(), ['backoff', 'until'], 'the state SFYTBreaker writes to its file');
    assert.equal(state.backoff, 3600);
    const before = youtube.requests;
    const bg = await openJson<OpenFailure>(app, `v=${ID}&bg=1`);
    assert.equal(bg.bot, true);
    assert.equal(youtube.requests, before, 'no request while blocked');
    const held = await openJson<OpenFailure>(app, `v=${ID}`);
    assert.equal(held.bot, true, 'right after the check even user playback waits');
    assert.equal(youtube.requests, before, 'no request into a fresh block');
    blocks.state = { ...state, until: state.until - 200 };   // Sofa: the check was 200 s ago (engine block())
    const fg = await openJson(app, `v=${ID}`);
    assert.ok(fg.sid, 'user playback tries again after the hold');
    const live = await openJson<OpenFailure>(app, 'v=aaaaaaaaaaa');
    assert.deepEqual([live.error, live.live], ['live', true]);
    breaker.note(false);
    const calm = must(reported.at(-1));
    assert.deepEqual([calm.backoff, calm.calm], [0, true], 'a success lifts the pause and is reported');
    assert.ok(calm.until > Date.now() / 1000 + 6 * 3600 - 60, 'the background stays calm for 6 h');
    const quiet = youtube.requests;
    assert.equal((await openJson<OpenFailure>(app, 'v=ccccccccccc&bg=1')).bot, true, 'calm: the background sends nothing (an uncached video)');
    assert.equal(youtube.requests, quiet);
    blocks.state = { ...calm };
    breaker.note(false);
    assert.deepEqual(reported.at(-1), calm, 'a success during the calm does not end it');
    await openJson(app, 'v=bbbbbbbbbbb');
    assert.equal(youtube.requests, quiet + 1, 'calm: user playback is not held (its player request goes out)');
    breaker.note(true);
    assert.equal(must(reported.at(-1)).backoff, 3600, 'a bot check in the calm starts at 1 h again');
  } finally { await app.close(); }
});

test('resume hint survives mpv probing the first cluster, is consumed at the resume position', async () => {
  const formats = describeFormats(info.formats);
  const s = new PlaybackSession({ info, formats, video: must(pickVideo(formats)), audio: must(pickAudio(formats)),
    startPump: () => ({ abort() {} }), cfg: CFG });
  try {
    s.video.file.add({ start: 0, buf: VINIT, init: true });
    s.hint(60000);
    const probe = { pos: V(0).start + 100 };
    s.video.readers.add(probe);
    assert.ok(s.video.demands(Date.now()).some((d) => d.off === null && d.ms === 60000), 'probe at 0 keeps the hint');
    s.video.readers.delete(probe);
    s.video.readers.add({ pos: V(10).start + 5 }); // 60 s
    s.video.demands(Date.now());
    assert.equal(s.video.hint, null, 'consumed by the reader at the resume position');
  } finally { s.close('test'); }
});

test('header parse of a resume whose init came from Sofa\'s store: no run from 0 within the grace (the init end from the format)', () => {
  const formats = describeFormats(info.formats);
  const s = new PlaybackSession({ info, formats, video: must(pickVideo(formats)), audio: must(pickAudio(formats)),
    startPump: () => ({ abort() {} }), cfg: CFG });
  try {
    // no init through the session: the native layer served [0, init end) from disk
    assert.equal(s.video.file.init, null);
    assert.equal(s.video.initEnd, VINIT.length, 'the init end from the format\'s indexRange');
    s.hint(60000);
    const now = Date.now();
    for (const pos of [VINIT.length, VINIT.length + 4]) {
      const probe = { pos, since: now, movedAt: now };
      s.video.readers.add(probe);
      const ds = s.video.demands(now);
      assert.deepEqual(ds.map((d) => [d.off, d.ms]), [[null, 60000]], `a probe at ${pos}: only the resume hint, no demand at 0: ${JSON.stringify(ds)}`);
      assert.ok(s.video.demands(now + s.cfg.PROBE_GRACE_MS).some((d) => d.off === pos), 'served once it waited the grace');
      s.video.readers.delete(probe);
    }
    s.video.readers.add({ pos: VINIT.length + 5, since: now, movedAt: now });
    assert.ok(s.video.demands(now).some((d) => d.off === VINIT.length + 5), 'a read past the Cluster ID is media: a demand');
  } finally { s.close('test'); }
});

test('a request left open by the header parse is no demand once the player reads at the resume position', () => {
  const pumps = fakePumps(MEDIA, { stall: true });
  const formats = describeFormats(info.formats);
  const s = new PlaybackSession({ info, formats, video: must(pickVideo(formats)), audio: must(pickAudio(formats)),
    audioChoices: audioTracks(formats).map((t) => t.format), startPump: (o) => pumps.start(info, formats, o), cfg: CFG });
  try {
    s.video.file.add({ start: 0, buf: VINIT, init: true });
    const now = Date.now();
    s.video.readers.add({ pos: VINIT.length + 4, since: now - 500, movedAt: now - 500 });   // parked after the first Cluster ID
    s.video.readers.add({ pos: V(10).start, since: now, movedAt: now });                     // the seek to the resume position
    const ms = s.video.demands(now).map((d) => d.ms);
    assert.deepEqual(ms, [V(10).startMs], `only the resume position: ${JSON.stringify(ms)}`);
    const p = must(s.startPump(s.video, V(10).startMs, now));
    p.frontier.set(s.video, V(10).startMs + 5000);
    assert.equal(s.ranAhead(p, now), false, 'the run at the resume position is not ahead of the reader');
    // between two of mpv's 1 MiB requests: the newest ended, the next one follows in a few ms
    for (const r of [...s.video.readers]) if (r.pos === V(10).start) s.video.readers.delete(r);
    s.video.latestRequestAt = now; s.video.lastPos = V(10).start; s.video.lastReadAt = now;
    const gap = s.video.demands(now);
    assert.deepEqual(gap.map((d) => [d.ms, !!d.linger]), [[V(10).startMs, true]], `the gap lingers at the resume position: ${JSON.stringify(gap)}`);
    assert.equal(s.ranAhead(p, now), false, 'not ahead in the gap between two requests either');
  } finally { s.close('test'); }
});
test('image: YouTube pictures through the page fetch, only their hosts, no player request', async () => {
  const asked: string[] = [];
  const pageFetch = (async (u: URL | string) => {
    asked.push(String(u));
    if (String(u).includes('offline')) throw new TypeError('NetworkError');
    if (String(u).includes('gone')) return new Response('', { status: 404 });
    return new Response(new Uint8Array([0xff, 0xd8, 0xff]), { status: 200, headers: { 'content-type': 'image/jpeg' } });
  }) as typeof fetch;
  const { app, youtube } = await setup({ appOpts: { pageFetch } });
  try {
    const r = await app.engine.image(`https://i.ytimg.com/vi/${ID}/hqdefault.jpg`);
    assert.equal(r.mimeType, 'image/jpeg');
    assert.deepEqual([...r.bytes], [0xff, 0xd8, 0xff]);
    await app.engine.image('https://yt3.ggpht.com/abc=s88-c-k');
    await app.engine.image('https://yt3.googleusercontent.com/abc=s88');
    assert.equal(asked.length, 3);
    const status = (p: Promise<unknown>) => p.then(() => 0, (e: { status?: number }) => e.status ?? -1);
    assert.equal(await status(app.engine.image('https://i.ytimg.com/vi/gone/hqdefault.jpg')), 404, 'the host\'s status');
    assert.equal(await status(app.engine.image('https://i.ytimg.com/vi/offline/x.jpg')), 502, 'no answer');
    assert.equal(await status(app.engine.image('https://www.youtube.com/watch?v=x')), 400, 'not a picture host');
    assert.equal(await status(app.engine.image('https://example.com/i.ytimg.com.jpg')), 400, 'another host');
    assert.equal(await status(app.engine.image('http://i.ytimg.com/vi/x/a.jpg')), 400, 'https only');
    assert.equal(asked.length, 5, 'refused hosts are never fetched');
    assert.equal(youtube.requests, 0, 'never a player request');
  } finally { await app.close(); }
});

test('oembed: the uploader\'s own title and channel (lists and watch page are translated), nothing else on errors', async () => {
  const pageFetch = (async (u: URL | string) => {
    const s = String(u);
    if (s.includes('gone0000000')) return new Response('Not Found', { status: 404 });
    if (s.includes('garbled0000')) return new Response('<html>', { status: 200 });
    return new Response(JSON.stringify({ title: 'Why does a loose gas cap turn on the check engine light?', author_name: 'Technology Connections', type: 'video' }), { status: 200 });
  }) as typeof fetch;
  const { app, youtube } = await setup({ appOpts: { pageFetch } });
  try {
    assert.deepEqual(await app.engine.oembed(ID), { status: 200, title: 'Why does a loose gas cap turn on the check engine light?', author: 'Technology Connections' });
    assert.deepEqual(await app.engine.oembed('gone0000000'), { status: 404 });
    const status = (p: Promise<unknown>) => p.then(() => 0, (e: { status?: number }) => e.status ?? -1);
    assert.equal(await status(app.engine.oembed('garbled0000')), 502, 'an unreadable answer is an error, not a title');
    assert.equal(await status(app.engine.oembed('../x')), 400);
    assert.equal(youtube.requests, 0, 'never a player request');
  } finally { await app.close(); }
});

test('availability: the oEmbed status through the page fetch, no player request', async () => {
  const asked: string[] = [];
  const pageFetch = (async (u: URL | string) => {
    asked.push(String(u));
    if (String(u).includes('offline0000')) throw new TypeError('NetworkError');
    return new Response('', { status: String(u).includes('gone0000000') ? 404 : 200 });
  }) as typeof fetch;
  const { app, youtube } = await setup({ appOpts: { pageFetch } });
  try {
    assert.equal(await app.engine.availability(ID), 200);
    assert.equal(await app.engine.availability('gone0000000'), 404);
    assert.equal(nth(asked, 0), `https://www.youtube.com/oembed?format=json&url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3D${ID}`);
    const status = (p: Promise<unknown>) => p.then(() => 0, (e: { status?: number }) => e.status ?? -1);
    assert.equal(await status(app.engine.availability('offline0000')), 502, 'no answer: unknown, not gone');
    assert.equal(await status(app.engine.availability('../x')), 400);
    assert.equal(youtube.requests, 0, 'never a player request');
  } finally { await app.close(); }
});
