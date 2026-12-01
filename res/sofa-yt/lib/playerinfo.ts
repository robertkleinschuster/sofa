// What a /player answer says (youtube.ts makes and caches it): a VOD's or a live's info, its end screen,
// its reporting URLs, its kind (upcoming, live, VOD, error) - and the error YouTube's answers become.
import { rawText } from './ytraw.ts';
import type { RawCaptions, RawFormat, RawPlayerResponse } from './ytraw.ts';

/** One end screen tile Sofa can open. */
export interface EndscreenElement {
  style: string;
  videoId?: string;
  playlistId?: string | undefined;
  browseId?: string;
  title: string;
  left: number;
  top: number;
  width: number;
  aspectRatio: number;
  startMs: number;
  endMs: number;
  image?: string | null;   // undefined: the largest thumbnail has no URL
}

interface InfoBase {
  id: string;
  title: string;
  author: string;
  durationMs: number;
  expires: number;               // epoch seconds: the URLs are valid until then
  clientName: number;            // 1 = WEB
  clientVersion: string;
  playerId: string;
  captions: RawCaptions | null;
  endscreen: EndscreenElement[];
  fetchedAt: number;             // epoch seconds of the player request
  published?: number | null;     // epoch seconds of the publication (microformat, exact); absent in old cache files
}

/** Exact publication time (microformat publishDate/uploadDate, ISO 8601 with offset) in epoch seconds. */
export function publishedOf(raw: RawPlayerResponse | null | undefined): number | null {
  const mf = raw?.microformat?.playerMicroformatRenderer;
  const t = Date.parse(mf?.publishDate || mf?.uploadDate || '');
  return Number.isFinite(t) ? Math.floor(t / 1000) : null;
}

/** A VOD: SABR streaming URL (deciphered with the request's player) + the adaptive formats. */
export interface VodInfo extends InfoBase {
  kind?: undefined;
  sabrUrl: string;
  ustreamer: string;
  formats: RawFormat[];
  /** The player response's reporting URLs (playbackTracking.*.baseUrl), for a view's stats pings. */
  tracking?: PlaybackTracking;
}

export interface PlaybackTracking {
  playback?: string; watchtime?: string; ptracking?: string; atr?: string; qoe?: string;
  /** watchtime flush walltimes (videostatsScheduledFlushWalltimeSeconds), then every flushInterval s */
  flushSlots?: number[];
  flushInterval?: number;
}

/** The reporting URLs of a player response; the ones it lacks stay absent. */
export function trackingOf(raw: RawPlayerResponse): PlaybackTracking {
  const t = raw.playbackTracking || {};
  const out: PlaybackTracking = {};
  const pick = (k: 'playback' | 'watchtime' | 'ptracking' | 'atr' | 'qoe', v: { baseUrl?: string } | undefined) => { if (typeof v?.baseUrl === 'string' && v.baseUrl.startsWith('https://')) out[k] = v.baseUrl; };
  pick('playback', t.videostatsPlaybackUrl); pick('watchtime', t.videostatsWatchtimeUrl); pick('ptracking', t.ptrackingUrl);
  pick('atr', t.atrUrl); pick('qoe', t.qoeUrl);
  const slots = t.videostatsScheduledFlushWalltimeSeconds;
  if (Array.isArray(slots) && slots.every((n): n is number => typeof n === 'number' && n > 0)) out.flushSlots = slots;
  if (typeof t.videostatsDefaultFlushIntervalSeconds === 'number' && t.videostatsDefaultFlushIntervalSeconds > 0) out.flushInterval = t.videostatsDefaultFlushIntervalSeconds;
  return out;
}

/** A live / post-live DVR recording: the prepared HLS manifest URL. */
export interface HlsInfo extends InfoBase {
  kind: 'hls';
  live: boolean;
  postLiveDvr: boolean;
  hlsUrl: string;
}

/** What the per-video cache holds (also the JSON of `players/<id>.json`). */
export type VideoInfo = VodInfo | HlsInfo;

export type PlayerClass =
  | { kind: 'upcoming'; startTime: number | null }
  | { kind: 'offline' | 'live' | 'postlive' | 'vod' | 'error' };


/**
 * End screen of the video (the tiles creators place in the last 5-20 s), from the same player
 * response - no extra request. Positions are fractions of the video frame. Only targets Sofa can
 * open: videos, playlists, channels (no websites/merch).
 */
