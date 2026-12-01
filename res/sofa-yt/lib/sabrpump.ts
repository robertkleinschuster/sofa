// One SABR "pump": a googlevideo SabrStream run from `startMs` for a video+audio pair (or audio only)
// whose segments are handed out with their absolute byte position in the original file.
//
// googlevideo's public output is two plain byte streams. To place the bytes, every segment's
// MediaHeader is needed: Track#recordCompletedSegment is called synchronously right after the
// segment was enqueued into that track's stream (SabrSegmentBuffer#finalizeSegment, googlevideo
// 5.0.1 - pinned in package-lock.json), so a per-track FIFO pairs each chunk read from the stream with
// its header. Every pairing is verified (length == segmentLengthBytes, init at 0); a mismatch ends the
// pump instead of serving misplaced bytes. Streams error out on abort, dropping queued chunks from the
// tail only, so the FIFO head stays aligned.
import { SabrStream } from 'googlevideo/sabr-stream';
import { EnabledTrackTypes, Logger, LogLevel } from 'googlevideo/utils';
import type { ReloadPlaybackContext, SabrContextUpdate } from 'googlevideo/protos';
import type { ReloadResponse, SegmentInfo } from 'googlevideo/sabr-stream';
import type { Track, TrackCollection } from 'googlevideo/utils';
import { toError } from './errors.ts';
import { log, debug } from './log.ts';
import { describeUmp } from './umpdiag.ts';
import type { DescribedFormat } from './formats.ts';
import type { PumpEnd, PumpHandle, PumpRequest, TrackKind } from './sessiontypes.ts';
import type { VodInfo } from './playerinfo.ts';

Logger.getInstance().setLogLevels(LogLevel.ERROR);

const MAX_RETRIES = 2; // googlevideo default 10 = ~39 s of 403 retries; surface errors instead

let nextId = 1;

/** One SABR run: the session's request plus what this process adds (main.ts). */
export interface SabrPumpOptions extends PumpRequest {
  info: VodInfo;                                   // cached player info (youtube.ts)
  formats: DescribedFormat[];                      // described formats (formats.ts)
  poToken?: string | undefined;                    // pre-minted websafe token (avoids SPS 3 + backoff on seek starts)
  mintPoToken: () => Promise<Uint8Array>;
  /** YouTube rejected this run's PO token (stream protection status 3): the token must not be reused. */
  onTokenRejected?: () => void;
  reload: (ctx?: ReloadPlaybackContext) => Promise<ReloadResponse>;
  /** The playback's SABR client state across its runs (pump.ts: one per engine). */
  continuity?: SabrContinuity | undefined;
}

/**
 * One playback, one SABR client. youtube.com's player keeps ONE stream per playback and carries its
 * state into every request, seeks included: the SABR contexts the server handed out, its playback
 * cookie and the request number. Every run here is a fresh SabrStream, so every run - every start,
 * seek, audio recovery - began as a new client: the server's first answer then holds a CONTENT_ADS
 * context with a 4000 ms backoff (n=2352 runs to 2026-11-25, median 4150 ms to the first segment),
 * which the web player pays once per playback. A run takes over what the previous run of the same
 * playback (cpn) on the same SABR URL ended with; a reload (new URL) starts clean, as googlevideo does.
 * The state lives in SabrStream's private fields (googlevideo 5.0.1, pinned) - checked on use.
 */
interface ClientState {
  url: string;
  at: number;
  contexts: Map<number, SabrContextUpdate>;
  active: Set<number>;
  cookie: Uint8Array | undefined;
  requestNumber: number;
}

const CONTINUITY_MS = 30 * 60 * 1000;   // a playback's state ages out with its PO token (pump.ts)
const CONTINUITY_MAX = 16;

// SabrStream's private client state (bracket access: TypeScript's typed escape hatch for privates)
interface SabrInternals {
  sabrContextUpdates: Map<number, SabrContextUpdate>;
  activeSabrContextTypes: Set<number>;
  nextRequestPolicy?: { playbackCookie?: Uint8Array; backoffTimeMs?: number } | undefined;
  runtime: { requestNumber: number };
}
function internals(sabr: SabrStream): SabrInternals {
  const x = sabr as unknown as SabrInternals;
  if (!(x.sabrContextUpdates instanceof Map) || !(x.activeSabrContextTypes instanceof Set) || typeof x.runtime?.requestNumber !== 'number') {
    throw new Error('googlevideo internals changed (SabrStream client state) - check the pinned version');
  }
  return x;
}

