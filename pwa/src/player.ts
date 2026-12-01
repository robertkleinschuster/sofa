// Playback in the browser (docs/pwa.md §3). Sofa opens the item through its own routes and hands
// out a capability path; this plays it - natively where the browser plays HLS itself (Safari, iOS),
// with hls.js (MSE) elsewhere, files in a plain <video> - and reports the player's state, so the
// position lands in Sofa's store (the TV's rule) and YouTube views are reported as its player would.

import { ApiError, type Api, type StreamReport } from './api.ts';
import { formatDuration, h, icon, ICONS } from './dom.ts';
import { Background, pipSupported, togglePip } from './background.ts';
import { formatsOf } from './formats.ts';
import { Controls } from './controls.ts';
import type { Item, PlayAnswer } from './types.ts';

const REPORT_EVERY_MS = 10_000;
const REOPEN_LIMIT = 2;
const UNSUPPORTED = 'Dieser Browser kann das Videoformat nicht abspielen.';               // stream errors healed by opening the item again, per playback

type HlsLike = { destroy(): void; loadSource(u: string): void; attachMedia(v: HTMLMediaElement): void; on(ev: string, f: (e: string, d: { fatal?: boolean; type?: string; details?: string }) => void): void; recoverMediaError(): void };

export interface PlayerHost {
  api: Api;
  closed(item: Item): void;      // the overlay went away: refresh the item's tiles
  toast(text: string): void;
  // "Am Fernseher weiterschauen": this playback moves to the TV (at: where it is; none for a live)
  toTV(item: Item, at: number | undefined): void;
}

let lastActivity = Date.now();
for (const ev of ['pointerdown', 'keydown', 'touchstart']) {
  globalThis.addEventListener?.(ev, () => { lastActivity = Date.now(); }, { passive: true, capture: true });
}

// Apple's browsers play HLS (and fMP4 byte ranges) natively and best; others go through hls.js.
function preferNative(video: HTMLVideoElement): boolean {
  const can = video.canPlayType('application/vnd.apple.mpegurl') !== '';
  const apple = /Apple/.test(navigator.vendor ?? '') && !/CriOS|FxiOS|EdgiOS/.test(navigator.userAgent);
  return can && (apple || !('MediaSource' in globalThis || 'ManagedMediaSource' in globalThis));
}

export class Player {
  private overlay: HTMLElement;
  private video: HTMLVideoElement;
  private status: HTMLElement;
  private hls: HlsLike | null = null;
  private answer: PlayAnswer | null = null;
  private timer: ReturnType<typeof setInterval> | null = null;
  private reopened = 0;
  private played = false;        // the first picture came (an error after it is no format question)
  private gone = false;          // Sofa no longer knows the stream
  private closing = false;
  private onPageHide = (): void => this.beaconClose();
  private statusText: HTMLElement;
  private background: Background | null = null;
  private pip: HTMLElement;
  private statusActions: HTMLElement;
  private controls: Controls | null = null;
  // Escape closes (outside fullscreen, where it leaves fullscreen first), as the close button does
  private onKey = (e: KeyboardEvent): void => {
    if (e.key === 'Escape' && !document.fullscreenElement && !e.defaultPrevented) { e.preventDefault(); history.back(); }
  };

