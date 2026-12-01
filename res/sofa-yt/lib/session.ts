// Playback session: the tracks of one opened video as sparse virtual files, fed by SABR pumps that
// follow the consumer (mpv) instead of downloading the whole file.
//
// Demands: every open HTTP response on a track is a demand at its current byte position; a closed one
// lingers briefly (mpv reconnects); /open may add a time "hint" (resume position) so media is
// prefetched before mpv connects.
// Scheduling (schedule(), run on every segment, read progress and a 1 s tick):
//   - a demand whose position is not buffered and not covered by a running pump starts a pump at the
//     demand's media time (seek = new SABR run at that playerTimeMs; no player request);
//   - a buffered demand starts a pump at the end of its contiguous run once less than LOW_MS is
//     buffered ahead, and stops being a reason to keep a pump running at HIGH_MS ahead (pacing);
//   - pumps that no demand needs for GRACE_MS are aborted. A lingering demand (between two requests)
//     keeps the run feeding it, paced like a reader, but starts none: a player that reads in pieces -
//     the browser's MediaSource player, one range per segment with pauses while it appends - would
//     otherwise get a new SABR run per range (2026-11-28: 12 a minute, starts throttled, 25 s stall).
// Video pumps carry the audio track read most recently (SABR has no video-only mode); other audio
// tracks (language switch) get audio-only pumps. Memory: media more than KEEP_BEHIND_MS behind every
// demand is evicted, plus a byte cap per track; init segment + index are always kept.
import { clientNonce, randomHex } from './bytes.ts';
import { background } from './timers.ts';
import type { Segment } from './vfile.ts';
import { errorMessage, toError } from './errors.ts';
import { log, debug } from './log.ts';
import type { AudioTrackChoice, DescribedFormat, SubtitleTrack } from './formats.ts';
import type { VodInfo } from './playerinfo.ts';
import { DEFAULTS } from './sessiontypes.ts';
import type { MediaCounters, PumpEnd, Reader, ServeTarget, SessionConfig, SessionStatus, StartPump, TrackStatus } from './sessiontypes.ts';
import { Pump, Track } from './track.ts';

export interface PlaybackSessionOptions {
  info: VodInfo;                       // cached player info
  formats: DescribedFormat[];          // described formats
  video: DescribedFormat;              // chosen video format
  audio: DescribedFormat;              // chosen (main) audio format
  audioChoices?: DescribedFormat[];    // formats that may be requested as audio tracks
  subs?: SubtitleTrack[];              // subtitle tracks (formats.subtitleTracks)
  startPump: StartPump;                // pump factory (sabrpump.startSabrPump or a test fake)
  cfg?: Partial<SessionConfig>;
}

export class PlaybackSession {
  isolated = false; // predictive readers never borrow or close the viewer's session
  readonly kind: 'sabr';
  sid: string;
  info: VodInfo;
  formats: DescribedFormat[];
  cfg: SessionConfig;
  startPumpFn: StartPump;
  video: Track;
  tracks: Map<string, Track>;
  audioFormats: Map<string, DescribedFormat>;
  mainAudioKey: string;
  /** One playback's client nonce, as youtube.com's player keeps one per view: on every media
   * request of this session (sabrpump.ts) - YouTube matches its requests by it. */
  cpn: string;
  subs: SubtitleTrack[];
  subCache: Map<string, string>;
  pumps: Set<Pump>;
  fetched: MediaCounters;
  starts: number[];
  failures: number;
  failed: Error | null;
  closed: boolean;
  created: number;
  lastActivity: number;
  scheduled: boolean;
  backoffUntil: number;
  throttleLogged: number;
  timer: ReturnType<typeof setTimeout>;
  // set on first use (absent from status() until then)
  runs?: number;
  reqs?: number;
  everRead?: boolean;
  lastReadAt?: number;
  // the choice this session was opened with (engine.ts: reuse for the same open)
  audioList?: AudioTrackChoice[];
  maxHeight?: number;
  lang?: string;
  vcodecs?: string[] | null;
  acodecs?: string[] | null;

