// A session's track (one stream of the player: a sparse virtual file, its readers and their demands)
// and a SABR run feeding tracks (what it covers, what it will still deliver). session.ts schedules them.
import { CLUSTER_ID, VirtualFile } from './vfile.ts';
import type { DescribedFormat } from './formats.ts';
import type { Demand, PumpHandle, Reader, Satisfied, SessionConfig, TrackKind } from './sessiontypes.ts';

/** What a track needs of its session: the tuning and the video's length. */
export interface TrackOwner {
  readonly cfg: SessionConfig;
  readonly info: { durationMs: number };
}

export class Track {
  session: TrackOwner;
  kind: TrackKind;
  fmt: DescribedFormat;
  key: string;
  file: VirtualFile;
  readers: Set<Reader>;
  lastPos: number | null;
  lastReadAt: number;
  hint: { ms: number; until: number } | null;
  latestRequestAt: number;   // start of the newest request on this track (also once it ended)

  constructor(session: TrackOwner, kind: TrackKind, fmt: DescribedFormat) {
    this.session = session;
    this.kind = kind;
    this.fmt = fmt;
    this.key = kind === 'video' ? 'video' : fmt.key;
    this.file = new VirtualFile({ total: fmt.contentLength, durationMs: fmt.durationMs || session.info.durationMs, mimeType: fmt.mimeType });
    this.readers = new Set(); // {pos, since, last}
    this.lastPos = null;
    this.lastReadAt = 0;
    this.hint = null;         // {ms, until}
    this.latestRequestAt = 0;
  }

  /** Current demands: [{off|null, ms}] */
  demands(now: number): Demand[] {
    const out: Demand[] = [];
    // One track is one stream of the player, read sequentially: a newer request on it supersedes the
    // ones still open - also once it ended (mpv reads in 1 MiB requests, the next one follows a few
    // ms later). mpv leaves its header parse's connection (just past the first Cluster ID) open
    // after seeking to the resume position - as a demand it started a run from 0 and made the run at
    // the resume position look "ran ahead of every reader" (stopped, 2026-11-08: +5 s each time).
    const newest = Math.max(this.latestRequestAt, ...[...this.readers].map((r) => r.since ?? 0));
    let live = 0;
    for (const r of this.readers) {
      if ((r.since ?? 0) < newest) continue;
      live++;
      // mpv's header parse at the first Cluster ID while the player starts elsewhere (an unconsumed
      // start hint): it seeks there next - no run from 0 for it. Bounded: a client that does want the
      // first cluster (mpv probing the start time) is served once it waited PROBE_GRACE_MS.
      const probeEnd = this.probeEnd;
      if (this.hint && this.hint.ms > 0 && probeEnd !== null && r.pos >= this.initEnd && r.pos <= probeEnd
          && now - (r.movedAt ?? 0) < this.session.cfg.PROBE_GRACE_MS) continue;
      out.push({ off: r.pos, ms: this.file.timeAt(r.pos), movedAt: r.movedAt ?? r.since ?? now });
    }
    if (!live && this.lastPos !== null && now - this.lastReadAt < this.session.cfg.LINGER_MS) {
      // between two requests (the next piece, a seek, a reconnect): keeps the run feeding this position
      // and the buffer around it, starts no run (schedule())
      out.push({ off: this.lastPos, ms: this.file.timeAt(this.lastPos), linger: true });
    }
    if (this.hint) {
      // consumed once a reader reads media at (or just after) the hinted position; a reader at 0
      // (mpv probing the first cluster before it seeks to the resume position) does not consume it
      const hint = this.hint;
      const consumed = out.some((d) => d.off !== null && d.off >= this.initEnd && d.ms >= hint.ms - 2000 && d.ms <= hint.ms + 15000);
      if (consumed || now > this.hint.until) this.hint = null;
      else out.push({ off: null, ms: this.hint.ms });
    }
    return out;
  }

  /** End of the init region (header + index) - known from the format before any data arrived. */
  get initEnd(): number {
    if (this.file.initEnd) return this.file.initEnd;
    const ir = this.fmt.raw?.indexRange;
    return ir ? Number(ir.end) + 1 : 0;
  }