export class SabrContinuity {
  private states = new Map<string, ClientState>();

  /** What the run ends with (before googlevideo's dispose clears it); nothing if no answer came. */
  save(sabr: SabrStream, cpn: string, url: string): void {
    const x = internals(sabr);
    if (x.runtime.requestNumber === 0 && x.sabrContextUpdates.size === 0) return;
    const was = this.states.get(cpn);
    this.states.delete(cpn);
    if (this.states.size >= CONTINUITY_MAX) this.states.delete(this.states.keys().next().value!);
    this.states.set(cpn, {
      url, at: Date.now(),
      contexts: new Map(x.sabrContextUpdates), active: new Set(x.activeSabrContextTypes),
      cookie: x.nextRequestPolicy?.playbackCookie,
      // runs of one playback can overlap (an audio-only recovery): the request number never goes back
      requestNumber: Math.max(x.runtime.requestNumber, was?.url === url ? was.requestNumber : 0),
    });
  }

  /** A new run of the playback continues its client: contexts, cookie (no backoff), request number. */
  seed(sabr: SabrStream, cpn: string, url: string): boolean {
    const st = this.states.get(cpn);
    if (!st || st.url !== url || Date.now() - st.at > CONTINUITY_MS) return false;
    const x = internals(sabr);
    for (const [k, v] of st.contexts) x.sabrContextUpdates.set(k, v);
    for (const k of st.active) x.activeSabrContextTypes.add(k);
    if (st.cookie?.length) x.nextRequestPolicy = { playbackCookie: st.cookie };
    x.runtime.requestNumber = st.requestNumber;
    return true;
  }
}

/** Placement of one completed segment, recorded when googlevideo finalizes it. */
interface SegmentHeader {
  init: boolean;
  start: number;
  length: number;
  startMs: number;
  durationMs: number;
}

/**
 * The reload callback of one run: a reload must bring a new SABR URL. It can hand back a response
 * still fresh in the cache (two runs asking at once) - the very URL SABR just refused; retrying that
 * is a request loop against googlevideo every few seconds (2026-11-07 20:04, during a bot-check
 * pause). Such a reload fails: the run ends and the session backs off.
 */
export function freshReloads(reload: (ctx?: ReloadPlaybackContext) => Promise<ReloadResponse>, url: string,
  decorate: (url: string) => string = (u) => u): (ctx?: ReloadPlaybackContext) => Promise<ReloadResponse> {
  let current = url;
  return async (ctx) => {
    const r = await reload(ctx);
    if (r.serverAbrStreamingUrl === current) throw new Error('no fresh player response (the refused SABR URL came back)');
    current = r.serverAbrStreamingUrl;
    return { ...r, serverAbrStreamingUrl: decorate(r.serverAbrStreamingUrl) };
  };
}

/**
 * The SABR URL as youtube.com's player requests it: the player response's URL plus what the
 * client adds (captured 2026-11-07) - its playback nonce, client name and version, alr=yes; `rn`
 * (request number) is googlevideo's. Without them every media request differed from a browser's.
 */
export function clientSabrUrl(url: string, cpn: string, clientVersion: string): string {
  const u = new URL(url);
  u.searchParams.set('cpn', cpn);
  u.searchParams.set('c', 'WEB');
  u.searchParams.set('cver', clientVersion);
  u.searchParams.set('alr', 'yes');
  return u.toString();
}