  constructor(private host: PlayerHost, private item: Item, private fromStart = false) {
    // Sofa's own controls (controls.ts): the browser draws none, the same on every device
    this.video = h('video', { playsInline: true, preload: 'auto' });
    this.video.setAttribute('playsinline', '');
    this.status = h('div.player-status', { role: 'status', 'aria-live': 'polite' });
    this.statusText = h('span.player-status-text');
    this.statusActions = h('div.player-status-actions', null,
      h('button.button.primary', { type: 'button', onclick: () => this.retry() }, 'Erneut versuchen'),
      h('button.button', { type: 'button', onclick: () => history.back() }, 'Schließen'));
    this.status.append(this.statusText, this.statusActions);
    const close = h('button.player-close', { type: 'button', 'aria-label': 'Schließen', title: 'Schließen', onclick: () => history.back() }, icon(ICONS.close));
    const tvLabel = item.kind === 'live' ? 'Am Fernseher ansehen' : 'Am Fernseher weiterschauen';
    const tv = h('button.player-tv', { type: 'button', 'aria-label': tvLabel, title: tvLabel, onclick: () => this.toTV() }, icon(ICONS.tv));
    // picture in picture: where the browser has it (the video's own controls may lack the button)
    this.pip = h('button.player-pip', { type: 'button', 'aria-label': 'Bild in Bild', title: 'Bild in Bild', 'aria-pressed': 'false',
      onclick: () => { togglePip(this.video).catch(() => this.host.toast('Bild in Bild ist gerade nicht möglich.')); } }, icon(ICONS.pip));
    this.pip.hidden = !pipSupported(this.video);
    this.overlay = h('div.player', { role: 'dialog', 'aria-label': item.title ?? 'Video', tabindex: '-1' },
      this.video,
      h('div.player-bar', null, close, h('div.player-title', null, item.title ?? '', item.sub ? h('span', null, item.sub) : null), this.pip, tv),
      this.status);
  }

  async open(): Promise<void> {
    document.body.append(this.overlay);
    document.body.classList.add('playing');
    this.showStatus('Wird geöffnet …');
    addEventListener('pagehide', this.onPageHide);
    addEventListener('keydown', this.onKey);
    this.controls = new Controls(this.overlay, this.video);
    this.overlay.focus({ preventScroll: true });   // the keys drive the controls (space, arrows, f, m)
    this.background = new Background(this.video, {
      close: () => history.back(),
      pip: (on) => { this.pip.setAttribute('aria-pressed', String(on)); this.overlay.classList.toggle('in-pip', on); },
      // the sound plays on in the background without the video (background.ts): Sofa hears of it
      clock: (state) => { this.report(state); if (state === 'playing') this.startClock(); else this.stopClock(); },
    });
    this.wire();
    try {
      await this.start();
    } catch (e) {
      this.fail(e);
    }
  }

  private async start(at?: number): Promise<void> {
    const native = preferNative(this.video);
    const formats = await formatsOf(native, this.video);
    this.overlay.dataset['formats'] = formats.join(' ');
    const a = await this.host.api.play(this.item, formats);
    if (this.closing) { this.host.api.beacon(a.stream, { state: 'closed' }); return; }
    this.answer = a;
    this.gone = false;
    this.failed = false;
    this.reportedFailure = false;
    const start = at ?? (this.fromStart ? 0 : a.start);
    this.teardownEngine();
    if (a.segmented) this.overlay.dataset['segmented'] = a.segmented;
    this.controls?.setLive(!!a.live);
    if (a.kind === 'hls' && !native) {
      const { default: Hls } = await import('hls.js');
      if (this.closing) return;
      if (!Hls.isSupported()) { this.overlay.dataset['engine'] = 'native'; this.video.src = this.host.api.url(a.url); }
      else {
        const hls = new Hls({ startPosition: a.live ? -1 : start, maxBufferLength: 30, backBufferLength: 60 }) as unknown as HlsLike;
        let mediaRecoveries = 0;
        hls.on('hlsError', (_e, d) => {
          this.overlay.dataset['lastError'] = `${d.type ?? ''} ${d.details ?? ''}${d.fatal ? ' (fatal)' : ''}`;
          if (!d.fatal) return;
          if (d.details === 'manifestIncompatibleCodecsError') { this.fail(new Error(UNSUPPORTED)); return; }
          if (d.type === 'mediaError' && mediaRecoveries++ < 2) { hls.recoverMediaError(); return; }
          this.streamFailed(`${d.type ?? ''} ${d.details ?? ''}`);
        });
        this.overlay.dataset['engine'] = 'hls.js';
        hls.loadSource(this.host.api.url(a.url));
        hls.attachMedia(this.video);
        this.hls = hls;
      }
    } else {
      this.overlay.dataset['engine'] = a.kind === 'hls' ? 'native' : 'file';
      this.video.src = this.host.api.url(a.url);
      if (!a.live && start > 0) {
        this.video.addEventListener('loadedmetadata', () => { if (start < (this.video.duration || Infinity) - 5) this.video.currentTime = start; }, { once: true });
      }
    }
    if (typeof MediaMetadata === 'function') {
      const art = this.host.api.image(this.item.backdrop ?? this.item.img ?? this.item.imgFallback, 512);
      this.background?.metadata(new MediaMetadata({ title: a.title || this.item.title || '', artist: this.item.channel ?? this.item.sub ?? 'Sofa',
        artwork: art ? [{ src: art }] : [] }));
    }
    try {
      await this.video.play();
      this.showStatus('');
    } catch (e) {
      this.overlay.dataset['playError'] = e instanceof Error ? e.name : String(e);
      // the browser wants a tap first (the gesture expired while Sofa opened it): the big play button says so
      if (!this.failed && e instanceof Error && e.name === 'NotAllowedError') this.showStatus('');
    }
  }

