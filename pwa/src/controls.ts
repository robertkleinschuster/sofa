// The player's own controls (docs/pwa.md §3 "Controls"): the same on every browser - Safari on an
// iPhone draws none of its own, so what the Mac's test sees is what the phone shows.
//
//   - centre: 10 s back, play/pause, 10 s on; a spinner in the play button's place while it waits
//   - bottom: position, the seek bar (buffered, where it is, a preview while dragged - the seek
//     happens on release: one jump, not one per pixel), duration or LIVE, sound (mouse only),
//     fullscreen (the overlay itself; on an iPhone, which has no element fullscreen, the system's)
//   - the chrome (with the player's top bar) shows while paused, waiting, dragged or focused, and
//     for HIDE_MS after the last touch; a tap on the picture shows or hides it, a double tap on its
//     left or right third jumps 10 s (repeated taps add up); a mouse click plays/pauses, a double
//     click is fullscreen
//   - keys: space/k play-pause, arrows/j/l 10 s, f fullscreen, m sound, Home/End
// Pure helpers (clockText, tapZone, stepTarget) are tested in test/units.test.ts.

import { formatDuration, h, icon, ICONS } from './dom.ts';

const HIDE_MS = 3000;
const STEP_S = 10;
const DOUBLE_TAP_MS = 300;
const WAIT_SHOW_MS = 250;      // a short wait shows no spinner (no blinking on every seek)

type FsDoc = Document & { webkitFullscreenElement?: Element | null; webkitExitFullscreen?: () => void; webkitFullscreenEnabled?: boolean };
type FsEl = HTMLElement & { webkitRequestFullscreen?: () => void };
type IosVideo = HTMLVideoElement & { webkitSupportsFullscreen?: boolean; webkitEnterFullscreen?: () => void; webkitDisplayingFullscreen?: boolean };

// "12:34 / 45:00" parts; a duration not known yet shows as "--:--"
export function clockText(t: number, d: number): [string, string] {
  return [formatDuration(Number.isFinite(t) ? t : 0), Number.isFinite(d) && d > 0 ? formatDuration(d) : '--:--'];
}

// Where on the picture a tap was: its left or right third jumps, the middle does not
export function tapZone(x: number, width: number): -1 | 0 | 1 {
  if (width <= 0) return 0;
  return x < width / 3 ? -1 : x > (width * 2) / 3 ? 1 : 0;
}

// A jump from where the video is going (a jump still on its way counts), kept inside the video
export function stepTarget(from: number, by: number, duration: number): number {
  const end = Number.isFinite(duration) && duration > 0 ? Math.max(0, duration - 0.5) : Infinity;
  return Math.min(end, Math.max(0, from + by));
}

export class Controls {
  private readonly bottom: HTMLElement;
  private readonly center: HTMLElement;
  private readonly surface: HTMLElement;
  private readonly ripple: HTMLElement;
  private readonly playBtn: HTMLButtonElement;
  private readonly fsBtn: HTMLButtonElement;
  private readonly muteBtn: HTMLButtonElement;
  private readonly back: HTMLButtonElement;
  private readonly fwd: HTMLButtonElement;
  private readonly bar: HTMLElement;
  private readonly fill: HTMLElement;
  private readonly buffered: HTMLElement;
  private readonly now: HTMLElement;
  private readonly total: HTMLElement;
  private live = false;
  private dragging: number | null = null;     // the position under the finger while the bar is dragged
  private target: number | null = null;       // a jump on its way (repeated taps add up from here)
  private shownUntil = 0;
  private hideTimer: ReturnType<typeof setTimeout> | null = null;
  private waitTimer: ReturnType<typeof setTimeout> | null = null;
  private rippleTimer: ReturnType<typeof setTimeout> | null = null;
  private rippleSum = 0;
  private lastTap = { at: 0, zone: 0 as -1 | 0 | 1 };
  private readonly off: Array<() => void> = [];

  private readonly overlay: HTMLElement;
  private readonly video: HTMLVideoElement;