  constructor({ info, formats, video, audio, audioChoices = [], subs = [], startPump, cfg = {} }: PlaybackSessionOptions) {
    this.kind = 'sabr';
    this.sid = randomHex(8);
    this.cpn = clientNonce();
    this.info = info;
    this.formats = formats;
    this.cfg = { ...DEFAULTS, ...cfg };
    this.startPumpFn = startPump;
    this.video = new Track(this, 'video', video);
    this.tracks = new Map([['video', this.video]]);
    this.audioFormats = new Map();
    for (const f of [audio, ...audioChoices]) this.audioFormats.set(f.key, f);
    this.mainAudioKey = audio.key;
    this.subs = subs;
    this.subCache = new Map();
    this.pumps = new Set();
    this.fetched = { video: { ms: 0, bytes: 0 }, audio: { ms: 0, bytes: 0 } }; // media pulled from YouTube
    this.starts = [];
    this.failures = 0;
    this.failed = null;
    this.closed = false;
    this.created = Date.now();
    this.lastActivity = Date.now();
    this.scheduled = false;
    this.backoffUntil = 0;
    this.throttleLogged = 0;
    this.timer = background(setInterval(() => this.schedule(), this.cfg.TICK_MS));
  }

  /** Track for a URL key ('video' or an audio format key); audio tracks are created on demand. */
  track(key: string): Track | null {
    const have = this.tracks.get(key);
    if (have) return have;
    const f = this.audioFormats.get(key);
    if (!f) return null;
    const t = new Track(this, 'audio', f);
    this.tracks.set(key, t);
    return t;
  }

  get mainAudio(): Track {
    const t = this.track(this.mainAudioKey);
    if (!t) throw new Error(`main audio track ${this.mainAudioKey} missing`); // the constructor registered it
    return t;
  }

  /** The audio track most recently read (video pumps carry it), default the main one. */
  activeAudio(): Track {
    let best: Track | null = null;
    for (const t of this.tracks.values()) {
      if (t.kind === 'audio' && (t.readers.size || t.lastReadAt) && (!best || t.lastReadAt > best.lastReadAt)) best = t;
    }
    return best || this.mainAudio;
  }

  /** Prefetch from `ms` (resume position) before mpv connects. */
  hint(ms: number): void {
    const until = Date.now() + this.cfg.HINT_TTL_MS;
    this.video.hint = { ms, until };
    this.mainAudio.hint = { ms, until };
    this.schedule();
  }

  // ---- scheduling ---------------------------------------------------------------------------

  /** Coalesce bursts of triggers into one pass. */
  poke(): void {
    if (this.scheduled || this.closed) return;
    this.scheduled = true;
    setTimeout(() => { this.scheduled = false; this.schedule(); }, 0);   // next turn of the event loop (node and browser)
  }

