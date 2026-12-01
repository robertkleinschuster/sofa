// Lives, post-live DVR and upcoming streams (docs/sofa-yt.md "Lives", history). Fixtures: the WEB player
// response of a running 24/7 live (DW News, LuKwFajn37U, recorded 2026-11-05, trimmed, IPs and
// signatures replaced) plus its master and one variant playlist. Upcoming / offline / post-live
// responses are synthetic variations of it (field names as yt-dlp / youtubei.js read them).
// No network: playlist fetches go to a fake fetch.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { mod, FIX, fixturePlayer, json, must, nth, startApp, until, ytError, noSessions } from './helpers.ts';
import { MemoryStore } from '../../res/sofa-yt/lib/store.ts';
import type { FakeStart } from './helpers.ts';
import type { EngineYouTube, LiveAnswer, OpenFailure } from '../../res/sofa-yt/lib/engineapi.ts';
import type { LiveStatus, PlaylistFetch } from '../../res/sofa-yt/lib/hls.ts';
import type { RawPlayerResponse } from '../../res/sofa-yt/lib/ytraw.ts';
import type { HlsInfo, VideoInfo, YouTubeErrorFlags } from '../../res/sofa-yt/lib/playerinfo.ts';


const hls = await mod('lib/hls.ts');
const { YouTube } = await mod('lib/youtube.ts');
const { classifyPlayer, publishedOf } = await mod('lib/playerinfo.ts');

const LIVE = 'LuKwFajn37U';
const rawLive = (): RawPlayerResponse => json<RawPlayerResponse>(fs.readFileSync(path.join(FIX, `player-${LIVE}-live.json`), 'utf8'));
const MASTER = fs.readFileSync(path.join(FIX, `${LIVE}-master.m3u8`), 'utf8');
const VARIANT = fs.readFileSync(path.join(FIX, `${LIVE}-variant.m3u8`), 'utf8');
const N_RAW = 'dBVzFUDqFqWSznjiZg';
const N_SOLVED = 'Y4kBFwVlETpG5g';   // recorded transform of player ef321720

function upcomingRaw(start = Math.floor(Date.now() / 1000) + 7200): RawPlayerResponse {
  const r = rawLive();
  r.playabilityStatus = { status: 'LIVE_STREAM_OFFLINE', reason: 'This live event will begin in 2 hours.',
    liveStreamability: { liveStreamabilityRenderer: { videoId: LIVE, offlineSlate: { liveStreamOfflineSlateRenderer: { scheduledStartTime: String(start) } } } } };
  r.videoDetails = { ...r.videoDetails, isLive: false, isUpcoming: true };
  delete r.streamingData;
  return r;
}

// ---- pure helpers ---------------------------------------------------------------------------

test('publishedOf: exact publication time from the microformat (offset honoured), null without one', () => {
  const at = (mf: Record<string, string>) => publishedOf({ microformat: { playerMicroformatRenderer: mf } } as RawPlayerResponse);
  assert.equal(at({ publishDate: '2019-01-09T06:03:03-08:00' }), 1547042583);
  assert.equal(at({ uploadDate: '2026-10-24T23:45:10+00:00' }), 1792885510);
  assert.equal(at({}), null);
  assert.equal(publishedOf(null), null);
});

test('classifyPlayer: live, post-live DVR, upcoming (slate and premiere), offline, VOD, error', () => {
  assert.equal(classifyPlayer(rawLive()).kind, 'live');
  const pl = rawLive(); pl.videoDetails = { ...pl.videoDetails, isLive: false, isPostLiveDvr: true, lengthSeconds: '5400' };
  assert.equal(classifyPlayer(pl).kind, 'postlive');
  const start = Math.floor(Date.now() / 1000) + 7200;
  assert.deepEqual(classifyPlayer(upcomingRaw(start)), { kind: 'upcoming', startTime: start });
  // premiere: status OK, isUpcoming, start time only in the microformat
  const prem = rawLive(); prem.videoDetails = { ...prem.videoDetails, isLive: false, isUpcoming: true };
  must(must(prem.microformat).playerMicroformatRenderer).liveBroadcastDetails = { isLiveNow: false, startTimestamp: new Date(start * 1000).toISOString() };
  assert.deepEqual(classifyPlayer(prem), { kind: 'upcoming', startTime: start });
  const off = rawLive(); off.playabilityStatus = { status: 'LIVE_STREAM_OFFLINE', reason: 'offline' }; must(off.videoDetails).isLive = false;
  off.microformat = {};
  assert.equal(classifyPlayer(off).kind, 'offline');
  assert.equal(classifyPlayer({ playabilityStatus: { status: 'OK' }, ...fixturePlayer('OzCYsIrrRyw') }).kind, 'vod');
  assert.equal(classifyPlayer({ playabilityStatus: { status: 'UNPLAYABLE' } }).kind, 'error');
});