/** Start a run; segments go to o.onSegment, the end (once) to o.onEnd. */
export function startSabrPump(o: SabrPumpOptions): PumpHandle & { id: number } {
  const id = nextId++;
  const tag = `pump#${id} ${o.info.id} ${o.video ? `${o.video.itag}+` : 'audio-only '}${o.audio.key} @${(o.startMs / 1000).toFixed(1)}s`;
  let ended = false;
  const end = (err: Error | null, how: PumpEnd): void => {
    if (ended) return;
    ended = true;
    debug(`${tag}: end (${how}${err ? `: ${err.message}` : ''})`);
    o.onEnd(err, how);
  };

  const client = (url: string): string => clientSabrUrl(url, o.cpn, o.info.clientVersion);
  const reload = freshReloads(o.reload, o.info.sabrUrl, client);
  // a run's first media: how long a start (or seek) waits on YouTube - one line per run
  const t0 = Date.now();
  let requests = 0;
  const sabr = new SabrStream({
    videoId: o.info.id,
    formats: o.formats.map((f) => f.sabr),
    serverAbrStreamingUrl: client(o.info.sabrUrl),
    videoPlaybackUstreamerConfig: o.info.ustreamer,
    clientInfo: { clientName: o.info.clientName, clientVersion: o.info.clientVersion },
    poToken: o.poToken,
    // SabrStream calls this.fetchFunction(...): the browser's fetch must not run with `this` set to the
    // stream ("does not implement interface Window"; node does not care) - always call the global one
    // timed (debug): where a run's ~4 s before its first segment go - the token, the request's
    // answer, or after it (2026-11-08: every run waited 4.05 s)
    fetchFunction: async (input, init) => {
      const n = ++requests, at = Date.now();
      // the wait before it: the server's backoff from answer 1 (SabrStream waits nextRequestPolicy.backoffTimeMs)
      if (n === 2) debug(`${tag}: request 2 sent ${at - t0} ms into the run (server-ordered backoff ${sabr['nextRequestPolicy']?.backoffTimeMs ?? 0} ms)`);
      const r = await fetch(input, init);
      if (n <= 2) debug(`${tag}: request ${n} answered after ${Date.now() - at} ms (${Date.now() - t0} ms into the run, HTTP ${r.status})`);
      // what answer 1 holds (the raw data for its backoff); read from a clone, never delays the stream
      if (n === 1) r.clone().arrayBuffer().then((b) => describeUmp(new Uint8Array(b)))
        .then((s) => debug(`${tag}: answer 1: ${s}`), (e: unknown) => debug(`${tag}: answer 1 unreadable: ${toError(e).message}`));
      return r;
    },
    callbacks: {
      onMintPoToken: async () => {
        const at = Date.now();
        const token = await o.mintPoToken();
        debug(`${tag}: PO token in ${Date.now() - at} ms (${Date.now() - t0} ms into the run)`);
        return token;
      },
      onReloadPlayerResponse: (ctx?: ReloadPlaybackContext) => { reloads++; log(`${tag}: SABR asks for a player reload`); return reload(ctx); },
    },
  });

  // continue the playback's client; keep what this run ends with for the next one
  const runUrl = o.info.sabrUrl;
  const continued = o.continuity?.seed(sabr, o.cpn, runUrl) ?? false;
  if (o.continuity) {
    const dispose = (sabr as unknown as { dispose: () => void }).dispose.bind(sabr);
    (sabr as unknown as { dispose: () => void }).dispose = () => {
      try { if (o.info.sabrUrl === runUrl) o.continuity!.save(sabr, o.cpn, runUrl); } catch (e) { log(`${tag}: client state not kept: ${toError(e).message}`); }
      dispose();
    };
  }

  const fifo: Record<TrackKind, SegmentHeader[]> = { video: [], audio: [] };
  // private in googlevideo's types; bracket access is TypeScript's typed escape hatch for it
  const tracks: TrackCollection | undefined = sabr['trackCollection'];
  for (const kind of ['video', 'audio'] as const) {
    const track: Track | undefined = tracks?.[kind];
    if (!track || typeof track.recordCompletedSegment !== 'function') {
      throw new Error('googlevideo internals changed (Track#recordCompletedSegment) - check the pinned version');
    }
    const orig = track.recordCompletedSegment.bind(track);
    track.recordCompletedSegment = (info: SegmentInfo, emsg?: Parameters<Track['recordCompletedSegment']>[1]) => {
      orig(info, emsg);
      const done = track.trackedSegments.get(info.segmentNumber);
      const h = info.mediaHeader || {};
      fifo[kind].push({
        init: !!h.isInitializationSegment,
        start: h.isInitializationSegment ? 0 : Number(h.segmentByteRangeStart),
        length: Number(h.segmentLengthBytes || 0),
        startMs: done?.startTimeMs ?? info.startTimeMs ?? 0,
        durationMs: done?.durationMs ?? info.durationMs ?? 0,
      });
    };
  }

  // what the server last said, for the session's stall report (2026-11-06: runs that stop at 60 s)
  let sps = 0, spsAt = 0, redirects = 0, reloads = 0;
  sabr.on('streamProtectionStatusUpdate', (s) => {
    const was = sps;
    sps = s?.status ?? 0; spsAt = Date.now();
    if (sps !== 1) debug(`${tag}: SPS ${sps}`);
    if (sps === 3 && was !== 3) { log(`${tag}: stream protection rejected the PO token`); o.onTokenRejected?.(); }
  });
  const setUrl = sabr.setStreamingURL.bind(sabr);
  sabr.setStreamingURL = (url: string | URL) => { redirects++; setUrl(url); };
  /** The server's last word on this run: protection status, requested backoff, the player time we report. */
  const diag = (): string => {
    const backoff = sabr['nextRequestPolicy']?.backoffTimeMs || 0;
    const player = Number(sabr['runtime']?.playerTimeMs ?? -1);
    return `[sps=${sps}${spsAt ? `@${((Date.now() - spsAt) / 1000).toFixed(0)}s` : ''} backoff=${backoff}ms`
      + ` player=${(player / 1000).toFixed(1)}s reloads=${reloads} redirects=${redirects}]`;
  };
  sabr.on('error', (e) => end(e instanceof Error ? e : new Error(String(e)), 'error'));
  // 'finish' closes both streams; the readers below report it once they drained every chunk

  let started: ReturnType<SabrStream['start']>;
  try {
    started = sabr.start({
      videoFormat: o.video ? o.video.sabr : undefined,
      audioFormat: o.audio.sabr,
      // SABR has no video-only mode; audio-only for an extra language track
      enabledTrackTypes: o.video ? EnabledTrackTypes.VIDEO_AND_AUDIO : EnabledTrackTypes.AUDIO_ONLY,
      startTimeMs: Math.max(0, Math.round(o.startMs)),
      maxRetries: MAX_RETRIES,
      isPostLiveDvr: false,
    });
  } catch (e) {
    queueMicrotask(() => end(toError(e), 'error'));
    return { id, abort() {} };
  }
  debug(`${tag}: started`);

  let firstLogged = false;
  const pumpReader = async (kind: TrackKind, stream: ReadableStream<ArrayBufferView>): Promise<void> => {
    const reader = stream.getReader();
    try {
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        const h = fifo[kind].shift();
        const buf = new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
        if (!h || (h.length && h.length !== buf.length) || !Number.isFinite(h.start)) {
          throw new Error(`segment bookkeeping mismatch on ${kind}: header=${JSON.stringify(h)} bytes=${buf.length}`);
        }
        if (!firstLogged) { firstLogged = true; log(`${tag}: first segment after ${Date.now() - t0} ms${continued ? ' (continued client)' : ''}`); }
        o.onSegment(kind, { start: h.start, buf, startMs: h.startMs, durationMs: h.durationMs, init: h.init });
      }
    } finally {
      reader.releaseLock();
    }
  };
  const readers = [pumpReader('audio', started.audioStream)];
  if (o.video) readers.push(pumpReader('video', started.videoStream));
  Promise.all(readers).then(() => {
    // both streams closed normally: googlevideo emits 'finish' as well
    if (!sabr.isAborted && !sabr.isErrored) end(null, 'finished');
  }, (e) => {
    if (sabr.isAborted || ended) return end(null, 'aborted');
    sabr.abort().catch(() => {});
    return end(toError(e), 'error');
  });

  return {
    id,
    abort() {
      if (ended) return;
      sabr.abort().catch(() => {});
      end(null, 'aborted');
    },
    diag,
  };
}
