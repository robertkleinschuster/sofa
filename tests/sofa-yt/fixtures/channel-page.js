// unit-channel.test.ts: stands in for page.js (the engine) in the page world - the same MessagePort
// handshake with the extension's bridge, answering `health` and `read` (fresh bytes of a known
// pattern, as the engine's read() answers) and sending one event.
(() => {
  if (window !== window.top) return;
  const channel = new MessageChannel();
  const port = channel.port1;
  port.onmessage = (e) => {
    const c = e.data;
    if (!c || typeof c.id !== 'number') return;
    if (c.method === 'health') { port.postMessage({ id: c.id, value: { ok: true, value: { probe: true } } }); return; }
    if (c.method !== 'read') { port.postMessage({ id: c.id, error: `unknown engine call: ${c.method}` }); return; }
    const [n, seed] = c.args;
    const data = new Uint8Array(n);
    const words = new Uint32Array(data.buffer, 0, n >> 2);
    for (let i = 0; i < words.length; i++) words[i] = (seed + i) >>> 0;
    port.postMessage({ id: c.id, value: { ok: true, value: { total: n, mimeType: 'video/mp4', data } } });
  };
  port.postMessage({ event: { type: 'log', line: 'channel page ready' } });
  window.postMessage({ 'sofa-engine-hello-7f3c9a': true }, location.origin, [channel.port2]);
})();