test('prepareManifestUrl: solves the path n and adds the PO token before /file/index.m3u8', async () => {
  const u = must(rawLive().streamingData?.hlsManifestUrl);
  assert.equal(hls.pathN(u), N_RAW);
  const out = await hls.prepareManifestUrl(u, { solve: async (n) => (n === N_RAW ? N_SOLVED : null), poToken: 'TOK-en_1' });
  assert.ok(out.includes(`/n/${N_SOLVED}/`) && !out.includes(N_RAW));
  assert.ok(out.endsWith('/pot/TOK-en_1/file/index.m3u8'), out.slice(-60));
  assert.equal(hls.pathExpire(out), 1793887394);
  await assert.rejects(hls.prepareManifestUrl(u, { solve: async (n) => n }), /not solved/);
  // no n in the path: untouched apart from the token
  assert.equal(await hls.prepareManifestUrl('https://m.example/api/x/file/index.m3u8', {}), 'https://m.example/api/x/file/index.m3u8');
});

test('parseMaster + pickVariant on the recorded master playlist', () => {
  const v = hls.parseMaster(MASTER, 'https://manifest.googlevideo.com/x/index.m3u8');
  assert.deepEqual(v.map((x) => x.itag), [91, 92, 93, 94, 300, 301]);
  assert.deepEqual(v.map((x) => x.height), [144, 240, 360, 480, 720, 1080]);
  assert.equal(hls.pickVariant(v, 1080)?.itag, 301);
  assert.equal(hls.pickVariant(v, 720)?.itag, 300);
  assert.equal(hls.pickVariant(v, 100)?.itag, 91);           // nothing fits: the smallest
  assert.equal(hls.pickVariant(v, 1080, 94)?.itag, 94);      // renewal keeps the chosen itag
  assert.equal(hls.codecShort(nth(v, 5).codecs), 'avc1');
  assert.ok(v.every((x) => x.url.startsWith('https://manifest.googlevideo.com/api/manifest/hls_playlist/')));
});

test('localize: segment and MAP URIs become local ones, numbered per absolute upstream URL, extension kept', () => {
  const t = '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:5.0,\nseg/1.ts\n#EXTINF:5.0,\nhttps://other/2.ts\n#EXTINF:5.0,\nhttps://other/x\n';
  const seen: string[] = [];
  const remember = (u: string): number => { const i = seen.indexOf(u); if (i >= 0) return i + 1; seen.push(u); return seen.length; };
  const out = hls.localize(t, 'https://h.example/a/b/index.m3u8', remember, (n, ext) => `http://l/s/x/seg/${n}.${ext}`);
  assert.deepEqual(seen, ['https://h.example/a/b/init.mp4', 'https://h.example/a/b/seg/1.ts', 'https://other/2.ts', 'https://other/x']);
  assert.match(out, /URI="http:\/\/l\/s\/x\/seg\/1\.mp4"/);
  assert.deepEqual(out.split('\n').filter((l) => l && !l.startsWith('#')), ['http://l/s/x/seg/2.ts', 'http://l/s/x/seg/3.ts', 'http://l/s/x/seg/4.ts']);
  hls.localize(t, 'https://h.example/a/b/index.m3u8', remember, () => '');
  assert.equal(seen.length, 4, 'a reload keeps the numbers');
});

// ---- youtube.ts: player request -> live info / upcoming ------------------------------------

type Innertube = Awaited<ReturnType<InstanceType<typeof YouTube>['session']>>;