  constructor(overlay: HTMLElement, video: HTMLVideoElement) {
    this.overlay = overlay;
    this.video = video;
    const btn = (cls: string, label: string, path: string, onclick: () => void, extra?: Node): HTMLButtonElement =>
      h(`button.${cls}`, { type: 'button', 'aria-label': label, title: label, onclick: (e: Event) => { e.stopPropagation(); onclick(); this.poke(); } }, icon(path), extra ?? null);
    this.back = btn('player-step', `${STEP_S} Sekunden zurück`, ICONS.back10, () => this.step(-STEP_S), h('span', null, String(STEP_S)));
    this.playBtn = btn('player-play', 'Abspielen', ICONS.play, () => this.togglePlay());
    this.fwd = btn('player-step', `${STEP_S} Sekunden vor`, ICONS.fwd10, () => this.step(STEP_S), h('span', null, String(STEP_S)));
    this.center = h('div.player-center', null, this.back, h('div.player-spin', { 'aria-hidden': 'true' }), this.playBtn, this.fwd);

    this.fill = h('div.player-seek-fill');
    this.buffered = h('div.player-seek-buffered');
    this.bar = h('div.player-seek', { role: 'slider', tabindex: '0', 'aria-label': 'Position', 'aria-valuemin': '0' },
      h('div.player-seek-track', null, this.buffered, this.fill), h('div.player-seek-thumb'));
    this.now = h('span.player-time');
    this.total = h('span.player-time.total');
    this.muteBtn = btn('player-mute', 'Ton aus', ICONS.volume, () => { this.video.muted = !this.video.muted; });
    this.fsBtn = btn('player-fs', 'Vollbild', ICONS.fullscreen, () => this.toggleFullscreen());
    this.fsBtn.hidden = !this.fullscreenPossible();
    this.bottom = h('div.player-bottom', null, this.now, this.bar, this.total, h('span.player-live', null, 'LIVE'), this.muteBtn, this.fsBtn);

    this.surface = h('div.player-surface', { 'aria-hidden': 'true' });
    this.ripple = h('div.player-ripple', { 'aria-hidden': 'true' });
    this.ripple.hidden = true;
    overlay.classList.add('chrome');
    video.after(this.surface, this.ripple, this.center, this.bottom);
    this.wire();
    this.render();
    this.update();
  }

  // a live stream: no seek bar, no jumps
  setLive(live: boolean): void {
    this.live = live;
    this.overlay.classList.toggle('live', live);
    this.render();
  }

  // shown now, hidden HIDE_MS after (while it plays)
  poke(): void {
    this.shownUntil = Date.now() + HIDE_MS;
    if (this.hideTimer) clearTimeout(this.hideTimer);
    this.hideTimer = setTimeout(() => this.update(), HIDE_MS + 20);
    this.update();
  }

  detach(): void {
    for (const f of this.off.splice(0)) f();
    for (const t of [this.hideTimer, this.waitTimer, this.rippleTimer]) if (t) clearTimeout(t);
  }

  private get duration(): number {
    const d = this.video.duration;
    return Number.isFinite(d) && d > 0 ? d : NaN;
  }

  private listen(t: EventTarget, ev: string, f: (e: Event) => void, opts?: AddEventListenerOptions): void {
    t.addEventListener(ev, f, opts);
    this.off.push(() => t.removeEventListener(ev, f, opts));
  }

  private wire(): void {
    const v = this.video;
    for (const ev of ['play', 'pause', 'ended', 'volumechange']) this.listen(v, ev, () => { this.render(); this.update(); });
    for (const ev of ['timeupdate', 'durationchange', 'progress', 'loadedmetadata']) this.listen(v, ev, () => this.render());
    this.listen(v, 'play', () => this.poke());   // the chrome stays a moment after it starts
    this.listen(v, 'waiting', () => this.waiting(true));
    this.listen(v, 'seeking', () => this.waiting(true));
    for (const ev of ['playing', 'seeked', 'canplay', 'pause', 'error']) this.listen(v, ev, () => { if (ev !== 'pause' || !v.seeking) this.waiting(false); });
    this.listen(v, 'seeked', () => { this.target = null; });
    for (const ev of ['fullscreenchange', 'webkitfullscreenchange']) this.listen(document, ev, () => this.render());

    // the picture: a tap shows/hides the chrome, a double tap at a side jumps; a mouse plays/pauses
    this.listen(this.surface, 'pointerup', (e) => this.tap(e as PointerEvent));
    this.listen(this.surface, 'dblclick', () => { if (this.lastPointer === 'mouse') this.toggleFullscreen(); });
    this.listen(this.overlay, 'pointerdown', () => { this.keyboard = false; }, { capture: true });
    this.listen(this.overlay, 'pointermove', (e) => { if ((e as PointerEvent).pointerType === 'mouse') this.poke(); });
    this.listen(this.overlay, 'focusin', () => this.poke());

    // the seek bar
    this.listen(this.bar, 'pointerdown', (e) => this.dragStart(e as PointerEvent));
    this.listen(this.bar, 'pointermove', (e) => { if (this.dragging !== null) this.dragTo(e as PointerEvent); });
    this.listen(this.bar, 'pointerup', (e) => this.dragEnd(e as PointerEvent, true));
    this.listen(this.bar, 'pointercancel', (e) => this.dragEnd(e as PointerEvent, false));
    this.listen(this.bar, 'keydown', (e) => this.barKey(e as KeyboardEvent));
    this.listen(document, 'keydown', (e) => this.key(e as KeyboardEvent));
  }