  /**
   * Where mpv's header parse stops - a WebM track's first Cluster ID, right after the Cues - or null
   * (MP4, or not known). From the init when it came through this session; else from the format: the
   * init region was read from Sofa's media store, not through here (every resume of a stored video -
   * its header parse then started a run from 0, a second SABR stream next to the resume's, 2026-11-09).
   */
  get probeEnd(): number | null {
    if (this.file.init) return this.file.known ? this.file.probeEnd : null;
    return (this.file.mimeType || '').includes('webm') && this.initEnd ? this.initEnd + CLUSTER_ID.length : null;
  }

  /**
   * Is the demand's position buffered? -> {aheadMs, aheadBytes, endMs, toEof} (Infinity ahead for
   * the init region and the end of the file), or null.
   */
  satisfied(d: Demand): Satisfied | null {
    const f = this.file;
    if (d.off !== null) {
      if (d.off >= f.total) return { aheadMs: Infinity, aheadBytes: Infinity, endMs: f.durationMs, toEof: true };
      const e = f.entryAt(d.off);
      if (!e) return null;
      if (e.init) return { aheadMs: Infinity, aheadBytes: Infinity, endMs: 0, toEof: false };
      const c = f.contiguousFrom(d.off);
      if (!c) return null;   // not reached: d.off is inside entry e
      return { aheadMs: c.toEof ? Infinity : c.endMs - d.ms, aheadBytes: c.toEof ? Infinity : c.end - d.off, endMs: c.endMs, toEof: c.toEof };
    }
    if (!f.init) return null;
    const e = f.entryAtTime(d.ms);
    if (!e) return null;
    const c = f.contiguousFrom(e.start);
    if (!c) return null;   // not reached: e is stored
    return { aheadMs: c.toEof ? Infinity : c.endMs - d.ms, aheadBytes: c.toEof ? Infinity : c.end - e.start, endMs: c.endMs, toEof: c.toEof };
  }
}

export class Pump {
  video: Track | null;
  audio: Track;
  startMs: number;
  startedAt: number;
  lastUseful: number;
  lastDataAt: number;
  alive: boolean;
  delivered: number;
  first: Map<Track, number>;
  frontier: Map<Track, number>;
  progressAt: Map<Track, number>; // advancing media per track; the other track cannot mask a stall
  handle: PumpHandle | null;

  constructor({ video, audio, startMs, now }: { video: Track | null; audio: Track; startMs: number; now: number }) {
    this.video = video;   // Track or null
    this.audio = audio;   // Track
    this.startMs = startMs;
    this.startedAt = now;
    this.lastUseful = now;
    this.lastDataAt = now;
    this.alive = true;
    this.delivered = 0;
    this.first = new Map();    // track -> first segment startMs
    this.frontier = new Map(); // track -> end ms of the newest segment
    this.progressAt = new Map();
    this.handle = null;
  }

  get driver(): Track { return this.video || this.audio; }

  feeds(t: Track): boolean { return this.video === t || this.audio === t; }

  covers(t: Track, ms: number, slack: number): boolean {
    if (!this.alive || !this.feeds(t)) return false;
    // SABR delivers from the start of the segment containing startMs: a run started at an estimate
    // (extra language track before its index arrived) covers that whole segment, no second run
    const begin = t.file.segmentStartAt(this.startMs) ?? this.startMs;
    const from = Math.min(begin, this.first.get(t) ?? Infinity) - 1000;
    const to = Math.max(this.startMs, this.frontier.get(t) ?? 0) + slack;
    return ms >= from && ms <= to;
  }

  /**
   * Will this run still deliver `ms` of `t`? Only what lies ahead of its newest segment (or, before
   * its first one, around its start). Media it already passed comes only once: missing there
   * (evicted, or read on another track meanwhile), it needs a run of its own - waiting on this one
   * hung the reader while the run, never paced by it, pulled far ahead (2026-11-07: an audio switch
   * and back, 400 SABR segments in 70 s up to 25 min ahead, the player stalled until its watchdog).
   */
  willDeliver(t: Track, ms: number, slack: number): boolean {
    if (!this.covers(t, ms, slack)) return false;
    const front = this.frontier.get(t);
    return front === undefined || ms >= front - slack;
  }
}