/** YouTube whose Innertube session is a stand-in answering /player with the given raw responses. */
function makeYouTube(raws: RawPlayerResponse[]) {
  const notes: boolean[] = [];
  const player = {
    player_id: 'ef321720', signature_timestamp: 20759,
    async decipher(url: string) { const u = new URL(url); if (u.searchParams.get('n') === N_RAW) u.searchParams.set('n', N_SOLVED); return u.toString(); },
  };
  class StubbedYouTube extends YouTube {
    requests = 0;
    notes = notes;
    override async session(): Promise<Innertube> {
      // only what request() reads of an Innertube session
      const stub = {
        session: { player, context: { client: { clientVersion: '2.20261030.02.00' } } },
        actions: { execute: async () => { this.requests++; return { data: raws.shift() }; } },
      };
      return stub as unknown as Innertube;
    }
  }
  return new StubbedYouTube({ store: new MemoryStore(), sessions: noSessions, breaker: { blockedUntil: () => 0, heldUntil: () => 0, note: (b) => { notes.push(b); } },
    po: { mintString: async () => 'POTOKEN' } });
}

/** The info as a live/post-live one (fails the test otherwise). */
function hlsOf(i: VideoInfo): HlsInfo {
  assert.ok(i.kind === 'hls', `not an HLS info: ${JSON.stringify(i).slice(0, 200)}`);
  return i;
}

type YtErr = Error & YouTubeErrorFlags;

test('a live player response becomes an HLS info (n solved with the request player, token in the path), cached', async (t) => {
  // the recorded URL expires at a fixed time (1793887394): run "an hour before" it, not at the wall clock
  t.mock.method(Date, 'now', () => (1793887394 - 3600) * 1000);
  const yt = makeYouTube([rawLive()]);
  const { info: i, cached } = await yt.info(LIVE);
  const info = hlsOf(i);
  assert.equal(cached, false);
  assert.equal(info.kind, 'hls');
  assert.equal(info.live, true);
  assert.equal(info.durationMs, 0);
  assert.ok(info.hlsUrl.includes(`/n/${N_SOLVED}/`) && info.hlsUrl.includes('/pot/POTOKEN/file/index.m3u8'));
  assert.equal(info.expires, 1793887394);
  assert.deepEqual(yt.notes, [false]);
  // reopening within the URL's lifetime costs no request
  assert.equal((await yt.info(LIVE)).cached, true);
  assert.equal(yt.requests, 1);
});

test('post-live DVR: HLS info with the recording duration, live=false', async () => {
  const r = rawLive(); r.videoDetails = { ...r.videoDetails, isLive: false, isPostLiveDvr: true, lengthSeconds: '5400' };
  const yt = makeYouTube([r]);
  const info = hlsOf((await yt.info(LIVE)).info);
  assert.equal(info.kind, 'hls');
  assert.equal(info.live, false);
  assert.equal(info.postLiveDvr, true);
  assert.equal(info.durationMs, 5400000);
});

test('live without an HLS manifest: live error (Sofa reports it)', async () => {
  const r = rawLive(); delete must(r.streamingData).hlsManifestUrl;
  const yt = makeYouTube([r]);
  await assert.rejects(yt.info(LIVE), (e: YtErr) => e.live === true && !e.upcoming && /without HLS/.test(e.message));
});

test('upcoming: error with start time, no breaker hit, repeated opens within 60 s send nothing', async () => {
  const start = Math.floor(Date.now() / 1000) + 3600;
  const yt = makeYouTube([upcomingRaw(start), upcomingRaw(start)]);
  await assert.rejects(yt.info(LIVE), (e: YtErr) => e.upcoming === true && e.live === true && e.startTime === start && e.message === 'upcoming');
  await assert.rejects(yt.info(LIVE), (e: YtErr) => e.upcoming === true);
  assert.equal(yt.requests, 1);
  assert.deepEqual(yt.notes, [false]);
  assert.equal(yt.cached(LIVE), null);   // never cached on disk
});

// ---- app: /open + live.m3u8 proxy ---------------------------------------------------------------

function liveInfo(over: Partial<HlsInfo> = {}): HlsInfo {
  return { id: LIVE, kind: 'hls', live: true, postLiveDvr: false, title: 'DW News', author: '', durationMs: 0,
    expires: Math.floor(Date.now() / 1000) + 6 * 3600, hlsUrl: 'https://manifest.googlevideo.com/api/manifest/hls_variant/v1/file/index.m3u8',
    clientName: 1, clientVersion: '2.0', playerId: 'test', captions: null, endscreen: [], fetchedAt: Math.floor(Date.now() / 1000), ...over };
}