  private lastPointer = '';
  private keyboard = false;      // the keys drive it: focus keeps the chrome up
  private tap(e: PointerEvent): void {
    this.lastPointer = e.pointerType;
    if (e.pointerType === 'mouse') { if (e.button === 0) { this.togglePlay(); this.poke(); } return; }
    const zone = tapZone(e.clientX - this.surface.getBoundingClientRect().left, this.surface.clientWidth);
    const now = Date.now(), double = now - this.lastTap.at < DOUBLE_TAP_MS && zone !== 0 && zone === this.lastTap.zone;
    this.lastTap = { at: now, zone };
    if (double || (zone !== 0 && this.rippleTimer && this.rippleSum * zone > 0)) {   // a jump (taps go on adding while it shows)
      this.step(zone * STEP_S);
      this.shownUntil = 0;
      this.update();
      return;
    }
    if (this.overlay.classList.contains('chrome-hidden')) this.poke();
    else { this.shownUntil = 0; this.update(); }
  }

  private step(by: number): void {
    if (this.live) return;
    const t = stepTarget(this.target ?? this.video.currentTime, by, this.duration);
    this.target = t;
    this.video.currentTime = t;
    this.showRipple(by);
    this.render();
  }

  private showRipple(by: number): void {
    if (!this.rippleTimer || Math.sign(this.rippleSum) !== Math.sign(by)) this.rippleSum = 0;
    this.rippleSum += by;
    this.ripple.textContent = `${this.rippleSum > 0 ? '+' : '−'}${Math.abs(this.rippleSum)} s`;
    this.ripple.dataset['side'] = by > 0 ? 'right' : 'left';
    this.ripple.hidden = false;
    this.ripple.classList.remove('pop'); void this.ripple.offsetWidth; this.ripple.classList.add('pop');
    if (this.rippleTimer) clearTimeout(this.rippleTimer);
    this.rippleTimer = setTimeout(() => { this.ripple.hidden = true; this.rippleTimer = null; this.rippleSum = 0; }, 700);
  }

  private togglePlay(): void {
    const v = this.video;
    if (v.paused || v.ended) void v.play().catch(() => undefined); else v.pause();
  }

  private waiting(on: boolean): void {
    if (this.waitTimer) { clearTimeout(this.waitTimer); this.waitTimer = null; }
    if (!on) { this.overlay.classList.remove('waiting'); this.update(); return; }
    this.waitTimer = setTimeout(() => { this.overlay.classList.add('waiting'); this.update(); }, WAIT_SHOW_MS);
  }

  // shown while paused, waiting, dragged, focused by keys, failed, or touched lately
  private update(): void {
    const v = this.video, o = this.overlay;
    const keyFocus = this.keyboard && o.matches(':focus-within');
    const show = v.paused || o.classList.contains('waiting') || o.classList.contains('failed') || this.dragging !== null || keyFocus || Date.now() < this.shownUntil;
    o.classList.toggle('chrome-hidden', !show);
  }

  private render(): void {
    const v = this.video, d = this.duration;
    const playing = !v.paused && !v.ended;
    this.setIcon(this.playBtn, playing ? ICONS.pause : ICONS.play, playing ? 'Pause' : 'Abspielen');
    this.setIcon(this.muteBtn, v.muted ? ICONS.muted : ICONS.volume, v.muted ? 'Ton an' : 'Ton aus');
    const fs = this.isFullscreen();
    this.setIcon(this.fsBtn, fs ? ICONS.fullscreenExit : ICONS.fullscreen, fs ? 'Vollbild beenden' : 'Vollbild');
    if (this.live) return;
    const t = this.dragging ?? this.target ?? v.currentTime;
    const [a, b] = clockText(t, d);
    this.now.textContent = a;
    this.total.textContent = b;
    const share = Number.isFinite(d) ? Math.min(1, Math.max(0, t / d)) : 0;
    this.bar.style.setProperty('--at', String(share));
    let ahead = 0;
    for (let i = 0; i < v.buffered.length; i++) if (v.buffered.start(i) <= t + 0.5 && v.buffered.end(i) > ahead) ahead = v.buffered.end(i);
    this.buffered.style.transform = `scaleX(${Number.isFinite(d) ? Math.min(1, ahead / d) : 0})`;
    this.fill.style.transform = `scaleX(${share})`;
    this.bar.setAttribute('aria-valuemax', String(Math.round(Number.isFinite(d) ? d : 0)));
    this.bar.setAttribute('aria-valuenow', String(Math.round(t)));
    this.bar.setAttribute('aria-valuetext', `${a} von ${b}`);
  }