  schedule(): void {
    if (this.closed) return;
    const now = Date.now();
    const cfg = this.cfg;
    const useful = new Set<Pump>();
    const paced = new Set<Pump>();
    for (const t of this.tracks.values()) {
      for (const d of t.demands(now)) {
        if (d.off !== null && d.off < t.initEnd) {
          // reading the header/index: every SABR run starts with the init segment
          if (t.file.init || d.linger) continue;
          const feeder = [...this.pumps].find((x) => x.alive && x.feeds(t));
          if (feeder) { if (feeder.driver === t) useful.add(feeder); continue; }
          if (this.failed) continue;
          const np = this.startPump(t, t.hint ? t.hint.ms : 0, now);
          if (np) useful.add(np);
          continue;
        }
        const sat = t.satisfied(d);
        if (sat && sat.aheadMs === Infinity) continue;
        const target = sat ? sat.endMs : d.ms;
        // the run still coming to `target` (missing media, or where the buffer ends): one that passed it
        // already left a hole there and delivers it never again
        const feeders = [...this.pumps].filter((x) => x.willDeliver(t, target, cfg.COVER_SLACK_MS));
        // Prefer a dedicated audio run once started: the combined run must not displace it on
        // the next tick. Only a live, missing media read can trigger rescue (no hints/linger/init).
        const p = feeders.find((x) => x.driver === t) || feeders.find((x) =>
          !(t.kind === 'audio' && !sat && d.off !== null && d.movedAt !== undefined
            && now - Math.max(d.movedAt, x.progressAt.get(t) ?? x.startedAt) >= cfg.AUDIO_STALL_MS));
        const enough = sat && (sat.aheadMs >= cfg.HIGH_MS || sat.aheadBytes >= cfg.HIGH_BYTES[t.kind]);
        if (p) {
          // video pumps are kept alive by video demands only (audio is read in sync anyway)
          if (p.driver === t) (enough ? paced : useful).add(p);
          continue;
        }
        // a pause between two requests starts no run - the next request asks for its own position
        if (d.linger) continue;
        // hysteresis: buffered but no pump -> resume only below LOW_MS (or half the byte cap)
        if (sat && (sat.aheadMs >= cfg.LOW_MS || sat.aheadBytes >= cfg.HIGH_BYTES[t.kind] / 2)) continue;
        if (this.failed) continue;
        const np = this.startPump(t, target, now);
        if (np) {
          useful.add(np);
          if (t.kind === 'audio' && feeders.length) log(`${this.tag}: ${t.key}: audio stalled at ${(target / 1000).toFixed(1)}s - starting audio-only recovery`);
        }
      }
    }
    for (const p of [...this.pumps]) {
      if (this.ranAhead(p, now)) { this.stopPump(p, 'ran ahead of every reader'); continue; }
      const idle = now - (p.progressAt.get(p.driver) ?? p.startedAt);
      if (useful.has(p) && idle > cfg.STALL_MS) {
        // googlevideo would only give up after 30 s request timeouts x retries
        this.stopPump(p, `stalled: no ${p.driver.key} progress for ${Math.round(idle / 1000)} s`);
        if (!p.delivered) this.noteFailure(new Error('SABR stalled'));
      } else if (useful.has(p)) p.lastUseful = now;
      else if (paced.has(p)) this.stopPump(p, 'paced: enough buffered ahead');
      else if (now - p.lastUseful > cfg.GRACE_MS) this.stopPump(p, 'not needed');
    }
    this.evict(now);
  }

  /**
   * A run whose newest segment is further ahead of every reader of its driver than pacing allows
   * (HIGH_MS twice over): whatever keeps it alive, it pulls media nobody will read soon - YouTube
   * sees a client racing through the video. Measured from the foremost demand - readers, a pending
   * resume hint, a lingering position - so a header read or mpv's probe at 0 never counts alone.
   */
  ranAhead(p: Pump, now: number): boolean {
    const front = p.frontier.get(p.driver);
    const ms = p.driver.demands(now).map((d) => d.ms);
    return front !== undefined && ms.length > 0 && front - Math.max(...ms) > 2 * this.cfg.HIGH_MS;
  }