/** Fake upstream: master + variant playlists, scripted failures. */
interface Upstream {
  master: number;
  variant: number;
  failVariant: number[];
  variantBody: string;
  masterStatus: number;
  lastHeaders: Record<string, string> | null;
  segments: string[];
  fetch: PlaylistFetch;
}

function fakeUpstream({ variant = VARIANT } = {}): Upstream {
  const f: Upstream = { master: 0, variant: 0, failVariant: [], variantBody: variant, masterStatus: 200, lastHeaders: null, segments: [],
    fetch: () => Promise.reject(new Error('set below')) };
  // a function with its own `this`, like the browser's fetch: it must be called without one
  f.fetch = async function (this: unknown, url, opts) {
    if (this !== undefined && this !== globalThis) throw new TypeError("'fetch' called on an object that does not implement interface Window.");
    f.lastHeaders = (opts as { headers?: Record<string, string> }).headers ?? null;
    const u = String(url);
    const mk = (status: number, body: string) => ({ ok: status < 300, status, url: u, text: async () => body,
      arrayBuffer: async () => new TextEncoder().encode(body).buffer as ArrayBuffer, headers: { get: () => 'video/mp2t' } });
    if (u.includes('/videoplayback/')) { f.segments.push(u); return mk(200, `segment ${u.length}`); }
    if (u.includes('/hls_variant/')) { f.master++; return f.masterStatus === 200 ? mk(200, MASTER) : mk(f.masterStatus, ''); }
    if (u.includes('/hls_playlist/')) {
      f.variant++;
      const st = f.failVariant.shift();
      if (st) return mk(st, 'nope');
      return mk(200, f.variantBody);
    }
    return mk(404, '');
  };
  return f;
}

type FakeYT = EngineYouTube & { requests: number; refreshes: number; forgotten: number };

function fakeYT(info: VideoInfo, { refreshInfo }: { refreshInfo?: () => VideoInfo } = {}): FakeYT {
  const y: FakeYT = {
    requests: 0, refreshes: 0, forgotten: 0, sessionState: 'ready',
    async info() { y.requests++; return { info, cached: y.requests > 1 }; },
    async refresh() { y.refreshes++; if (!refreshInfo) throw new Error('reload limit reached'); return refreshInfo(); },
    forget() { y.forgotten++; },
  };
  return y;
}

const breaker = { blockedUntil: () => 0, heldUntil: () => 0, note() {} };
const noPump: FakeStart = () => { throw new Error('no SABR for lives'); };
/** GET a JSON answer of the media server (mediaserver.ts) (the test states its shape). */
const j = async <T = LiveAnswer>(url: string): Promise<T> => (await fetch(url)).json() as Promise<T>;

test('/open of a live: local HLS playlist URL, live flag, chosen variant; playlist and segments through the engine', async () => {
  const up = fakeUpstream();
  const yt = fakeYT(liveInfo());
  const app = await startApp({ youtube: yt, po: {}, breaker, startPump: noPump, fetchFn: up.fetch });
  try {
    const r = await j<LiveAnswer & { error?: string; video?: string }>(`${app.base}/open?v=${LIVE}&maxHeight=720`);
    assert.equal(r.error, undefined, JSON.stringify(r));
    assert.equal(r.live, true);
    assert.equal(r.hls, `${app.base}/s/${r.sid}/live.m3u8`);
    assert.equal(r.video, undefined);   // not a DASH pair: Sofa opens `hls` directly
    assert.equal(r.height, 720); assert.equal(r.fps, 60); assert.equal(r.vitag, 300); assert.equal(r.vcodec, 'avc1'); assert.equal(r.acodec, 'mp4a');
    assert.equal(up.master, 1);
    const res = await fetch(r.hls);
    assert.equal(res.status, 200);
    assert.match(res.headers.get('content-type') ?? '', /mpegurl/);
    const body = await res.text();
    assert.ok(body.startsWith('#EXTM3U'));
    const segs = body.split('\n').filter((l) => l && !l.startsWith('#'));
    assert.equal(segs.length, 6);
    // every segment from the engine (one client, NOTES "YouTube client goals"): local URLs, upstream extension
    assert.ok(segs.every((l, i) => l === `${app.base}/s/${r.sid}/seg/${i + 1}.ts`), `local segment URLs: ${segs[0]}`);
    assert.equal(up.lastHeaders, null, 'no headers of our own: the browser sends its own (a custom one meant a CORS preflight)');
    const seg = await fetch(must(segs[1]));
    assert.equal(seg.status, 200);
    assert.equal(seg.headers.get('content-type'), 'video/mp2t');
    assert.match(await seg.text(), /^segment \d+$/);
    assert.equal(up.segments.length, 1);
    assert.ok(must(up.segments[0]).includes('googlevideo.com/videoplayback/'), 'the second playlist entry, fetched upstream');
    assert.equal((await fetch(`${app.base}/s/${r.sid}/seg/999.ts`)).status, 404, 'only segments the playlist named');
    // micro cache: an immediate second read does not hit upstream again
    await fetch(r.hls).then((x) => x.text());
    assert.equal(up.variant, 1);
    const st = await j<LiveStatus>(`${app.base}/s/${r.sid}/status`);
    assert.equal(st.kind, 'hls'); assert.equal(st.ended, false); assert.equal(st.variant?.itag, 300);
    // a second /open reuses the session
    const r2 = await j(`${app.base}/open?v=${LIVE}&maxHeight=720`);
    assert.equal(r2.sid, r.sid); assert.equal(r2.reused, true);
    // DASH routes do not exist for a live session
    assert.equal((await fetch(`${app.base}/s/${r.sid}/video`)).status, 404);
  } finally { await app.close(); }
});

