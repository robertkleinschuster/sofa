// The extension's content script in the isolated world (document_start): joins the engine page's
// private MessagePort (page-main.ts) to Sofa over one WebSocket to Sofa's loopback server. Commands
// come as text (a JSON array); answers and events go back batched per task - JSON text, or the
// binary container when they carry bytes (protocol.ts encodeUpload). Sofa writes config.json
// ({port, token}) into the extension before it starts Firefox.
//
// The socket is this script's own, not a background page's: every extension message between a
// content script and a background crosses the parent process as a StructuredCloneHolder that only
// the parent's rare garbage collections free - with media on that hop the parent kept every relayed
// byte (305 MB of holders after 600 MB, measured 2026-12-09, docs/youtube-engine.md "Channel").
// The page sees nothing of it: the isolated world's objects are not the page's, an MV2 content
// script's connection is exempt from the page's CSP, and WebSockets have no resource timing.
import { HELLO, encodeUpload } from './protocol.ts';
import type { Answer, Command, EventMessage, Upload } from './protocol.ts';

declare const browser: { runtime: { getURL(path: string): string } };

interface BridgeConfig { port: number; token: string }

// Sofa unreachable: reconnects at most this far apart - a restarted Sofa takes the running browser
// over (SFYTBrowser) and is back within seconds; loopback retries cost nothing
const RECONNECT_MAX_MS = 2000;
// events kept while Sofa is away (log lines, a block): the newest, up to this many
const MAX_HELD_EVENTS = 500;

function receivePort(): Promise<MessagePort> {
  return new Promise((ok) => {
    const take = (e: MessageEvent): void => {
      if (e.source !== window || typeof e.data !== 'object' || e.data === null || !(HELLO in e.data) || !e.ports[0]) return;
      e.stopImmediatePropagation();
      window.removeEventListener('message', take, true);
      ok(e.ports[0]);
    };
    window.addEventListener('message', take, true);
  });
}

/** Relays between the engine page and Sofa for the life of this document. */
function relay(page: MessagePort, url: string): void {
  let socket: WebSocket | null = null;
  // Commands go to the page under ids of their own: an answer is Sofa's only on the connection that
  // asked (a restarted Sofa counts from 1 again - the old one's late answer must not answer it)
  let nextId = 1;
  const asked = new Map<number, { id: number; socket: WebSocket }>();
  let held: Upload = { answers: [], events: [] };
  let flushQueued = false;

  const flush = (): void => {
    flushQueued = false;
    if (socket?.readyState !== WebSocket.OPEN || (!held.answers.length && !held.events.length)) return;
    const batch = held;
    held = { answers: [], events: [] };
    socket.send(encodeUpload(batch));
  };
  const queueFlush = (): void => { if (!flushQueued) { flushQueued = true; setTimeout(flush, 0); } };

  page.onmessage = (e: MessageEvent) => {
    const m: unknown = e.data;
    if (typeof m === 'object' && m !== null && 'event' in m) {
      held.events.push((m as EventMessage).event);
      if (held.events.length > MAX_HELD_EVENTS) held.events.splice(0, held.events.length - MAX_HELD_EVENTS);
    } else {
      const a = m as Answer;
      const to = asked.get(a.id);
      asked.delete(a.id);
      if (!to || to.socket !== socket) return;   // asked on an earlier connection
      held.answers.push({ ...a, id: to.id });
    }
    queueFlush();
  };

  let retry = 250;
  const open = (): void => {
    const ws = new WebSocket(url);
    socket = ws;
    ws.onopen = () => { retry = 250; flush(); };
    ws.onmessage = (e: MessageEvent) => {
      if (typeof e.data !== 'string') return;
      let list: unknown;
      try { list = JSON.parse(e.data); } catch { return; }
      for (const c of Array.isArray(list) ? list : []) {
        if (typeof c !== 'object' || c === null || typeof (c as Partial<Command>).id !== 'number') continue;
        const local = nextId++;
        asked.set(local, { id: (c as Command).id, socket: ws });
        // an unknown method goes on too: the page answers it (protocol.ts unknownCommand)
        page.postMessage({ ...(c as object), id: local });
      }
    };
    ws.onclose = () => {
      if (socket !== ws) return;
      socket = null;
      held.answers = [];   // for the Sofa of that connection
      for (const [k, v] of asked) if (v.socket === ws) asked.delete(k);
      setTimeout(open, retry);
      retry = Math.min(RECONNECT_MAX_MS, retry * 2);
    };
  };
  open();
}

if (window === window.top) {
  const config: Promise<BridgeConfig> = fetch(browser.runtime.getURL('config.json')).then((r) => r.json() as Promise<BridgeConfig>);
  void Promise.all([receivePort(), config]).then(([page, cfg]) =>
    relay(page, `ws://127.0.0.1:${cfg.port}/engine/ws?token=${encodeURIComponent(cfg.token)}`));
}