  startPump(t: Track, ms: number, now: number): Pump | null {
    const cfg = this.cfg;
    if (now < this.backoffUntil) return null;
    this.starts = this.starts.filter((s) => now - s < cfg.START_WINDOW_MS);
    if (this.starts.length >= cfg.START_BURST) {
      if (now - this.throttleLogged > 10000) { log(`${this.tag}: pump starts throttled (${this.starts.length} in ${cfg.START_WINDOW_MS / 1000} s)`); this.throttleLogged = now; }
      return null;
    }
    const video = t.kind === 'video' ? t : null;
    const audio = t.kind === 'video' ? this.activeAudio() : t;
    // one feeder per track: a new run for the same driver replaces older ones once they are useless
    while (this.pumps.size >= cfg.MAX_PUMPS) {
      const oldest = [...this.pumps].sort((a, b) => a.lastUseful - b.lastUseful)[0]!;
      this.stopPump(oldest, 'pump limit');
    }
    this.starts.push(now);
    this.runs = (this.runs || 0) + 1;
    const p = new Pump({ video, audio, startMs: Math.max(0, Math.floor(ms)), now });
    this.pumps.add(p);
    debug(`${this.tag}: start ${video ? 'video+' : 'audio-only '}${audio.key} at ${(p.startMs / 1000).toFixed(1)}s`);
    try {
      p.handle = this.startPumpFn({
        cpn: this.cpn,
        video: video ? video.fmt : null,
        audio: audio.fmt,
        startMs: p.startMs,
        onSegment: (kind, seg) => this.onSegment(p, kind === 'video' ? video : audio, seg),
        onEnd: (err, how) => this.onPumpEnd(p, err, how),
      });
    } catch (e) {
      this.onPumpEnd(p, toError(e), 'error');
      return null;
    }
    return p;
  }

  stopPump(p: Pump, why: string): void {
    if (!p.alive) return;
    debug(`${this.tag}: stop pump @${(p.startMs / 1000).toFixed(1)}s (${why})`);
    p.alive = false;
    this.pumps.delete(p);
    try { p.handle?.abort(); } catch { /* already gone */ }
  }

  onSegment(p: Pump, t: Track | null, seg: Required<Segment>): void {
    if (this.closed || !t) return;
    p.lastDataAt = Date.now();
    const r = t.file.add(seg);
    debug(`${this.tag}: seg ${t.key} ${seg.init ? 'init' : `${seg.startMs}+${seg.durationMs}ms`} @${seg.start}+${seg.buf.length} ${r}`);
    if (!seg.init) { this.fetched[t.kind].ms += seg.durationMs; this.fetched[t.kind].bytes += seg.buf.length; }
    if (r === 'overlap') log(`${this.tag}: ${t.key}: dropped inconsistent segment at ${seg.start} (+${seg.buf.length})`);
    if (!seg.init) {
      if (r === 'added' && seg.startMs + seg.durationMs > (p.frontier.get(t) ?? -1)) p.progressAt.set(t, Date.now());
      p.delivered++;
      if (!p.first.has(t)) p.first.set(t, seg.startMs);
      p.frontier.set(t, Math.max(p.frontier.get(t) ?? 0, seg.startMs + seg.durationMs));
      this.failures = 0;
    }
    this.poke();
  }

  onPumpEnd(p: Pump, err: Error | null, how: PumpEnd): void {
    const wasAlive = p.alive;
    p.alive = false;
    this.pumps.delete(p);
    if (this.closed) return;
    if (how === 'error') {
      log(`${this.tag}: SABR run @${(p.startMs / 1000).toFixed(1)}s failed: ${err?.message}`);
      if (!p.delivered) this.noteFailure(err || new Error('SABR failed'));
    } else if (wasAlive) {
      debug(`${this.tag}: SABR run @${(p.startMs / 1000).toFixed(1)}s ${how}`);
    }
    this.poke();
  }

  /** A run ended without delivering media: back off, give up after MAX_FAILURES in a row. */
  noteFailure(err: Error): void {
    this.failures++;
    this.backoffUntil = Date.now() + Math.min(8000, 500 * 2 ** this.failures);
    if (this.failures >= this.cfg.MAX_FAILURES) this.fail(err);
  }

  fail(err: Error): void {
    if (this.failed) return;
    this.failed = err;
    log(`${this.tag}: giving up after ${this.failures} failed SABR runs: ${err.message}`);
    for (const p of [...this.pumps]) this.stopPump(p, 'session failed');
    for (const t of this.tracks.values()) t.file.setFailed(err);
  }

