// The fixture of the session tests (unit-session, unit-open): a VOD with two audio languages, its
// media for the fake SABR pump, a fast config, and an engine app around them.
import { mod, fixtureInit, fixtureInfo, segmentTable, fakePumps, fakeYouTube, startApp, get, xtags, json, must, nth } from './helpers.ts';
import type { TestApp, TestAppOptions } from './helpers.ts';
import type { OpenAnswer, VodAnswer } from '../../res/sofa-yt/lib/engineapi.ts';
import type { SessionConfig } from '../../res/sofa-yt/lib/sessiontypes.ts';
import type { VideoInfo, VodInfo } from '../../res/sofa-yt/lib/playerinfo.ts';

const { parseIndex } = await mod('lib/mediaindex.ts');
const { Breaker } = await mod('lib/breaker.ts');

export const ID = 'OzCYsIrrRyw';
export const VINIT = fixtureInit(ID, 248);
export const AINIT = fixtureInit(ID, 251);
export const base = fixtureInfo(ID);
export const v248 = must(base.formats.find((f) => f.itag === 248));
export const a251 = must(base.formats.find((f) => f.itag === 251 && !f.xtags));
export const VLEN = Number(v248.contentLength);
export const ALEN = Number(a251.contentLength);
export const VSEGS = segmentTable(parseIndex(VINIT, 'video/webm'), VLEN, base.durationMs);
export const ASEGS = segmentTable(parseIndex(AINIT, 'audio/webm'), Number(a251.contentLength), base.durationMs);
export const V = (i: number) => nth(VSEGS, i);
export const A = (i: number) => nth(ASEGS, i);

// two audio languages: German original (main) and a French dub, same media bytes
export const info: VodInfo = {
  ...base,
  formats: [
    ...base.formats.filter((f) => !f.mimeType?.startsWith('audio/')), // multi-language responses tag every audio format
    { ...a251, xtags: await xtags({ acont: 'original', lang: 'de' }), audioTrack: { id: 'de.4', displayName: 'Deutsch original', audioIsDefault: true } },
    { ...a251, xtags: await xtags({ acont: 'dubbed', lang: 'fr' }), audioTrack: { id: 'fr.3', displayName: 'French', audioIsDefault: false } },
  ],
};
export const MEDIA = {
  248: { init: VINIT, segs: VSEGS },
  '251-de.4': { init: AINIT, segs: ASEGS },
  '251-fr.3': { init: AINIT, segs: ASEGS },
};
export const CFG: Partial<SessionConfig> & Pick<SessionConfig, 'LOW_MS' | 'HIGH_MS' | 'KEEP_BEHIND_MS'> = {
  LOW_MS: 12000, HIGH_MS: 30000, KEEP_BEHIND_MS: 6000, COVER_SLACK_MS: 12000, GRACE_MS: 100, LINGER_MS: 300,
  HINT_TTL_MS: 2000, WAIT_MS: 1500, TICK_MS: 30, HIGH_BYTES: { video: 1 << 30, audio: 1 << 30 },
  MAX_BYTES: { video: 64 << 20, audio: 8 << 20 },
};

export interface SetupOptions {
  fail?: string | null;
  stall?: boolean;
  cfg?: Partial<SessionConfig>;
  infos?: Record<string, VideoInfo | 'live' | 'bot' | 'unanswered'>;
  breaker?: InstanceType<typeof Breaker>;
  appOpts?: Partial<TestAppOptions>;
}

export async function setup({ fail = null, stall = false, cfg = {}, infos = { [ID]: info }, breaker = new Breaker(), appOpts = {} }: SetupOptions = {}) {
  const pumps = fakePumps(MEDIA, { fail, stall });
  const youtube = fakeYouTube(infos, { breaker });
  const po = { state: 'ready' as const, mintString: async () => 'tok' };
  const app = await startApp({ youtube, po, breaker, startPump: pumps.start, sessionCfg: { ...CFG, ...cfg }, ...appOpts });
  return { pumps, youtube, app, breaker };
}

/** /open answer; the test states which kind it expects (a VOD unless said otherwise). */
export const openJson = async <T extends OpenAnswer = VodAnswer>(app: TestApp, q: string): Promise<T> => json<T>((await get(`${app.base}/open?${q}`)).body);
