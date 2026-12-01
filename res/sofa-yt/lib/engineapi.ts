// The engine's interface (engine.ts implements it): its options and the fakes tests pass, the open
// request and its answers, the media read, health, and the error an adapter answers with.
import { PlaybackSession } from './session.ts';
import type { PumpHandle, PumpRequest, ServeTarget, SessionConfig } from './sessiontypes.ts';
import { LiveSession } from './hls.ts';
import type { HlsConfig, PlaylistFetch } from './hls.ts';
import type { DescribedFormat, SubtitleKind } from './formats.ts';
import type { MediaIndex } from './mediaindex.ts';
import type { PlayerState, ReportClient, ReportDeps } from './report.ts';
import type { Breaker } from './breaker.ts';
import type { PoTokenProvider } from './webpo.ts';
import type { EndscreenElement, VodInfo } from './playerinfo.ts';
import type { YouTube } from './youtube.ts';


/** What the engine uses of YouTube / the PO token minter / the breaker (tests pass fakes). */
export type EngineYouTube = Pick<YouTube, 'sessionState' | 'info' | 'refresh' | 'forget'> & Partial<Pick<YouTube, 'prune' | 'innertube'>>;
export type EnginePo = Pick<PoTokenProvider, 'state' | 'mintString'>;
export type EngineBreaker = Pick<Breaker, 'blockedUntil'>;

/** Pump factory for a session: real SABR or a fake. */
export type EngineStartPump = (info: VodInfo, formats: DescribedFormat[], opts: PumpRequest & { bg: boolean }) => PumpHandle;

export interface EngineOptions {
  youtube: EngineYouTube;
  po: EnginePo;
  breaker: EngineBreaker;
  startPump: EngineStartPump;
  /** Where the adapter serves `/s/<sid>/...` (the URLs in an open answer start with it). */
  base: () => string;
  sessionCfg?: Partial<SessionConfig>;
  idleMs?: number;
  maxSessions?: number;
  sweepMs?: number;
  fetchFn?: PlaylistFetch;
  liveCfg?: Partial<HlsConfig>;
  /** The fetch for requests the youtube.com page makes itself (suggestions, oEmbed): the page's own. */
  pageFetch?: typeof fetch;
  /** Resident memory in MB for health(), where the runtime can tell. */
  memoryMB?: () => number;
  /** A view's stats pings (lib/report.ts): the page's client facts and the transport. Absent: no reporting. */
  reporting?: Reporting;
}

export type Session = PlaybackSession | LiveSession;

/** What report() needs from the page: its client facts (once; null = not available) and the requests. */
export interface Reporting {
  client(): Promise<ReportClient | null>;
  deps: Omit<ReportDeps, 'media'>;
}

/** An engine failure: the status and body an adapter answers with. */
export class EngineError extends Error {
  readonly status: number;
  readonly body: { error: string } & Record<string, unknown>;
  constructor(status: number, body: { error: string } & Record<string, unknown>) {
    super(body.error);
    this.status = status;
    this.body = body;
  }
}

/** What open() is asked (adapters pass their raw parameters; the engine validates). */
export interface OpenRequest {
  v: string;
  bg?: boolean;
  maxHeight?: number;
  lang?: string;
  start?: number;
  /** default: prefetch unless bg */
  prefetch?: boolean;
  isolated?: boolean;
  /**
   * A client of Sofa's web API (Sofa im Browser, the native apps; docs/api.md "Formats") decodes only
   * these: a requirement, in its order of preference (formats.ts pickVideo/pickAudio). Absent: the TV's choice.
   */
  vcodecs?: string[];
  acodecs?: string[];
}

/** A subtitle track of an open answer. */
export interface SubsEntry {
  lang: string;
  url: string;
  kind: SubtitleKind;
  name: string;
}

/** How an open answer came about (cache, reuse, timing, breaker). */
export interface OpenMeta {
  cached: boolean;
  reused?: boolean;
  secs: number;
  blocked_until: number;
}

/** open of a VOD: the dash pair + choices (the media routes: SFYTEngine+Media.m). */
export interface VodAnswer extends OpenMeta {
  id: string;
  sid: string;
  title: string;
  duration: number;
  live: false;
  expires: number;
  formats: number;
  video: string;
  audio: string;
  height: number;
  fps: number;
  vcodec: string;
  acodec: string;
  alang: string | null;
  vitag: number;
  aitag: number;
  audios: { lang: string; url: string; original: boolean; dubbed: boolean; described: boolean; name: string | null; itag: number; acodec: string }[];
  subs: SubsEntry[];
  endscreen: EndscreenElement[];
  published: number | null;   // epoch seconds of the publication (exact, from the microformat)
  /** Per local track (the URL's last part: video, audio, an audio key): its identity across sessions,
   * length and type - Sofa serves what its media store holds without asking the engine first. */
  tracks: Record<string, { id: string; total: number; mimeType: string }>;
}

