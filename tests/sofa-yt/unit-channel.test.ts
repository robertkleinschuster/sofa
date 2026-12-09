// The extension's channel offline: the built extension (tools/build-yt-engine) in headless Firefox on
// a local page instead of youtube.com (its content-script matches rewritten, page.js replaced by
// fixtures/channel-page.js, which answers like the engine), Sofa's role played by enginehost.ts. No
// request leaves the machine.
//
// Regression 2026-12-08: the browser grew by ~25 MB per minute of playback until the 3000 MB limit
// restarted it mid-video. Media went page -> bridge -> runtime.Port -> background -> WebSocket; every
// extension message crosses the parent process as a StructuredCloneHolder that only the parent's
// rare garbage collections free, so the parent kept the relayed bytes (305 MB of holders after
// 600 MB, Firefox's own memory report). The bridge now holds the WebSocket itself; media never
// passes the parent's JS. The page must see nothing of that connection.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { FIX, tempDir, until } from './helpers.ts';
import { FIREFOX, bidi, launchFirefox, writeProfile } from './firefox.ts';
import { EXTENSION_PREFS, installExtension, startEngineHost } from './enginehost.ts';

const EXTENSION = process.env.SOFA_YT_EXTENSION || '';
const READS = 96;               // 1 MB each: with the old relay ~96 MB of holders stayed in the parent
const HOLDER_LIMIT_MB = 8;      // what the parent may hold in StructuredCloneHolders afterwards

// what a page could notice: a WebSocket made through its own constructor, a CSP violation (with a
// report to its server), a resource-timing entry of the extension's traffic
const PAGE = `<!doctype html><title>channel</title><script src="/spy.js"></script>`;
const SPY = `(() => {
  const tell = (what) => navigator.sendBeacon('/spy', what);
  const W = window.WebSocket;
  window.WebSocket = function (...a) { tell('websocket ' + a[0]); return new W(...a); };
  window.addEventListener('securitypolicyviolation', (e) => tell('csp ' + e.blockedURI));
  setInterval(() => { for (const e of performance.getEntriesByType('resource')) if (!/\\/(spy(\\.js)?|favicon\\.ico)$/.test(e.name)) tell('timing ' + e.name); }, 500);
})();`;

type Reply<T> = { ok: true; value: T } | { ok: false; status: number; body: { error: string } };

/** The parent's memory reports (Firefox's about:memory numbers) over BiDi, by path (bytes). */
async function parentReports(url: string): Promise<Map<string, number>> {
  const b = await bidi(url);
  try {
    await b.send('session.new', { capabilities: {} });
    const tree = await b.send('browsingContext.getTree', { 'moz:scope': 'chrome' }) as { contexts: { context: string }[] };
    const fn = `async () => {
      const mgr = Cc['@mozilla.org/memory-reporter-manager;1'].getService(Ci.nsIMemoryReporterManager);
      const out = [];
      await new Promise((done) => mgr.getReports((proc, path, kind, units, amount) => { if (!proc && units === 0) out.push([path, amount]); }, null, done, null, false));
      return JSON.stringify(out);
    }`;
    const r = await b.send('script.callFunction', { functionDeclaration: fn, target: { context: tree.contexts[0]!.context }, awaitPromise: true, 'moz:scope': 'chrome' }) as
      { type: string; result?: { value: string } };
    assert.equal(r.type, 'success', 'memory report of the parent');
    const m = new Map<string, number>();
    for (const [p, a] of JSON.parse(r.result!.value) as [string, number][]) m.set(p, (m.get(p) ?? 0) + a);
    return m;
  } finally {
    b.close();
  }
}

