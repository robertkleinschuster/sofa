// test-pwa 3: the player's own controls (pwa/src/controls.ts) on a playing file, phone width -
// the layout (picture and chrome inside the window, 44 px targets), the chrome fading while it plays
// and coming back on a tap, a double tap's jump adding up, the seek bar jumping once on release,
// play/pause by button and key, portrait and landscape screenshots.
// The caller has a video playing (muted) in the player.

const PLAYER_BUTTONS = '.player button:not([hidden])';

export async function playerControls(ff, { check, shot, sleep }) {
  const q = (js) => ff.run(js);
  const video = `document.querySelector('.player video')`;

  await check('3: controls: the picture fills the window, the chrome lies inside it', async () => {
    const r = await q(`const box = (s) => { const e = document.querySelector(s); if (!e) return null; const b = e.getBoundingClientRect(); return [b.left, b.top, b.right, b.bottom].map(Math.round); };
      return { w: innerWidth, h: innerHeight, video: box('.player video'), bar: box('.player-bar'), bottom: box('.player-bottom'), center: box('.player-center'),
        native: ${video}.controls, scroll: document.documentElement.scrollWidth }`);
    const inside = (b) => b && b[0] >= 0 && b[1] >= 0 && b[2] <= r.w && b[3] <= r.h;
    const fails = [];
    if (r.native) fails.push('the browser\'s own controls are on');
    if (!r.video || r.video.join() !== [0, 0, r.w, r.h].join()) fails.push(`video ${r.video} in ${r.w}x${r.h}`);
    for (const k of ['bar', 'bottom', 'center']) if (!inside(r[k])) fails.push(`${k} ${r[k]} outside ${r.w}x${r.h}`);
    if (r.bar && r.bottom && r.bar[3] > r.bottom[1]) fails.push('top bar and bottom overlap');
    if (r.scroll > r.w + 1) fails.push('sideways scroll');
    return fails.length === 0 || Promise.reject(new Error(fails.join('; ')));
  });

  await check('3: controls: every button and the seek bar are at least 44 px', async () => {
    const small = await q(`return [...document.querySelectorAll('${PLAYER_BUTTONS}, .player-seek')].filter((b) => b.offsetParent && getComputedStyle(b).display !== 'none')
      .map((b) => [b.className, b.getBoundingClientRect()]).filter(([, r]) => r.width < 44 || r.height < 44).map(([c, r]) => c + ' ' + Math.round(r.width) + 'x' + Math.round(r.height))`);
    return small.length === 0 || Promise.reject(new Error(small.join('; ')));
  });

  await check('3: controls: the seek bar shows the position and the length', () => ff.until(`const t = [...document.querySelectorAll('.player-time')].map((e) => e.textContent);
    return /^\\d+:\\d\\d$/.test(t[0]) && /^\\d+:\\d\\d$/.test(t[1]) && t[1] !== '0:00' && !${video}.paused`, 10_000));
  await shot(ff, 'phone-player');

  await check('3: controls: the chrome fades while it plays untouched', () => ff.until(`return document.querySelector('.player').classList.contains('chrome-hidden')`, 8_000));
  await shot(ff, 'phone-player-clean');

  const tap = (xShare) => q(`const s = document.querySelector('.player-surface'), r = s.getBoundingClientRect();
    s.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerType: 'touch', clientX: r.left + r.width * ${xShare}, clientY: r.top + r.height / 2 }))`);
  await tap(0.5);
  await check('3: controls: a tap on the picture brings the chrome back', async () => (await q(`return !document.querySelector('.player').classList.contains('chrome-hidden')`)) === true);
  await tap(0.5);
  await check('3: controls: another tap hides it', async () => (await q(`return document.querySelector('.player').classList.contains('chrome-hidden')`)) === true);

  const before = await q(`return ${video}.currentTime`);
  await tap(0.9); await sleep(80); await tap(0.9); await sleep(80); await tap(0.9);
  await check('3: controls: a double tap on the right jumps 10 s, a third tap adds 10 more', async () => {
    const r = await q(`return { text: document.querySelector('.player-ripple').textContent, shown: !document.querySelector('.player-ripple').hidden }`);
    const t = await ff.until(`const v = ${video}; return !v.seeking && v.currentTime`, 20_000);
    return (r.shown && r.text === '+20 s' && t >= before + 18 && t < before + 26) || Promise.reject(new Error(`${JSON.stringify(r)}, ${before} -> ${t}`));
  });
  await shot(ff, 'phone-player-jump');

  await q(`${video}.pause()`);
  await check('3: controls: paused, the chrome stays and the button says "Abspielen"', async () => {
    await sleep(3500);
    const r = await q(`return { hidden: document.querySelector('.player').classList.contains('chrome-hidden'), label: document.querySelector('.player-play').getAttribute('aria-label') }`);
    return (!r.hidden && r.label === 'Abspielen') || Promise.reject(new Error(JSON.stringify(r)));
  });
  await shot(ff, 'phone-player-paused');

  await check('3: controls: the seek bar jumps once, where it was let go', async () => {
    const r = await q(`const b = document.querySelector('.player-seek'), r = b.getBoundingClientRect(), v = ${video}; let seeks = 0;
      v.addEventListener('seeking', () => seeks++);
      const ev = (type, x) => b.dispatchEvent(new PointerEvent(type, { bubbles: true, pointerId: 7, pointerType: 'touch', clientX: r.left + r.width * x, clientY: r.top + r.height / 2 }));
      ev('pointerdown', 0.2); ev('pointermove', 0.3); ev('pointermove', 0.4);
      const shown = document.querySelector('.player-time').textContent, mid = v.currentTime;
      ev('pointerup', 0.5);
      return new Promise((ok) => setTimeout(() => ok({ seeks, shown, mid, t: v.currentTime, d: v.duration }), 300))`);
    const want = r.d / 2;
    return (r.seeks === 1 && Math.abs(r.t - want) < 1) || Promise.reject(new Error(JSON.stringify(r)));
  });

  await check('3: controls: the play button plays, the k key pauses', async () => {
    await q(`document.querySelector('.player-play').click()`);
    await ff.until(`return !${video}.paused`, 10_000);
    await q(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'k', bubbles: true }))`);
    return ff.until(`return ${video}.paused`, 5_000);
  });

  await ff.setWindow(844, 390);
  await sleep(400);
  await check('3: controls: landscape - the picture fills the window, the chrome inside', async () => {
    const r = await q(`const box = (s) => { const b = document.querySelector(s).getBoundingClientRect(); return [b.left, b.top, b.right, b.bottom].map(Math.round); };
      return { w: innerWidth, h: innerHeight, video: box('.player video'), bottom: box('.player-bottom'), bar: box('.player-bar') }`);
    const ok = r.video.join() === [0, 0, r.w, r.h].join() && r.bottom[3] <= r.h && r.bar[1] >= 0 && r.bar[3] <= r.bottom[1];
    return ok || Promise.reject(new Error(JSON.stringify(r)));
  });
  await shot(ff, 'phone-player-landscape');
  await ff.setWindow(390, 844);
  await sleep(400);
  await q(`${video}.play()`);
}