/** open of a live / post-live DVR recording: one muxed HLS stream. */
export interface LiveAnswer extends OpenMeta {
  id: string;
  sid: string;
  title: string;
  duration: number;
  live: boolean;
  postLiveDvr: boolean;
  expires: number;
  hls: string;
  height: number;
  fps: number;
  vcodec: string | null;
  acodec: 'mp4a' | null;
  vitag: number | null;
  audios: [];
  subs: SubsEntry[];
  endscreen: [];
}

/** open that failed (an answer, not an error, unless the video ID is invalid). */
export interface OpenFailure {
  id?: string;
  error: string;
  bot: boolean;
  unanswered?: true;   // YouTube did not answer (YouTubeErrorFlags.unanswered): no other path should ask instead
  blocked_until: number;
  live?: true;
  upcoming?: true;
  startTime?: number | null;
}

export type OpenAnswer = VodAnswer | LiveAnswer | OpenFailure;

/** One media track of a VOD session. */
export interface MediaTrack {
  /** The track's identity across sessions: the same format of the same video is the same bytes
   * (Sofa's media store keys its disk copy by it - docs/media-store.md). */
  id: string;
  total: number;
  mimeType: string;
  /** Write bytes [start, end) to `to` as they arrive; resolves with the count written (short = premature end). */
  serve(start: number, end: number, to: ServeTarget): Promise<number>;
}

/** Bytes of a track read in one piece (the browser engine's read()). */
export interface MediaBytes {
  id: string;
  total: number;
  mimeType: string;
  bytes: Uint8Array;
}

export interface EngineHealth {
  ok: true;
  session: EngineYouTube['sessionState'];
  poToken: EnginePo['state'];
  sessions: number;
  blocked_until: number;
  rssMB?: number;
  bufferedMB: number;
  fetched: { videoSec: number; MB: number; sabrRuns: number };
}

export interface Engine {
  readonly sessions: Map<string, Session>;
  open(req: OpenRequest): Promise<OpenAnswer>;
  close(sid: string): boolean;
  /**
   * Bytes from `offset` of a track, like a stream read: what is buffered there now (up to maxBytes,
   * at most READ_MAX); only when nothing is, it waits for SABR's first piece. Waiting for the whole
   * range stalled the player: 1 MB of audio is a minute, more than SABR fetches ahead of the reader.
   */
  read(sid: string, key: string, offset: number, maxBytes: number): Promise<MediaBytes>;
  playlist(sid: string): Promise<string>;
  /** Segment n of a live session's playlist (its local URL `/s/<sid>/seg/<n>.<ext>`), fetched from googlevideo. */
  segment(sid: string, n: number): Promise<{ mimeType: string; bytes: Uint8Array }>;
  subtitles(sid: string, key: string): Promise<string>;
  status(sid: string): object;
  innertube(endpoint: string, body: unknown, opts: { bg: boolean }): Promise<object>;
  suggest(q: string): Promise<object>;
  /**
   * Whether a video is still online, as its oEmbed answer tells (the request a share preview makes;
   * no player request, so it is fine during a bot-check pause): the HTTP status - 200 public or
   * unlisted, 400/404 gone, anything else unknown (401/403 also covers private videos).
   */
  availability(v: string): Promise<number>;
  /**
   * A video's oEmbed answer (the same request as availability): its status and, when 200, the
   * uploader's own title and channel name - YouTube translates titles in every list and on the watch
   * page into the viewer's language (2026-11-25), oEmbed keeps the original. Not paused by the
   * breaker either; Sofa paces these calls (SFYTOriginalTitles).
   */
  oembed(v: string): Promise<{ status: number; title?: string; author?: string }>;
  /**
   * A YouTube picture (thumbnail, avatar, banner) as the page loads it: the page's own fetch -
   * Firefox's connection, cache and Referer, CORS as youtube.com (both picture hosts allow it).
   * Only those hosts; not paused by the breaker (pictures are what every visit loads).
   */
  image(url: string): Promise<{ mimeType: string; bytes: Uint8Array }>;
  /**
   * The player's state for session `sid` (Sofa's player, docs/youtube-engine.md "Playback
   * reporting"): the view's stats pings follow from it like youtube.com's player sends them;
   * `closed` ends the view. false: not reported (no such VOD session, no tracking, no reporting).
   */
  report(sid: string, state: PlayerState | { state: 'closed' }): Promise<boolean>;
  /**
   * Playback of session `sid` starts at `ms` (the player's start point, resume included): media is
   * fetched from there right away - as youtube.com's player starts its stream at the resume time -
   * instead of once mpv has probed the file and seeked (seconds later). false: no such VOD session.
   */
  startsAt(sid: string, ms: number): boolean;
  /**
   * The segment indexes of a VOD session's tracks (WebM Cues / MP4 sidx: absolute byte offset ->
   * media time), by local track key ('video', an audio key) - only tracks whose init segment arrived.
   * Sofa shows what of a video is on disk in time with them (its timeline). {} for no such session.
   */
  index(sid: string): Record<string, MediaIndex>;
  health(): EngineHealth;
  shutdown(): void;
}