export function endscreenElements(raw: RawPlayerResponse | null | undefined): EndscreenElement[] {
  const els = raw?.endscreen?.endscreenRenderer?.elements || [];
  const out: EndscreenElement[] = [];
  for (const e of els) {
    const r = e.endscreenElementRenderer;
    if (!r) continue;
    const ep = r.endpoint || {};
    const target = ep.watchEndpoint?.videoId ? { videoId: ep.watchEndpoint.videoId, playlistId: ep.watchEndpoint.playlistId }
      : ep.browseEndpoint?.browseId ? { browseId: ep.browseEndpoint.browseId } : null;
    if (!target || !r.style || !['VIDEO', 'PLAYLIST', 'CHANNEL', 'SUBSCRIBE'].includes(r.style)) continue;
    const thumbs = r.image?.thumbnails || [];
    out.push({
      style: r.style, ...target,
      title: rawText(r.title) || '',
      left: Number(r.left) || 0, top: Number(r.top) || 0, width: Number(r.width) || 0, aspectRatio: Number(r.aspectRatio) || 0,
      startMs: Number(r.startMs) || 0, endMs: Number(r.endMs) || 0,
      image: thumbs.length ? thumbs[thumbs.length - 1]!.url : null,
    });
  }
  return out;
}

export interface YouTubeErrorFlags {
  bot?: boolean;
  /** YouTube did not answer (network, timeout, 5xx, no session/PO token) - not a refusal: asking
   *  again as another client would only be a second identity for the same video */
  unanswered?: boolean;
  live?: boolean;
  status?: string | null;
  upcoming?: boolean;
  startTime?: number | null;
}

export class YouTubeError extends Error {
  bot: boolean;
  unanswered: boolean;
  live: boolean;
  status: string | null;
  upcoming: boolean;
  startTime: number | null;

  constructor(message: string, { bot = false, unanswered = false, live = false, status = null, upcoming = false, startTime = null }: YouTubeErrorFlags = {}) {
    super(message);
    this.bot = bot;
    this.unanswered = unanswered;
    this.live = live;
    this.status = status;
    this.upcoming = upcoming;
    this.startTime = startTime;   // epoch seconds of a scheduled live/premiere, if known
  }
}

/**
 * What kind of playback a raw WEB player response describes:
 *   {kind:'upcoming', startTime}  scheduled live / premiere (videoDetails.isUpcoming, or
 *                                 LIVE_STREAM_OFFLINE with a scheduled start in the offline slate)
 *   {kind:'offline'}              LIVE_STREAM_OFFLINE without a schedule (broadcast paused/gone)
 *   {kind:'live'}                 running broadcast (videoDetails.isLive)
 *   {kind:'postlive'}             ended broadcast still served from the live chunks
 *                                 (videoDetails.isPostLiveDvr; formats lack index/init ranges)
 *   {kind:'vod'}                  everything else (status OK)
 *   {kind:'error'}                any other non-OK status (the caller reports the reason)
 */
export function classifyPlayer(raw: RawPlayerResponse | null | undefined): PlayerClass {
  const ps = raw?.playabilityStatus || {};
  const vd = raw?.videoDetails || {};
  const slate = ps.liveStreamability?.liveStreamabilityRenderer?.offlineSlate?.liveStreamOfflineSlateRenderer;
  let startTime = Number(slate?.scheduledStartTime) || null;
  if (!startTime) {
    const iso = raw?.microformat?.playerMicroformatRenderer?.liveBroadcastDetails?.startTimestamp;
    const t = iso ? Date.parse(iso) / 1000 : NaN;
    if (Number.isFinite(t) && t > Date.now() / 1000 - 3600) startTime = Math.floor(t);   // a future (or just missed) start only
  }
  if (vd.isUpcoming || (ps.status === 'LIVE_STREAM_OFFLINE' && (startTime || slate?.scheduledStartTime))) {
    return { kind: 'upcoming', startTime };
  }
  if (ps.status === 'LIVE_STREAM_OFFLINE') return { kind: 'offline' };
  if (ps.status !== 'OK') return { kind: 'error' };
  if (vd.isLive) return { kind: 'live' };
  if (vd.isPostLiveDvr) return { kind: 'postlive' };
  return { kind: 'vod' };
}