test('channel: the bridge relays commands, answers with media and events; the parent keeps no media; the page sees nothing', {
  skip: (!fs.existsSync(FIREFOX) && 'Firefox missing') || (!fs.existsSync(path.join(EXTENSION, 'manifest.json')) && 'extension not built (tools/build-yt-engine)'),
  timeout: 120000,
}, async () => {
  const seen: string[] = [];
  const server = http.createServer((req, res) => {
    if (req.url === '/') {
      res.writeHead(200, { 'Content-Type': 'text/html', 'Content-Security-Policy': "default-src 'self'; connect-src 'self'; report-uri /spy" }).end(PAGE);
    } else if (req.url === '/spy.js') {
      res.writeHead(200, { 'Content-Type': 'text/javascript' }).end(SPY);
    } else if (req.url === '/spy') {
      let body = '';
      req.on('data', (d: Buffer) => { body += d; });
      req.on('end', () => { seen.push(body); res.writeHead(204).end(); });
    } else res.writeHead(404).end();
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  const port = (server.address() as { port: number }).port;

  const host = await startEngineHost();
  const dir = tempDir('sofa-yt-channel-');
  const profile = path.join(dir, 'profile');
  // youtube.com is a public https origin and Sofa loopback: Firefox's Local Network Access checks
  // that hop for a page. The test page counts as public (address-space override) with the checks at
  // their strictest - the bridge's socket must pass them as the extension's, not the page's
  writeProfile(profile, {
    ...EXTENSION_PREFS, 'network.lna.enabled': true, 'network.lna.blocking': true, 'network.lna.websocket.enabled': true,
    'network.lna.address_space.public.override': `127.0.0.1:${port}`,
  });
  const ext = path.join(dir, 'built');
  fs.cpSync(EXTENSION, ext, { recursive: true });
  const manifest = JSON.parse(fs.readFileSync(path.join(ext, 'manifest.json'), 'utf8')) as { content_scripts: { matches: string[] }[] };
  for (const cs of manifest.content_scripts) cs.matches = ['http://127.0.0.1/*'];
  fs.writeFileSync(path.join(ext, 'manifest.json'), JSON.stringify(manifest));
  fs.copyFileSync(path.join(FIX, 'channel-page.js'), path.join(ext, 'page.js'));
  installExtension(profile, ext, host);

  process.env.MOZ_REMOTE_ALLOW_SYSTEM_ACCESS = '1';   // the memory report (chrome scope); nothing else uses it
  const ff = await launchFirefox(profile, { url: `http://127.0.0.1:${port}/` });
  try {
    assert.ok(await until(async () => {
      try { return (await host.callWithin<Reply<{ probe: boolean }>>(2000, 'health')).ok; } catch { return false; }
    }, 60000, 250), 'the page answers over the bridge');
    assert.ok(await until(() => host.events.some((e) => e.type === 'log' && e.line === 'channel page ready'), 5000, 50), 'an event of the page reaches Sofa');

    for (let i = 0; i < READS; i++) {
      const r = await host.call<Reply<{ total: number; data: Uint8Array }>>('read', 1 << 20, i * 1000);
      assert.ok(r.ok, `read ${i}`);
      const d = r.value.data;
      assert.ok(d instanceof Uint8Array && d.length === 1 << 20, `read ${i}: 1 MB of bytes (not JSON)`);
      const w = new DataView(d.buffer, d.byteOffset, d.byteLength);
      assert.equal(w.getUint32(0, true), i * 1000, `read ${i}: first word`);
      assert.equal(w.getUint32(d.length - 4, true), (i * 1000 + (1 << 18) - 1) >>> 0, `read ${i}: last word`);
    }
    const unknown = await host.call<unknown>('index', 'x').then(() => 'answered', (e: Error) => e.message);
    assert.match(String(unknown), /unknown engine call/, 'an unknown call is answered, not dropped');

    const reports = await parentReports(ff.url);
    const holders = [...reports].filter(([p]) => p.startsWith('explicit/dom/structured-clone-holder/')).reduce((n, [, a]) => n + a, 0) / 1048576;
    assert.ok(holders < HOLDER_LIMIT_MB, `the parent holds ${holders.toFixed(1)} MB of relayed messages after ${READS} MB of media (limit ${HOLDER_LIMIT_MB})`);

    await new Promise((r) => setTimeout(r, 1500));   // the spy's timing scan runs every 500 ms
    assert.deepEqual(seen, [], 'the page saw nothing of the channel');
  } finally {
    await ff.stop();
    await host.close();
    server.close();
  }
});