  evict(now: number): void {
    for (const t of this.tracks.values()) {
      const ds = t.demands(now);
      const keepFromMs = ds.length ? Math.min(...ds.map((d) => d.ms)) - this.cfg.KEEP_BEHIND_MS : Infinity;
      const readOff = ds[0]?.off ?? 0;
      const freed = t.file.evict({ keepFromMs, readOff, maxBytes: this.cfg.MAX_BYTES[t.kind] });
      if (freed) debug(`${this.tag}: ${t.key}: evicted ${(freed / 1048576).toFixed(1)} MB, holding ${(t.file.bytes / 1048576).toFixed(1)} MB`);
    }
  }

  /**
   * Why nothing feeds a waiting reader, in one line (the stall log): the session's pumps (start,
   * tracks, segments delivered, frontier, idle time), the track's demands with what is buffered
   * ahead of them, and what holds back new pumps (backoff, start throttle, failures).
   */
  stallState(t: Track, now: number): string {
    const sec = (ms: number) => (ms / 1000).toFixed(1);
    const pumps = [...this.pumps].map((p) => {
      const fr = [...p.frontier].map(([tr, ms]) => `${tr.key}@${sec(ms)}`).join('/') || '-';
      const said = p.handle?.diag?.();
      const trackIdle = sec(now - (p.progressAt.get(t) ?? p.startedAt));
      return `@${sec(p.startMs)} ${p.video ? 'video+' : ''}${p.audio.key} seg=${p.delivered} to=${fr} idle=${sec(now - p.lastDataAt)}s ${t.key}-idle=${trackIdle}s${said ? ` ${said}` : ''}`;
    });
    const demands = t.demands(now).map((d) => {
      const sat = t.satisfied(d);
      return `${d.off ?? 'hint'}@${sec(d.ms)}${d.linger ? ' linger' : ''} ${sat ? `ahead=${sat.aheadMs === Infinity ? 'eof/init' : sec(sat.aheadMs)}` : 'missing'}`;
    });
    const recent = this.starts.filter((x) => now - x < this.cfg.START_WINDOW_MS).length;
    return `pumps: ${pumps.join('; ') || 'none'} | demands: ${demands.join('; ') || 'none'} | runs=${this.runs ?? 0} recent=${recent}`
      + `${now < this.backoffUntil ? ` backoff=${sec(this.backoffUntil - now)}s` : ''} failures=${this.failures}${this.failed ? ' FAILED' : ''}`;
  }

  get tag(): string { return `session ${this.sid.slice(0, 6)} ${this.info.id}`; }

  get bytes(): number { let n = 0; for (const t of this.tracks.values()) n += t.file.bytes; return n; }

  get activeReaders(): number { let n = 0; for (const t of this.tracks.values()) n += t.readers.size; return n; }

  // ---- serving ----------------------------------------------------------------------------

