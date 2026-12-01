// The playback session's shapes and tuning (session.ts): what it asks of a pump, what a reader and a
// demand are, what status() reports, and the defaults of its pacing.
import type { Segment } from './vfile.ts';
import type { DescribedFormat } from './formats.ts';

export type TrackKind = 'video' | 'audio';

/** Media pulled from YouTube per track kind (video seconds as ms, bytes). */
export type MediaCounters = Record<TrackKind, { ms: number; bytes: number }>;

export interface SessionConfig {
  LOW_MS: number;
  HIGH_MS: number;
  HIGH_BYTES: Record<TrackKind, number>;
  MAX_BYTES: Record<TrackKind, number>;
  KEEP_BEHIND_MS: number;
  COVER_SLACK_MS: number;
  GRACE_MS: number;
  STALL_MS: number;
  AUDIO_STALL_MS: number;
  LINGER_MS: number;
  HINT_TTL_MS: number;
  PROBE_GRACE_MS: number;
  WAIT_MS: number;
  MAX_PUMPS: number;
  START_BURST: number;
  START_WINDOW_MS: number;
  MAX_FAILURES: number;
  TICK_MS: number;
  CHUNK: number;
}

export type PumpEnd = 'finished' | 'aborted' | 'error';

/** What a session asks of its pump factory (sabrpump.startSabrPump or a test fake). */
export interface PumpRequest {
  cpn: string;                       // the playback's client nonce (PlaybackSession.cpn)
  video: DescribedFormat | null;     // null: audio only
  audio: DescribedFormat;
  startMs: number;
  onSegment: (kind: TrackKind, seg: Required<Segment>) => void;
  onEnd: (err: Error | null, how: PumpEnd) => void;
}

export interface PumpHandle {
  abort(): void;
  /** What the source last said about this run, for stall reports (e.g. SABR's protection status, backoff). */
  diag?(): string;
}

export type StartPump = (o: PumpRequest) => PumpHandle;

/** An open HTTP response on a track (its current byte position). */
export interface Reader {
  pos: number;
  since?: number;
  movedAt?: number;   // when pos last advanced
}

/** A reason to have media: a byte position (reader) or only a time (hint, off null). */
export interface Demand {
  off: number | null;
  ms: number;
  linger?: boolean;
  movedAt?: number; // the live reader's last progress (new reads/seeks get a fresh grace)
}

/** How much is buffered from a demand on (Infinity: init region / end of file). */
export interface Satisfied {
  aheadMs: number;
  aheadBytes: number;
  endMs: number;
  toEof: boolean;
}

/** The part of a node http.ServerResponse serve() uses (tests pass a fake). */
export interface ServeTarget {
  write(chunk: Uint8Array): boolean;
  on(event: 'close' | 'drain', listener: () => void): unknown;
  off(event: 'close' | 'drain', listener: () => void): unknown;
}

export interface TrackStatus {
  itag: number;
  bytes: number;
  segments: number;
  readers: number;
  demands: { off: number | null; ms: number; ahead: number }[];
  indexed: boolean;
}

export interface SessionStatus {
  sid: string;
  id: string;
  failed: string | null;
  /** diag: what SABR's server last said (stream protection, backoff; PumpHandle.diag) */
  pumps: { startMs: number; video: string | null; audio: string; delivered: number; frontier: Record<string, number>; diag: string | null }[];
  tracks: Record<string, TrackStatus>;
  fetched: MediaCounters;
  sabrRuns: number | undefined;
  idleMs: number;
}

export const DEFAULTS: SessionConfig = {
  LOW_MS: 30000,             // resume pulling below this much buffered ahead
  HIGH_MS: 90000,            // pause pulling above this much buffered ahead
  HIGH_BYTES: { video: 96 << 20, audio: 12 << 20 },  // ...or above this many bytes ahead
  MAX_BYTES: { video: 160 << 20, audio: 24 << 20 },  // hard cap per track (eviction)
  KEEP_BEHIND_MS: 30000,     // keep this much behind the read position (mpv seeks back a little)
  COVER_SLACK_MS: 20000,     // a pump this close behind a demand will reach it -> wait for it
  GRACE_MS: 1000,            // abort pumps nobody needed for this long (SABR answers in bursts: keep short)
  STALL_MS: 20000,           // a needed run that delivered nothing for this long is restarted
  AUDIO_STALL_MS: 8000,     // rescue missing audio before the 25 s HTTP deadline
  LINGER_MS: 20000,          // a closed response stays a demand this long (reconnects)
  HINT_TTL_MS: 60000,        // an unconsumed /open start hint expires
  PROBE_GRACE_MS: 1000,      // a header parse parked after the known first Cluster ID starts no run before this
  WAIT_MS: 25000,            // a response waits this long for missing bytes, then ends (mpv reconnects)
  MAX_PUMPS: 3,              // concurrent SABR runs per session
  START_BURST: 12,           // pump starts allowed per START_WINDOW_MS (guards seek storms / bugs)
  START_WINDOW_MS: 60000,
  MAX_FAILURES: 3,           // consecutive pumps that failed before delivering anything -> session failed
  TICK_MS: 1000,
  CHUNK: 256 << 10,          // HTTP write size
};

