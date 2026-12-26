// What tools/test-api does with the dev instance, step by step - every operation of the contract as a
// client uses it, and the wrong uses that have a documented answer (their error codes).

import { mkdirSync, statSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import type { Answer, Call } from './client.ts';

export interface Tools {
  api: (path: string, opts?: Omit<Call, 'path'>) => Promise<Answer>;
  check: (m: string, cond: boolean, got?: unknown) => void;
  ok: (m: string) => void; bad: (m: string) => void; note: (m: string) => void;
  sleep: (ms: number) => Promise<void>;
  waitLog: (re: RegExp, ms?: number, from?: number) => Promise<RegExpMatchArray>;
  items: (page: Answer) => (Record<string, unknown> & { d?: Record<string, unknown>; id?: string })[];
  itemOf: (page: Answer, id: string) => Record<string, unknown>;
  log: () => string;
  name: string; port: number; data: string;
}
export interface State { img: string }

const V1 = '/api/v1';
const codeOf = (a: Answer): unknown => a.json?.code;

async function until<T>(t: Tools, what: string, f: () => Promise<T | null | undefined | false>, ms = 30_000): Promise<T> {
  const deadline = Date.now() + ms;
  for (;;) {
    const v = await f();
    if (v) return v;
    if (Date.now() > deadline) throw new Error(`${what}: not within ${ms / 1000} s`);
    await t.sleep(250);
  }
}

export async function scenario(t: Tools): Promise<State> {
  const { api, check } = t;
  console.log('==> connect: discover, hello, who may (the tailnet\'s word)');
  const disc = await api('/discover', { plain: true });
  check('discover: the full name for the short one (plain HTTP)', disc.status === 200 && disc.json?.host === t.name && disc.json?.port === t.port, disc.json);
  const hello = await api(`${V1}/hello`);
  check('hello: the API versions and features', hello.json?.api?.version === 1 && hello.json?.api?.min === 1 && hello.json?.features?.includes('session-formats'), hello.json);
  check('hello: the owner\'s device may, by its tailnet name', hello.json?.allowed === true && hello.json?.device === 'iphone-von-test', hello.json);
  const v2 = await api('/api/v2/hello');
  check('an unknown API version: 404 unsupported_version', v2.status === 404 && codeOf(v2) === 'unsupported_version', v2.json);
  check('the unversioned paths are gone', (await api('/api/hello', { offContract: true })).status === 404);
  const strangerHello = await api(`${V1}/hello`, { from: '::1' });
  check('hello: another person\'s device may not, and hears why', strangerHello.json?.allowed === false && String(strangerHello.json?.refusal).includes('me@test'), strangerHello.json);
  // every route but hello refuses a device that may not
  const refused: Answer[] = [];
  for (const path of ['info', 'home', 'app/example', `page/${'0'.repeat(32)}`, `more/${'0'.repeat(32)}`, 'show?ref=x', 'search?app=example', 'suggest?app=example&q=x', 'status', 'tv/ambient'])
    refused.push(await api(`${V1}/${path}`, { from: '::1' }));
  for (const [path, json] of [['play', { item: { id: 'x' } }], [`stream/${'0'.repeat(32)}`, { state: 'paused' }], ['state', { item: { id: 'x' } }],
    ['tv/play', { item: { id: 'x' } }], ['tv/control', { action: 'pause' }], ['tv/remote', { key: 'up' }]] as const) refused.push(await api(`${V1}/${path}`, { json, from: '::1' }));
  check('another person\'s device: 403 not_allowed everywhere but hello', refused.every((a) => a.status === 403 && codeOf(a) === 'not_allowed'), refused.map((a) => a.status));
  check('a device that may is remembered for the TV\'s list', /web: a new device: iphone-von-test \(nTest\)/.test(t.log()));
  const unknown = await api(`${V1}/nothing-here`, { offContract: true });
  check('an unknown route: 404 not_found', unknown.status === 404 && codeOf(unknown) === 'not_found', unknown.json);

  console.log('==> the iOS app\'s install page (not the API: open in the tailnet, docs/ios.md "Distribution")');
  const typed = await api('/', { plain: true, offContract: true });
  check('"imac:7443" in Safari: plain HTTP goes to the install page on https', typed.status === 308 && typed.headers.location === `https://${t.name}:${t.port}/`, typed.headers.location);
  const std = await api('/', { plain: true, offContract: true, headers: { Host: 'imac' } });
  check('"imac/" (port 80 through tools/standard-ports): to https on the standard port', std.status === 308 && std.headers.location === `https://${t.name}/`, std.headers.location);
  const stdPage = (await api('/', { offContract: true, headers: { Host: t.name } })).body.toString();
  check('install page on the standard port: its links without a port', !stdPage.includes(`${t.name}:${t.port}`));
  const none = await api('/', { offContract: true });
  check('install page: none published yet says so', none.status === 200 && none.headers['content-type'] === 'text/html; charset=utf-8' && none.body.toString().includes('noch keine iOS-App'));
  check('install page: no manifest while none is published', (await api('/ios/manifest.plist', { offContract: true })).status === 404);
  mkdirSync(join(t.data, 'ios'), { recursive: true });
  writeFileSync(join(t.data, 'ios', 'Sofa.ipa'), 'PK-not-really');
  writeFileSync(join(t.data, 'ios', 'app.json'), JSON.stringify({ bundle: 'example.sofa', version: '0.1', build: '42' }));
  const installPage = (await api('/', { offContract: true })).body.toString();
  const manifestURL = `https://${t.name}:${t.port}/ios/manifest.plist`;
  check('install page: the installer link to the manifest', installPage.includes(`itms-services://?action=download-manifest&amp;url=${encodeURIComponent(manifestURL)}`) || installPage.includes(`itms-services://?action=download-manifest&url=${encodeURIComponent(manifestURL)}`) , installPage.slice(0, 200));
  check('install page: the version', installPage.includes('Version 0.1 (42)'));
  check('install page: "Sofa öffnen" connects the app to this Sofa, no code', installPage.includes(`href="sofa://connect?host=${t.name}&port=${t.port}"`), installPage.slice(0, 200));
  const stdInstall = (await api('/', { offContract: true, headers: { Host: t.name } })).body.toString();
  check('install page on the standard port: the app connects on 443', stdInstall.includes(`href="sofa://connect?host=${t.name}&port=443"`));
  const manifest = await api('/ios/manifest.plist', { offContract: true });
  const mtext = manifest.body.toString();
  check('manifest: XML naming the package, the bundle id and version', manifest.status === 200 && manifest.headers['content-type'] === 'application/xml'
    && mtext.includes(`https://${t.name}:${t.port}/ios/Sofa-42.ipa`) && mtext.includes('<string>example.sofa</string>') && mtext.includes('<string>0.1</string>'), mtext.slice(0, 300));
  const pkg = await api('/ios/Sofa-42.ipa', { offContract: true });
  check('package: the published .ipa', pkg.status === 200 && pkg.body.toString() === 'PK-not-really' && pkg.headers['content-type'] === 'application/octet-stream');
  check('package: another build\'s name is none (no stale package)', (await api('/ios/Sofa-41.ipa', { offContract: true })).status === 404);
  // a dev portal (tools/ios publish with one configured): the button leads to its page of the app; Sofa
  // still serves its manifest and package meanwhile
  const portalPage = 'https://portal.example.ts.net:8443/apps/example.sofa';
  writeFileSync(join(t.data, 'ios', 'app.json'), JSON.stringify({ bundle: 'example.sofa', version: '0.1', build: '42', portal: portalPage }));
  const viaPortal = (await api('/', { offContract: true })).body.toString();
  check('install page: with a dev portal its button leads there', viaPortal.includes(`href="${portalPage}"`) && !viaPortal.includes('itms-services') && viaPortal.includes('Entwicklerportal'), viaPortal.slice(0, 300));
  check('install page: ... the manifest is still served', (await api('/ios/manifest.plist', { offContract: true })).status === 200);
  writeFileSync(join(t.data, 'ios', 'app.json'), JSON.stringify({ bundle: 'example.sofa', version: '0.1', build: '42', portal: 'javascript:alert(1)' }));
  const badPortal = (await api('/', { offContract: true })).body.toString();
  check('install page: a portal that is no https URL is ignored', badPortal.includes('itms-services') && !badPortal.includes('javascript:'));
  writeFileSync(join(t.data, 'ios', 'app.json'), JSON.stringify({ bundle: 'example.sofa', version: '0.1', build: '42' }));
  check('install page: only GET', (await api('/', { method: 'POST', text: 'x', offContract: true })).status === 405);

  console.log('==> browse');
  const info = await api(`${V1}/info`);
  check('info: the apps, themes, this device', info.status === 200 && info.json?.apps?.[0]?.id === 'example' && info.json?.device === 'iphone-von-test', info.json?.device);
  const home = await api(`${V1}/home`);
  check('home: a page', home.status === 200 && Array.isArray(home.json?.shelves));
  const page = await api(`${V1}/app/example`);
  check('the app\'s start page', page.status === 200 && t.items(page).some((i) => i.id === 'example:1'));
  const handle = t.items(home).find((i) => typeof i.page === 'string')?.page as string;
  check('page: a folder\'s page by its handle', (await api(`${V1}/page/${handle}`)).status === 200);
  const gone = await api(`${V1}/page/${'0'.repeat(32)}`);
  check('page: an unknown handle: 410 page_gone', gone.status === 410 && codeOf(gone) === 'page_gone', gone.json);
  const moreHandle = (page.json.shelves as { more?: string }[]).find((s) => s.more)?.more;
  const more = await api(`${V1}/more/${moreHandle}`);
  check('more: the next portion of a shelf', more.status === 200 && more.json?.items?.length > 0, more.json);
  check('more: an unknown handle: 410 page_gone', codeOf(await api(`${V1}/more/${'0'.repeat(32)}`)) === 'page_gone');
  check('show: a show page by ref', (await api(`${V1}/show?ref=exampleshow:demo&title=Beispielsendung`)).status === 200);
  check('show: no show ref: 404 not_found', codeOf(await api(`${V1}/show?ref=nothing`)) === 'not_found');
  check('app: no such app: 404 not_found', codeOf(await api(`${V1}/app/nothing`)) === 'not_found');
  check('search: the recent searches', Array.isArray((await api(`${V1}/search?app=example`)).json?.recent));
  check('search: a query is a page', t.items(await api(`${V1}/search?app=example&q=Test`)).some((i) => i.id === 'example:1'));
  const nosearch = await api(`${V1}/search?app=nothing&q=x`);
  check('search: no such app: 404 no_search', nosearch.status === 404 && codeOf(nosearch) === 'no_search', nosearch.json);
  const idle = await api(`${V1}/status`);
  check('status: nothing on the TV, no downloads', idle.status === 200 && idle.json?.tv === null && idle.json?.downloads?.length === 0, idle.json);
  check('suggest: a list', Array.isArray((await api(`${V1}/suggest?app=example&q=Te`)).json?.list));

  console.log('==> marks');
  const one = t.itemOf(page, 'example:1'), show = t.itemOf(page, 'exampleshow:demo');
  check('state: Später ansehen', (await api(`${V1}/state`, { json: { item: one, later: true } })).json?.item?.later === true);
  check('state: watched', (await api(`${V1}/state`, { json: { item: one, watched: true } })).json?.item?.watched === true);
  await api(`${V1}/state`, { json: { item: one, watched: false, later: false, forget: true } });
  check('state: follow a show', (await api(`${V1}/state`, { json: { item: show, follow: true } })).json?.item?.following === true);
  const noitem = await api(`${V1}/state`, { json: { item: {} }, invalid: true });
  check('state: no item: 400 unknown_item', noitem.status === 400 && codeOf(noitem) === 'unknown_item', noitem.json);
  const noref = { ...one }; delete noref.ref;
  const nodl = await api(`${V1}/state`, { json: { item: noref, download: true } });
  check('state: no resolver: 400 not_downloadable', nodl.status === 400 && codeOf(nodl) === 'not_downloadable', nodl.json);

  console.log('==> play: formats, streams, reports');
  const play = async (item: Record<string, unknown>, formats?: string[]): Promise<Answer> =>
    api(`${V1}/play`, { json: formats ? { item, formats } : { item } });
  const h264 = await play(one, ['avc1', 'mp4a']);
  check('play: an H.264 + AAC client gets the DASH pair as HLS', h264.status === 200 && h264.json?.kind === 'hls' && !h264.json?.segmented, h264.json);
  const sid: string = h264.json.stream, url: string = h264.json.url;
  // end cards (feature end-cards): the creator's end screen with what a tap opens - the Example app's four kinds
  check('hello: end-cards', hello.json?.features?.includes('end-cards'));
  type Card = { kind: string; start: number; item: Record<string, unknown> & { d?: Record<string, unknown> } };
  const cards = (h264.json?.endCards ?? []) as Card[];
  const card = (kind: string): Card | undefined => cards.find((c) => c.kind === kind);
  check('play: the end cards, every kind', ['video', 'playlist', 'channel', 'follow'].every((k) => card(k)) && cards.every((c) => c.start === (c.kind === 'follow' ? 51 : 50)), cards);
  check('end card: a video plays its item', card('video')?.item.kind === 'video' && card('video')?.item.id === 'example:2' && !!card('video')?.item.d);
  const list = await api(`${V1}/page/${card('playlist')?.item.page}`);
  check('end card: a playlist opens its page', list.status === 200 && t.items(list).length === 4, list.json);
  const channel = card('channel')?.item;
  check('end card: a channel opens its show page', channel?.kind === 'folder' && (await api(`${V1}/show?ref=${channel?.id}`)).status === 200, channel);
  check('end card: follow knows the state (followed above)', card('follow')?.item.following === true, card('follow')?.item);
  check('media: the HLS master', (await api(url)).headers['content-type'] === 'application/vnd.apple.mpegurl');
  await api(url.replace('index.m3u8', 'v.m3u8'));
  const range = await api(url.replace('index.m3u8', 't/v'), { headers: { Range: 'bytes=0-99' } });
  check('media: track bytes by Range (206)', range.status === 206 && range.body.length === 100, range.status);
  check('report: playing', (await api(`${V1}/stream/${sid}`, { json: { state: 'playing', position: 5, duration: 4 } })).status === 200);
  const badState = await api(`${V1}/stream/${sid}`, { json: { state: 'flying' }, invalid: true });
  check('report: an unknown state: 400 bad_state', badState.status === 400 && codeOf(badState) === 'bad_state', badState.json);
  const noStream = await api(`${V1}/stream/${'0'.repeat(32)}`, { json: { state: 'paused' } });
  check('report: no such stream: 404 stream_gone', noStream.status === 404 && codeOf(noStream) === 'stream_gone', noStream.json);
  const noMedia = await api(url.replace('index.m3u8', 'nothing.m3u8'));
  check('media: no such resource of the stream: 404', noMedia.status === 404 && codeOf(noMedia) === 'not_found', noMedia.json);
  await api(`${V1}/stream/${sid}`, { json: { state: 'closed' } });
  const ended = await api(url);
  check('media: a closed stream: 410 stream_gone (play again)', ended.status === 410 && codeOf(ended) === 'stream_gone', ended.json);

  // an iPhone with an AV1 decoder (iOS: SFIFormats): the app's session in AV1, its fMP4 by byte ranges
  const av1 = await play(one, ['av01', 'hvc1', 'avc1', 'mp4a']);
  check('play: a client preferring AV1 gets the app\'s AV1 session as HLS', av1.status === 200 && av1.json?.kind === 'hls' && !av1.json?.segmented, av1.json);
  check('play: ... the app was asked in the client\'s order', /example: client format for example:1 \(av01\+mp4a\)/.test(t.log()));
  const av1Master = (await api(av1.json?.url ?? '')).body.toString('utf8');
  check('media: ... its master names AV1 and AAC', /CODECS="av01\.[^"]*,mp4a\.40\.2"/.test(av1Master), av1Master);
  await api(`${V1}/stream/${av1.json?.stream}`, { json: { state: 'closed' } });
  // a codec outside Apple's HLS (the contract names none): refused
  const other = await api(`${V1}/play`, { json: { item: one, formats: ['vp09', 'opus'] }, invalid: true });
  check('play: a codec the contract doesn\'t name: 400 bad_request', other.status === 400 && codeOf(other) === 'bad_request', other.json);
  const drm = await play({ ...one, drm: true });
  check('play: copy-protected: 403 drm', drm.status === 403 && codeOf(drm) === 'drm', drm.json);
  const folder = await play(show);
  check('play: a folder: 400 not_video', folder.status === 400 && codeOf(folder) === 'not_video', folder.json);
  check('play: no item: 400 unknown_item', codeOf(await api(`${V1}/play`, { json: { item: {} }, invalid: true })) === 'unknown_item');

  console.log('==> downloads');
  const two = t.itemOf(page, 'example:2');
  const dl = await api(`${V1}/state`, { json: { item: two, download: true } });
  check('download: started (what the TV would say)', dl.status === 200 && typeof dl.json?.message === 'string' && dl.json.message.length > 0, dl.json);
  await until(t, 'the download', async () => (await api(`${V1}/state`, { json: { item: two } })).json?.item?.dl?.state === 'done', 60_000);
  t.ok('download: done');
  check('download: Behalten', (await api(`${V1}/state`, { json: { item: two, keep: true } })).json?.item?.dl?.kept === true);
  const file = await play(two, ['avc1', 'mp4a']);
  check('play: a stored MP4 of the client\'s codecs is a file', file.json?.kind === 'file', file.json);
  check('media: the file by Range', (await api(file.json?.url ?? '/m/x/media', { headers: { Range: 'bytes=0-15' } })).status === 206);
  check('media: a range beyond the end: 416', (await api(file.json?.url ?? '/m/x/media', { headers: { Range: 'bytes=999999999-' } })).status === 416);
  await api(`${V1}/stream/${file.json?.stream}`, { json: { state: 'closed' } });
  check('download: deleted', (await api(`${V1}/state`, { json: { item: two, download: false } })).json?.item?.dl?.state === 'none');

  console.log('==> the TV');
  const three = t.itemOf(page, 'example:3');
  check('tv: play', (await api(`${V1}/tv/play`, { json: { item: three } })).status === 200);
  const st = await until(t, 'the TV playing', async () => { const s = await api(`${V1}/status`); return s.json?.tv?.state === 'playing' ? s : null; });
  check('status: the TV\'s player', st.json.tv.item.id === 'example:3');
  check('status: a stale generation answers at once', (await api(`${V1}/status?since=0-0`, { timeoutMs: 5_000 })).status === 200);
  const busy = await api(`${V1}/tv/play`, { json: { item: one } });
  check('tv: another video plays: 409 tv_busy, naming it', busy.status === 409 && codeOf(busy) === 'tv_busy' && busy.json?.busy?.title === 'Mandelbrot', busy.json);
  check('tv: pause', (await api(`${V1}/tv/control`, { json: { action: 'pause' } })).status === 200);
  // seeking (feature tv-seek): the answer has the new position at once; a waiting status poll answers
  // right away (the phone's scrubber counts on from there instead of polling)
  check('hello: tv-seek', hello.json?.features?.includes('tv-seek'));
  const gen: string = (await api(`${V1}/status`)).json?.gen;
  const waiting = api(`${V1}/status?since=${encodeURIComponent(gen)}`, { timeoutMs: 40_000 });
  const t0 = Date.now();
  const seek = await api(`${V1}/tv/control`, { json: { action: 'seek', position: 30 } });
  check('tv: seek - the answer\'s position is the new one', seek.status === 200 && Math.abs((seek.json?.tv?.position ?? -1) - 30) < 1.5, seek.json?.tv);
  const woke = await waiting;
  check('status: a seek answers a waiting poll at once', woke.status === 200 && woke.json?.gen !== gen && Date.now() - t0 < 5_000, Date.now() - t0);
  const past = await api(`${V1}/tv/control`, { json: { action: 'seek', position: 9999 } });
  check('tv: seek beyond the end stops short of it', past.status === 200 && past.json?.tv?.position < past.json?.tv?.duration, past.json?.tv);
  const noPos = await api(`${V1}/tv/control`, { json: { action: 'seek' }, invalid: true });
  check('tv: seek without a position: 400 bad_request', noPos.status === 400 && codeOf(noPos) === 'bad_request', noPos.json);
  const badAction = await api(`${V1}/tv/control`, { json: { action: 'jump' }, invalid: true });
  check('tv: an unknown action: 400 bad_action', badAction.status === 400 && codeOf(badAction) === 'bad_action', badAction.json);
  const live = await until(t, 'a live channel on Home', async () => t.items(await api(`${V1}/home`)).find((i) => i.kind === 'live' && !i.d?.drm));
  check('tv: a live channel replaces the video (asked first)', !!live && (await api(`${V1}/tv/play`, { json: { item: live?.d, replace: true } })).status === 200, live?.id);
  await until(t, 'the live channel on the TV', async () => (await api(`${V1}/status`)).json?.tv?.live === true);
  const liveSeek = await api(`${V1}/tv/control`, { json: { action: 'seek', position: 10 } });
  check('tv: a live programme can\'t be sought: 409 not_seekable', liveSeek.status === 409 && codeOf(liveSeek) === 'not_seekable', liveSeek.json);
  // the TV's remote (feature tv-remote): a press is the remote's own
  check('hello: tv-remote', hello.json?.features?.includes('tv-remote'));
  check('tv: remote OK held (the options)', (await api(`${V1}/tv/remote`, { json: { key: 'selecthold' } })).status === 200);
  await t.waitLog(/web: TV key selecthold/, 5_000);
  check('tv: remote MENU', (await api(`${V1}/tv/remote`, { json: { key: 'menu' } })).status === 200);
  check('tv: remote volume up', (await api(`${V1}/tv/remote`, { json: { key: 'volumeup' } })).status === 200);
  const badKey = await api(`${V1}/tv/remote`, { json: { key: 'power' }, invalid: true });
  check('tv: an unknown key: 400 bad_request', badKey.status === 400 && codeOf(badKey) === 'bad_request', badKey.json);
  check('tv: stop', (await api(`${V1}/tv/control`, { json: { action: 'stop' } })).status === 200);
  await until(t, 'the TV idle', async () => (await api(`${V1}/status`)).json?.tv === null);
  const tvIdle = await api(`${V1}/tv/control`, { json: { action: 'pause' } });
  check('tv: nothing plays: 404 tv_idle', tvIdle.status === 404 && codeOf(tvIdle) === 'tv_idle', tvIdle.json);
  const tvNoItem = await api(`${V1}/tv/play`, { json: { item: {} }, invalid: true });
  check('tv: no item: 400 unknown_item', tvNoItem.status === 400 && codeOf(tvNoItem) === 'unknown_item', tvNoItem.json);
  check('tv: copy-protected: 403 drm', codeOf(await api(`${V1}/tv/play`, { json: { item: { ...one, drm: true } } })) === 'drm');
  // the TV's picture as light (feature ambient): measured while asked and playing, long-polled -
  // a playback of its own, so the records above keep their timing
  check('tv: play again for the light', (await api(`${V1}/tv/play`, { json: { item: three, fromStart: true } })).status === 200);
  check('hello: ambient', hello.json?.features?.includes('ambient'));
  // asked off the record until the first picture is measured: the recorded example shows one
  await until(t, 'the TV\'s picture measured', async () => {
    const a = await api(`${V1}/tv/ambient`, { offContract: true });
    return a.json?.state === 'playing' && Array.isArray(a.json?.color);
  }, 20_000);
  const lit = await api(`${V1}/tv/ambient`);
  check('ambient: the picture\'s colour and luma', lit.json.color.length === 3 && lit.json.luma >= 0 && lit.json.luma <= 1, lit.json);
  check('ambient: the screen is a level or unknown', lit.json.screen === null || (lit.json.screen >= 0 && lit.json.screen <= 1), lit.json.screen);
  check('ambient: the room is lux or unknown', lit.json.room === null || (typeof lit.json.room === 'number' && lit.json.room >= 0), lit.json.room);
  const litGen: string = lit.json.gen;
  const litT0 = Date.now();
  const nextLit = await api(`${V1}/tv/ambient?since=${encodeURIComponent(litGen)}`, { timeoutMs: 40_000 });
  check('ambient: a waiting poll answers within 25 s', nextLit.status === 200 && Date.now() - litT0 < 27_000, Date.now() - litT0);
  // the zooming picture changes all the time: the next generation still waits its 2 s (Zigbee's pace)
  const litT1 = Date.now();
  const third = await api(`${V1}/tv/ambient?since=${encodeURIComponent(nextLit.json?.gen ?? '')}`, { timeoutMs: 40_000 });
  check('ambient: at most one generation every 2 s', third.status === 200 && Date.now() - litT1 >= 1_900, Date.now() - litT1);
  check('ambient: a stale generation answers at once', (await api(`${V1}/tv/ambient?since=0-0`, { timeoutMs: 5_000 })).status === 200);
  check('tv: stop the light\'s playback', (await api(`${V1}/tv/control`, { json: { action: 'stop' } })).status === 200);
  const dark = await until(t, 'the light idle', async () => { const a = await api(`${V1}/tv/ambient`); return a.json?.state === 'idle' ? a : null; });
  check('ambient: idle - no picture', dark.json.color === null && dark.json.luma === null, dark.json);
  check('ambient: idle - the room still answered', dark.json.room === null || (typeof dark.json.room === 'number' && dark.json.room >= 0), dark.json.room);

  console.log('==> pictures');
  const img = t.items(page).find((i) => i.id === 'example:1')?.img as string;
  const pic = await api(`${img}&w=128`);
  check('image: a picture Sofa handed out', pic.status === 200 && /^image\/(png|jpeg)$/.test(pic.headers['content-type'] ?? ''), pic.status);
  const forged = await api(`/img/${'0'.repeat(32)}?u=${encodeURIComponent('/etc/passwd')}`);
  check('image: a path Sofa did not hand out: 403 bad_signature', forged.status === 403 && codeOf(forged) === 'bad_signature', forged.json);
  const keyMode = statSync(join(t.data, 'web/image.key')).mode & 0o777;
  check('image: the signing key is a file of the data folder, 0600', keyMode === 0o600, keyMode.toString(8));

  return { img };
}

// After a restart on the same data folder, with short stream lifetimes (idle 2 s, paused 8 s)
export async function afterRestart(t: Tools, s: State): Promise<void> {
  const { api, check } = t;
  check('restart: the device still may (no state to lose)', (await api(`${V1}/hello`)).json?.allowed === true);
  check('restart: a picture URL handed out before still works (the key is kept)', (await api(`${s.img}&w=128`)).status === 200);
  const page = await api(`${V1}/app/example`);
  const one = t.itemOf(page, 'example:1'), two = t.itemOf(page, 'example:3');
  const a = await api(`${V1}/play`, { json: { item: one, formats: ['avc1', 'mp4a'] } });
  const b = await api(`${V1}/play`, { json: { item: two, formats: ['avc1', 'mp4a'] } });
  await api(`${V1}/stream/${a.json.stream}`, { json: { state: 'paused', position: 3, duration: 4 } });
  await api(`${V1}/stream/${b.json.stream}`, { json: { state: 'playing', position: 1, duration: 4 } });
  await t.waitLog(new RegExp(`web: stream ${String(b.json.stream).slice(0, 6)} ended \\(unused\\)`), 15_000);
  check('streams: an unused one ends after the idle time', (await api(b.json.url, { offContract: true })).status === 410);
  check('streams: a paused one is still there', (await api(a.json.url)).status === 200);
  await t.waitLog(new RegExp(`web: stream ${String(a.json.stream).slice(0, 6)} ended \\(paused too long\\)`), 20_000);
  check('streams: a paused one ends after its longer time (410: play again)', (await api(a.json.url)).status === 410);
}