test('rejected variant playlist (403): one guarded renewal, same itag, then served', async () => {
  const up = fakeUpstream();
  up.failVariant = [403];
  const info = liveInfo();
  const yt = fakeYT(info, { refreshInfo: () => ({ ...info, hlsUrl: info.hlsUrl.replace('/v1/', '/v2/'), expires: info.expires + 3600 }) });
  const app = await startApp({ youtube: yt, po: {}, breaker, startPump: noPump, fetchFn: up.fetch });
  try {
    const r = await j(`${app.base}/open?v=${LIVE}&maxHeight=480`);
    const res = await fetch(r.hls);
    assert.equal(res.status, 200);
    await res.text();
    assert.equal(yt.refreshes, 1);
    assert.equal(up.master, 2);
    const st = await j<LiveStatus>(`${app.base}/s/${r.sid}/status`);
    assert.equal(st.renewals, 1); assert.equal(st.variant?.itag, 94); assert.equal(st.failures, 0);
  } finally { await app.close(); }
});

test('URL about to expire: renewed before fetching the playlist', async () => {
  const up = fakeUpstream();
  const info = liveInfo({ expires: Math.floor(Date.now() / 1000) + 120 });
  const yt = fakeYT(info, { refreshInfo: () => ({ ...info, expires: Math.floor(Date.now() / 1000) + 6 * 3600 }) });
  const app = await startApp({ youtube: yt, po: {}, breaker, startPump: noPump, fetchFn: up.fetch });
  try {
    const r = await j(`${app.base}/open?v=${LIVE}`);
    assert.equal((await fetch(r.hls)).status, 200);
    assert.equal(yt.refreshes, 1);
  } finally { await app.close(); }
});

test('a refused early renewal does not break a still valid URL and is not retried on every reload', async () => {
  const up = fakeUpstream();
  const yt = fakeYT(liveInfo({ expires: Math.floor(Date.now() / 1000) + 120 }));   // refresh throws (limit)
  const app = await startApp({ youtube: yt, po: {}, breaker, startPump: noPump, fetchFn: up.fetch, liveCfg: { MICRO_CACHE_MS: 0 } });
  try {
    const r = await j(`${app.base}/open?v=${LIVE}`);
    for (let i = 0; i < 3; i++) assert.equal((await fetch(r.hls)).status, 200);
    assert.equal(yt.refreshes, 1);
  } finally { await app.close(); }
});

test('upstream keeps failing: 502 per failed reload, session failed (503) after 3, no request storm', async () => {
  const up = fakeUpstream();
  up.failVariant = [500, 500, 500, 500];
  const yt = fakeYT(liveInfo());
  const app = await startApp({ youtube: yt, po: {}, breaker, startPump: noPump, fetchFn: up.fetch, liveCfg: { MICRO_CACHE_MS: 0 } });
  try {
    const r = await j(`${app.base}/open?v=${LIVE}`);
    assert.equal((await fetch(r.hls)).status, 502);
    assert.equal((await fetch(r.hls)).status, 502);
    assert.equal((await fetch(r.hls)).status, 503);
    assert.equal((await fetch(r.hls)).status, 503);
    assert.equal(up.variant, 3);
    assert.equal(yt.refreshes, 0);   // 5xx is no reason for a player request
  } finally { await app.close(); }
});