  private setIcon(b: HTMLButtonElement, path: string, label: string): void {
    if (b.dataset['icon'] === path) return;
    b.dataset['icon'] = path;
    b.querySelector('svg')?.replaceWith(icon(path));
    b.setAttribute('aria-label', label);
    b.title = label;
  }

  // the bar: dragged, the time follows the finger; released, it jumps there once
  private at(e: PointerEvent): number {
    const r = this.bar.getBoundingClientRect(), d = this.duration;
    if (!Number.isFinite(d) || r.width <= 0) return this.video.currentTime;
    return Math.min(1, Math.max(0, (e.clientX - r.left) / r.width)) * d;
  }

  private dragStart(e: PointerEvent): void {
    if (this.live || !Number.isFinite(this.duration)) return;
    e.preventDefault();
    try { this.bar.setPointerCapture(e.pointerId); } catch { /* not an active pointer: the bar's own events still come */ }
    this.overlay.classList.add('scrubbing');
    this.dragTo(e);
  }

  private dragTo(e: PointerEvent): void {
    this.dragging = this.at(e);
    this.render();
    this.update();
  }

  private dragEnd(e: PointerEvent, commit: boolean): void {
    if (this.dragging === null) return;
    const t = commit ? this.at(e) : null;
    this.dragging = null;
    this.overlay.classList.remove('scrubbing');
    if (t !== null) { this.target = stepTarget(t, 0, this.duration); this.video.currentTime = this.target; }
    this.render();
    this.poke();
  }

  private barKey(e: KeyboardEvent): void {
    const by = e.key === 'ArrowLeft' || e.key === 'ArrowDown' ? -STEP_S : e.key === 'ArrowRight' || e.key === 'ArrowUp' ? STEP_S : 0;
    if (!by) return;
    e.preventDefault(); e.stopPropagation();
    this.step(by); this.poke();
  }

  private key(e: KeyboardEvent): void {
    if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey || !this.overlay.isConnected) return;
    if (e.key === 'Tab') { this.keyboard = true; return; }
    const onButton = (e.target as Element | null)?.closest?.('button');
    const k = e.key.toLowerCase();
    const act: Record<string, () => void> = {
      ' ': () => this.togglePlay(), k: () => this.togglePlay(),
      arrowleft: () => this.step(-STEP_S), j: () => this.step(-STEP_S),
      arrowright: () => this.step(STEP_S), l: () => this.step(STEP_S),
      home: () => { if (!this.live) { this.target = 0; this.video.currentTime = 0; } },
      end: () => { if (!this.live && Number.isFinite(this.duration)) this.step(this.duration); },
      f: () => this.toggleFullscreen(),
      m: () => { this.video.muted = !this.video.muted; },
    };
    const f = act[k];
    if (!f || (onButton && (k === ' ' || k === 'enter'))) return;
    e.preventDefault();
    this.keyboard = true;
    f();
    this.poke();
  }

  // fullscreen: the overlay (so these controls stay), else the system's player (iPhone)
  private fullscreenPossible(): boolean {
    const d = document as FsDoc, v = this.video as IosVideo;
    return !!(d.fullscreenEnabled || d.webkitFullscreenEnabled || (v.webkitSupportsFullscreen ?? typeof v.webkitEnterFullscreen === 'function'));
  }

  private isFullscreen(): boolean {
    const d = document as FsDoc;
    return !!(d.fullscreenElement ?? d.webkitFullscreenElement);
  }

  private toggleFullscreen(): void {
    const d = document as FsDoc, o = this.overlay as FsEl, v = this.video as IosVideo;
    if (this.isFullscreen()) {
      if (d.exitFullscreen) void d.exitFullscreen().catch(() => undefined); else d.webkitExitFullscreen?.();
      return;
    }
    if (d.fullscreenEnabled && o.requestFullscreen) {
      void o.requestFullscreen({ navigationUI: 'hide' }).then(() => {
        const so = screen.orientation as ScreenOrientation & { lock?: (o: string) => Promise<void> };
        const d = this.duration, w = v.videoWidth, hgt = v.videoHeight;
        if (w > hgt && (Number.isFinite(d) || this.live)) void so.lock?.('landscape').catch(() => undefined);
      }).catch(() => undefined);
    } else if (d.webkitFullscreenEnabled && o.webkitRequestFullscreen) o.webkitRequestFullscreen();
    else v.webkitEnterFullscreen?.();
  }
}