  /**
   * Stream [start, end) of track `t` into `res` (node http.ServerResponse or compatible), waiting for
   * missing bytes up to WAIT_MS each time. Returns the number of bytes written.
   */
  async serve(t: Track, start: number, end: number, res: ServeTarget): Promise<number> {
    const reader: Reader = { pos: start, since: Date.now(), movedAt: Date.now() };
    t.latestRequestAt = reader.since!;
    t.readers.add(reader);
    t.lastPos = start;
    t.lastReadAt = Date.now();
    this.lastActivity = Date.now();
    this.everRead = true;          // eviction: sessions that were never read are preloads
    this.lastReadAt = Date.now();
    const ac = new AbortController();
    const onClose = () => ac.abort();
    res.on('close', onClose);
    let written = 0;
    let why = 'done';
    const rid = (this.reqs = (this.reqs || 0) + 1);
    debug(`${this.tag}: req#${rid} ${t.key} bytes=${start}-${end - 1} (t=${(t.file.timeAt(start) / 1000).toFixed(1)}s, buffered=${!!t.file.entryAt(start)})`);
    this.poke();
    try {
      while (reader.pos < end && !ac.signal.aborted && !this.closed) {
        let piece = t.file.sliceAt(reader.pos, Math.min(end, reader.pos + this.cfg.CHUNK));
        if (!piece) {
          this.schedule();
          try {
            await t.file.waitFor(reader.pos, this.cfg.WAIT_MS, ac.signal);
          } catch (e) {
            why = errorMessage(e);
            if (why === 'timeout') log(`${this.tag}: ${t.key}: no data at ${reader.pos} within ${this.cfg.WAIT_MS / 1000} s - ending response (${this.stallState(t, Date.now())})`);
            break;
          }
          continue;
        }
        piece = new Uint8Array(piece); // copy: the entry may be evicted while the socket holds it
        reader.pos += piece.length;
        reader.movedAt = Date.now();
        written += piece.length;
        if (reader.since === t.latestRequestAt) { t.lastPos = reader.pos; t.lastReadAt = Date.now(); }   // a superseded request is no position
        this.lastActivity = Date.now();
        if (!res.write(piece)) {
          this.poke();
          await new Promise<void>((resolve) => {
            const fin = () => { res.off('drain', fin); ac.signal.removeEventListener('abort', fin); resolve(); };
            res.on('drain', fin);
            ac.signal.addEventListener('abort', fin);
          });
        }
        if (t.file.entryAt(reader.pos - 1) !== t.file.entryAt(reader.pos)) this.poke(); // crossed a segment
      }
    } finally {
      if (ac.signal.aborted) why = 'client closed';
      debug(`${this.tag}: req#${rid} ${t.key} end at ${reader.pos} (${written} bytes, ${why})`);
      res.off('close', onClose);
      t.readers.delete(reader);
      t.lastReadAt = Date.now();
      this.poke();
    }
    return written;
  }

  close(why = 'closed'): void {
    if (this.closed) return;
    this.closed = true;
    clearInterval(this.timer);
    for (const p of [...this.pumps]) { p.alive = false; try { p.handle?.abort(); } catch { /* gone */ } }
    this.pumps.clear();
    for (const t of this.tracks.values()) t.file.clear();
    this.subCache.clear();
    log(`${this.tag}: closed (${why})`);
  }

  /** Media buffered ahead of the readers in seconds: the least of the tracks (qoe's buffer health). */
  bufferedAheadS(): number {
    const now = Date.now();
    let least = Infinity;
    for (const t of this.tracks.values()) {
      let most = 0;
      for (const d of t.demands(now)) {
        const a = t.satisfied(d)?.aheadMs ?? 0;
        most = Math.max(most, a === Infinity ? Math.max(0, (t.fmt.durationMs || this.info.durationMs) - d.ms) : a);
      }
      least = Math.min(least, most);
    }
    return least === Infinity ? 0 : least / 1000;
  }

  status(): SessionStatus {
    const now = Date.now();
    const tracks: Record<string, TrackStatus> = {};
    for (const [k, t] of this.tracks) {
      const ds = t.demands(now);
      tracks[k] = {
        itag: t.fmt.itag, bytes: t.file.bytes, segments: t.file.entries.length, readers: t.readers.size,
        demands: ds.map((d) => ({ off: d.off, ms: d.ms, ahead: (t.satisfied(d) || {}).aheadMs ?? 0 })),
        indexed: !!t.file.index,
      };
    }
    return {
      sid: this.sid, id: this.info.id, failed: this.failed?.message || null, pumps: [...this.pumps].map((p) => ({
        startMs: p.startMs, video: p.video?.key || null, audio: p.audio.key, delivered: p.delivered,
        frontier: Object.fromEntries([...p.frontier].map(([t, ms]) => [t.key, ms])), diag: p.handle?.diag?.() ?? null })),
      tracks, fetched: this.fetched, sabrRuns: this.runs, idleMs: now - this.lastActivity,
    };
  }
}