test('broadcast ended (EXT-X-ENDLIST) is reported in /status', async () => {
  const up = fakeUpstream({ variant: `${VARIANT.trimEnd()}\n#EXT-X-ENDLIST\n` });
  const app = await startApp({ youtube: fakeYT(liveInfo()), po: {}, breaker, startPump: noPump, fetchFn: up.fetch });
  try {
    const r = await j(`${app.base}/open?v=${LIVE}`);
    assert.match(await (await fetch(r.hls)).text(), /#EXT-X-ENDLIST/);
    assert.equal((await j<LiveStatus>(`${app.base}/s/${r.sid}/status`)).ended, true);
  } finally { await app.close(); }
});

test('unusable manifest at /open: live error, cached URL forgotten, no session', async () => {
  const up = fakeUpstream();
  up.masterStatus = 403;
  const yt = fakeYT(liveInfo());
  const app = await startApp({ youtube: yt, po: {}, breaker, startPump: noPump, fetchFn: up.fetch });
  try {
    await j(`${app.base}/open?v=${LIVE}`);            // first open: "player request"
    const r = await j<OpenFailure>(`${app.base}/open?v=${LIVE}`);  // second: from cache
    assert.equal(r.live, true); assert.match(r.error, /HLS manifest unavailable: HTTP 403/);
    assert.equal(yt.forgotten, 1);
    assert.equal(app.engine.sessions.size, 0);
  } finally { await app.close(); }
});

test('post-live DVR opens as a seekable HLS recording (live=false, duration)', async () => {
  const up = fakeUpstream({ variant: `${VARIANT.trimEnd()}\n#EXT-X-ENDLIST\n` });
  const app = await startApp({ youtube: fakeYT(liveInfo({ live: false, postLiveDvr: true, durationMs: 5400000 })), po: {}, breaker, startPump: noPump, fetchFn: up.fetch });
  try {
    const r = await j(`${app.base}/open?v=${LIVE}`);
    assert.equal(r.live, false); assert.equal(r.postLiveDvr, true); assert.equal(r.duration, 5400);
    assert.ok(r.hls);
  } finally { await app.close(); }
});

test('background opens (downloads) of lives are refused with live:true', async () => {
  const app = await startApp({ youtube: fakeYT(liveInfo()), po: {}, breaker, startPump: noPump, fetchFn: fakeUpstream().fetch });
  try {
    const r = await j<OpenFailure>(`${app.base}/open?v=${LIVE}&bg=1`);
    assert.equal(r.live, true); assert.equal(r.error, 'live');
    assert.equal(app.engine.sessions.size, 0);
  } finally { await app.close(); }
});

test('/open of an upcoming stream: error upcoming with the start time', async () => {
  const start = Math.floor(Date.now() / 1000) + 3600;
  const yt: Pick<EngineYouTube, 'info' | 'sessionState'> = { sessionState: 'ready', async info() { throw ytError('upcoming', { live: true, upcoming: true, startTime: start }); } };
  const app = await startApp({ youtube: yt, po: {}, breaker, startPump: noPump });
  try {
    const r = await j<OpenFailure>(`${app.base}/open?v=${LIVE}`);
    assert.deepEqual({ error: r.error, live: r.live, upcoming: r.upcoming, startTime: r.startTime, bot: r.bot }, { error: 'upcoming', live: true, upcoming: true, startTime: start, bot: false });
  } finally { await app.close(); }
});

test('idle live sessions expire like VOD sessions', async () => {
  const app = await startApp({ youtube: fakeYT(liveInfo()), po: {}, breaker, startPump: noPump, fetchFn: fakeUpstream().fetch, idleMs: 50, sweepMs: 20 });
  try {
    // the open's answer proves the session existed; a size check right after it raced the 50 ms
    // idle window under test-all load (2026-11-07) - wait for the sweep instead
    const r = await j<{ sid: string }>(`${app.base}/open?v=${LIVE}`);
    assert.ok(r.sid);
    assert.ok(await until(() => app.engine.sessions.size === 0), 'the idle session is swept');
    assert.equal((await fetch(`${app.base}/s/${r.sid}/live.m3u8`)).status, 404);
  } finally { await app.close(); }
});