  private wire(): void {
    const v = this.video;
    v.addEventListener('playing', () => { this.played = true; this.showStatus(''); this.report('playing'); this.startClock(); });
    v.addEventListener('pause', () => { if (!v.ended && !this.closing) this.report('paused'); this.stopClock(); });
    v.addEventListener('seeked', () => this.report(v.paused ? 'paused' : 'playing'));
    v.addEventListener('ended', () => { this.report('ended'); this.stopClock(); });
    // Sofa logs how long the viewer waited (the first picture, each stall until it plays on)
    v.addEventListener('waiting', () => { if (!v.paused) this.report('buffering'); });   // the controls show a spinner
    v.addEventListener('error', () => {
      if (this.hls || this.closing) return;
      // 4 = MEDIA_ERR_SRC_NOT_SUPPORTED before the first picture: the format - opening it again won't
      // help; after it played, the same code is a broken source (WebKit names a failed load so too)
      const why = `media error ${v.error?.code ?? ''} ${v.error?.message ?? ''}`.trim();
      if (v.error?.code === 4 && !this.played) { this.report('failed', why); this.fail(new Error(UNSUPPORTED)); } else this.streamFailed(why);
    });
  }

  private startClock(): void {
    if (this.timer) return;
    this.timer = setInterval(() => { if (!this.clock.paused) this.report('playing'); }, REPORT_EVERY_MS);
  }

  private stopClock(): void { if (this.timer) { clearInterval(this.timer); this.timer = null; } }

  // whichever element plays: the video, or the carrier of its sound in the background
  private get clock(): HTMLMediaElement { return this.background?.clock ?? this.video; }

  private state(state: StreamReport['state']): StreamReport {
    const v = this.clock;
    const r: StreamReport = { state, lactMs: Math.max(0, Date.now() - lastActivity) };
    if (Number.isFinite(v.currentTime)) r.position = Math.max(0, v.currentTime);
    const d = Number.isFinite(v.duration) && v.duration > 0 ? v.duration : this.answer?.duration;
    if (d && d > 0) r.duration = d;
    return r;
  }

  private reportedFailure = false;   // the failure that ends this attempt is in Sofa's log
  private report(state: StreamReport['state'], error?: string): void {
    const a = this.answer;
    if (!a || this.closing || this.gone) return;
    const r = this.state(state);
    if (error) r.error = error.slice(0, 300);
    if (state === 'failed') this.reportedFailure = true;
    this.host.api.report(a.stream, r).catch((e: unknown) => {
      // 404: Sofa ended the stream (restarted, or idle) - it plays on from the buffer; a seek or the
      // next error opens it again
      if (e instanceof ApiError && e.status === 404 && a === this.answer) this.gone = true;
    });
  }

  private streamFailed(why: string): void {
    if (this.closing) return;
    console.warn('sofa: stream failed:', why);
    this.report('failed', why);   // Sofa's log has what the browser saw (docs/api.md "Streams")
    if (this.reopened >= REOPEN_LIMIT) { this.fail(new Error('Die Wiedergabe ist abgebrochen.')); return; }
    this.reopened++;
    const at = this.answer?.live ? undefined : this.video.currentTime || undefined;
    if (this.answer && !this.gone) this.host.api.beacon(this.answer.stream, this.state('closed'));
    this.answer = null;
    this.showStatus('Verbindung wird wiederhergestellt …');
    this.start(at).catch((e) => this.fail(e));
  }

  private failed = false;
  private fail(e: unknown): void {
    if (this.closing) return;
    this.failed = true;
    this.stopClock();
    const msg = e instanceof Error ? e.message : 'Das Video ließ sich nicht abspielen.';
    if (!this.reportedFailure) this.report('failed', this.overlay.dataset['lastError'] || msg);
    this.showStatus(msg);
  }

  private statusTimer: ReturnType<typeof setTimeout> | null = null;
  private showStatus(text: string, delayMs = 0): void {
    if (this.statusTimer) { clearTimeout(this.statusTimer); this.statusTimer = null; }
    const apply = (): void => {
      this.statusText.textContent = text;
      this.status.hidden = !text;
      this.status.classList.toggle('error', this.failed);
      this.overlay.classList.toggle('failed', this.failed);
      this.overlay.classList.toggle('opening', !!text && !this.failed);
      this.statusActions.hidden = !this.failed;
      // a format this browser can't decode stays so: no retry offered, only Schließen
      (this.statusActions.firstElementChild as HTMLElement).hidden = text === UNSUPPORTED;
    };
    if (delayMs && text) this.statusTimer = setTimeout(apply, delayMs); else apply();
  }

  // "Erneut versuchen" after a failure: opened again where it was
  private retry(): void {
    if (this.closing) return;
    const at = this.answer?.live ? undefined : this.video.currentTime || undefined;
    if (this.answer && !this.gone) this.host.api.beacon(this.answer.stream, this.state('closed'));
    this.answer = null;
    this.failed = false;
    this.reopened = 0;
    this.showStatus('Wird geöffnet …');
    this.start(at).catch((e) => this.fail(e));
  }

  private beaconClose(): void {
    const a = this.answer;
    if (a && !this.gone) this.host.api.beacon(a.stream, this.state('closed'));
  }

  private teardownEngine(): void {
    if (this.hls) { this.hls.destroy(); this.hls = null; }
  }

  // The TV takes over where this playback is (its own stream ends: one player per video and person)
  private toTV(): void {
    const live = this.answer?.live ?? this.item.kind === 'live';
    const t = this.video.currentTime;
    this.video.pause();
    this.host.toTV(this.item, !live && Number.isFinite(t) && t > 1 ? t : undefined);
  }

  // Back button or ✕ (via history): the last report, then away.
  close(): void {
    if (this.closing) return;
    const a = this.answer;
    if (a && !this.gone) {
      const last = this.state('closed');
      this.host.api.report(a.stream, last).catch(() => this.host.api.beacon(a.stream, last));
    }
    this.closing = true;
    this.stopClock();
    removeEventListener('pagehide', this.onPageHide);
    removeEventListener('keydown', this.onKey);
    this.background?.detach();
    this.controls?.detach();
    this.controls = null;
    this.background = null;
    this.video.pause();
    this.teardownEngine();
    this.video.removeAttribute('src');
    this.video.load();
    this.overlay.remove();
    document.body.classList.remove('playing');
    if (document.fullscreenElement) void document.exitFullscreen().catch(() => undefined);
    this.host.closed(this.item);
  }
}

export function resumeLabel(item: Item): string | null {
  if (!item.progress || item.progress <= 0 || item.watched || !item.duration) return null;
  return `Weiterschauen ab ${formatDuration(item.progress * item.duration)}`;
}
