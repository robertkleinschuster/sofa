"""A stand-in Sofa on 127.0.0.1 for trying the Android app: its answers are built on api/examples, its videos
are the silent test clip, and it holds its state in memory (docs/android.md "Trying it out").

GET /set?key=value changes how it behaves: refuse, not_ready, down (pages answer 500), empty, slow (seconds
per media request), lost (streams answer 410), noplay, nofeatures; tv=busy|off puts a video on the TV. GET /log: what the app asked and sent."""
import http.server
import json
import os
import re
import struct
import sys
import threading
import time
import urllib.parse
import zlib

import hls

HERE = os.path.dirname(os.path.abspath(__file__))
EXAMPLES = os.path.join(HERE, '..', '..', 'api', 'examples')
FOLDER, PORT = sys.argv[1], int(sys.argv[2])
LENGTHS = hls.cut(FOLDER)
DURATION = sum(LENGTHS)
SWITCHES, LOG, LOCK = {}, [], threading.RLock()


def example(name):
    with open(os.path.join(EXAMPLES, name + '.200.json'), encoding='utf-8') as f: return json.load(f)


VIDEO = example('mark')['item']
LIGHT = dict(accent='rgba(216,0,27,1)', accentText='rgba(255,255,255,1)', background='rgba(238,239,241,1)',
             backgroundTop='rgba(255,255,255,1)', surface='rgba(218,220,224,1)', text='rgba(20,20,20,1)',
             textDim='rgba(20,20,20,0.74)', focus='rgba(216,0,27,1)', progress='rgba(216,0,27,1)', seekBar='rgba(216,0,27,1)',
             wordmark='Hell', wordmarkColor='rgba(216,0,27,1)', headerMark='bar', headerMarkColor='rgba(216,0,27,1)',
             light=True, corner=6, uppercaseHeaders=True)


def png(seed, w=320, h=180):
    r, g, b = 60 + seed * 53 % 160, 60 + seed * 97 % 160, 60 + seed * 31 % 160
    rows = b''.join(b'\0' + bytes(c for x in range(w) for c in ((r, g, b) if (x // 40 + y // 40) % 2 else (r // 2, g // 2, b // 2))) for y in range(h))

    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b'')


ITEMS = {}


def item(ref, title, **more):
    """A video as Sofa sends it; `d` is what comes back with every question about it."""
    n = len(ITEMS) + 1
    i = dict(json.loads(json.dumps(VIDEO)), id='example:' + ref, title=title, img='/img/%d?u=x' % n, channelImg='/img/900?u=x', duration=DURATION, theme='example', later=False, **more)
    if i['kind'] == 'live': i.pop('duration')
    i['d'] = {'id': i['id'], 'title': title}
    ITEMS[i['id']] = i
    return i


LONG = 'Ein sehr langer Titel, der über mehr als zwei Zeilen geht, weil Donaudampfschifffahrtsgesellschaftskapitäne gern ausführlich erzählen'
NOW = time.time()
SHELF = [item('hls', 'HLS von vorn'), item('mp4', 'Datei', progress=0.4), item('cards', 'Mit Endkarten'), item('fail', 'Spielt nicht'),
         item('long', LONG, plot='Eine lange Beschreibung. ' * 40), item('seen', 'Gesehen', watched=True), item('drm', 'Geschützt', drm=True), item('new', 'Neues Video', badge='NEU')]
LIVE = [item('live', 'Sender Eins', kind='live', badge='LIVE', now=dict(title='Die Sendung', start=NOW - 900, end=NOW + 1800), next=dict(title='Die nächste', start=NOW + 1800, end=NOW + 5400))]
MANY = [item('many%d' % n, 'Video %d' % (n + 1)) for n in range(60)]
FOLDER_ITEM = dict(kind='folder', id='exampleshow:demo', title='Beispielsendung', showRef='exampleshow:demo', theme='example', img='/img/7?u=x', following=False, d=dict(id='exampleshow:demo'))


def tiles(style, count=6):
    return [dict(FOLDER_ITEM, id='exampleshow:%s%d' % (style, n), title='%s Nummer %d' % (style.capitalize(), n + 1), img='/img/%d?u=x' % (20 + n), d=dict(id='exampleshow:%s%d' % (style, n))) for n in range(count)]


def app_tile(app, title, tint):
    return dict(kind='action', open='app', arg=app, id='app:' + app, title=title, style='app', theme=app, tint=tint)


def pages(path, query):
    """The page asked for, or None."""
    apps = [app_tile('example', 'Beispiel', '#5b3fa8'), app_tile('hell', 'Hell', '#ffffff'), dict(kind='folder', id='downloads:', page='leer', title='Leere Seite', sub='12 MB belegt', style='app', tint='#2c3e50', theme='home', d=dict(id='downloads:'))]
    if path == 'home':
        return dict(theme='home', shelves=[dict(title='Weiterschauen', items=SHELF), dict(style='app', items=apps), dict(title='Jetzt live', items=LIVE),
                    dict(title='Kreise', style='circle', items=tiles('circle')), dict(title='Plakate', style='poster', items=tiles('poster')),
                    dict(title='Breit', style='wide', items=tiles('wide')), dict(title='Knöpfe', style='button', items=tiles('button'))])
    if path in ('app/example', 'app/hell'):
        theme = path[4:]
        return dict(theme=theme, shelves=[dict(title='Neues im Überblick', items=[dict(i, theme=theme) for i in SHELF]), dict(title='Sendungen', style='poster', items=[dict(i, theme=theme) for i in tiles('poster')]),
                                          dict(title='Alle', layout='grid', items=[dict(i, theme=theme) for i in MANY[:20]], more='20')])
    if path == 'page/leer': return example('page')
    if path == 'show':
        return dict(title=query.get('title') or 'Beispielsendung', subtitle='12 Folgen · seit 2019', theme='example', backdrop='/img/7?u=x', shelves=[dict(layout='grid', items=SHELF + MANY[:12])])
    return None


STREAMS, TV, WAITING, GEN = {}, {'now': None}, [], [1]


def changed():
    GEN[0] += 1


def tv_now():
    t = TV['now']
    if not t: return None
    at = t['position'] + (time.time() - t['at'] if t['state'] == 'playing' else 0)
    return dict(item=t['item'], state=t['state'], position=min(at, DURATION), duration=DURATION, live=False)


def tv_set(i=None, **new):
    t = TV['now'] = dict(TV['now'] or {}, **new) if i is None else dict(item=i, state='playing', position=0.0, at=time.time(), **new)
    t.setdefault('at', time.time())
    changed()


def downloads():
    """The TV's downloads take eight seconds each."""
    on_way = []
    for i in ITEMS.values():
        dl = i.get('dl') or {}
        if dl.get('state') != 'running': continue
        dl['progress'] = min(1, (time.time() - i['_since']) / 8)
        i['chip'] = '↓ %d %%' % (dl['progress'] * 100)
        changed()
        if dl['progress'] >= 1:
            i['dl'], i['chip'] = dict(state='done', progress=1), '↓'
        else: on_way.append(i)
    return on_way


def clean(o):
    if isinstance(o, dict): return {k: clean(v) for k, v in o.items() if not k.startswith('_')}
    return [clean(x) for x in o] if isinstance(o, list) else o


def end_cards():
    def card(kind, i, title, left, top, width, ratio):
        return dict(kind=kind, item=i, title=title, img='/img/%d?u=x' % (40 + int(left * 100)), left=left, top=top, width=width, aspectRatio=ratio, start=10)
    return [card('video', SHELF[0], 'HLS von vorn', 0.05, 0.1, 0.4, 1.7778), card('playlist', FOLDER_ITEM, 'Alle Beispiele', 0.55, 0.1, 0.4, 1.7778),
            card('channel', FOLDER_ITEM, 'Beispielsendung', 0.15, 0.6, 0.16, 1), card('follow', FOLDER_ITEM, 'Beispielsendung', 0.65, 0.6, 0.16, 1)]


class Refusal(Exception):
    def __init__(self, status, code, words, **more): self.status, self.body = status, dict(code=code, error=words, **more)


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *a): pass

    def send(self, status, body, kind='application/json', extra=()):
        if not isinstance(body, bytes): body = json.dumps(clean(body), ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(body)))
        for k, v in extra: self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self): self.answer(None)

    def do_POST(self): self.answer(json.loads(self.rfile.read(int(self.headers.get('Content-Length') or 0)) or b'{}'))

    def answer(self, body):
        url = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        path = url.path.strip('/')
        try:
            if path == 'set':
                SWITCHES.update((k, v if v not in ('0', '') else None) for k, v in query.items())
                if 'tv' in query: tv_set(SHELF[1] if query['tv'] == 'busy' else None) if query['tv'] == 'busy' else (TV.update(now=None), changed())
                return self.send(200, SWITCHES)
            if path == 'log': return self.send(200, '\n'.join(LOG[-60:]).encode(), 'text/plain')
            if not path.startswith(('img', 'api/v1/status')):
                sent = '' if body is None else ' ' + json.dumps({k: v.get('id') if k == 'item' else v for k, v in body.items()}, ensure_ascii=False)
                LOG.append('%s %s%s' % (time.strftime('%H:%M:%S'), urllib.parse.unquote(self.path), sent))
            if path.startswith('img/'): return self.send(200, png(int(path[4:])), 'image/png', [('Cache-Control', 'max-age=3600')])
            if path.startswith('m/'): return self.media(path)
            if path.startswith('api/v1/'): return self.send(200, self.api(path[7:], query, body))
            raise Refusal(404, 'not_found', 'Das gibt es hier nicht.')
        except Refusal as r: self.send(r.status, r.body)
        except (BrokenPipeError, ConnectionResetError): pass

    def media(self, path):
        _, stream, name = path.split('/')
        if stream not in STREAMS or SWITCHES.get('lost'): raise Refusal(410, 'stream_gone', 'Diese Wiedergabe ist beendet.')
        if SWITCHES.get('slow'): time.sleep(float(SWITCHES['slow']))
        if name == 'live.m3u8':   # a window of six segments that moves on
            at = int((time.time() - NOW) / hls.SEGMENT)
            lines = ['#EXTM3U', '#EXT-X-VERSION:3', '#EXT-X-TARGETDURATION:5', '#EXT-X-MEDIA-SEQUENCE:%d' % at, '#EXT-X-DISCONTINUITY-SEQUENCE:%d' % at]
            for n in range(at, at + 6): lines += ['#EXT-X-DISCONTINUITY', '#EXTINF:4.000,', '%d.ts?n=%d' % (n % (len(LENGTHS) - 1), n)]
            return self.send(200, '\n'.join(lines + ['']).encode(), 'application/vnd.apple.mpegurl')
        if name == 'index.m3u8': return self.send(200, hls.playlist(LENGTHS).encode(), 'application/vnd.apple.mpegurl')
        if not re.fullmatch(r'\d+\.ts|clip\.mp4', name): raise Refusal(404, 'not_found', 'Das gibt es hier nicht.')
        with open(os.path.join(FOLDER, name), 'rb') as f: data = f.read()
        kind = 'video/mp4' if name.endswith('mp4') else 'video/mp2t'
        part = re.fullmatch(r'bytes=(\d+)-(\d*)', self.headers.get('Range') or '')
        if not part: return self.send(200, data, kind, [('Accept-Ranges', 'bytes')])
        first, last = int(part[1]), int(part[2] or len(data) - 1)
        self.send(206, data[first:last + 1], kind, [('Content-Range', 'bytes %d-%d/%d' % (first, last, len(data)))])

    def api(self, path, query, body):
        if SWITCHES.get('refuse'):
            if path == 'hello': return dict(example('hello'), address=None, allowed=False, refusal='Dieses Gerät darf Sofa nicht benutzen.')
            raise Refusal(403, 'not_allowed', 'Dieses Gerät darf Sofa nicht benutzen.')
        if path == 'hello': return dict(example('hello'), address=None, **(dict(features=[]) if SWITCHES.get('nofeatures') else {}))
        if path == 'info':
            info = example('info')
            info['apps'].append(dict(id='hell', name='Helle Mediathek', search=True, channels=True, searchPlaceholder='Sendungen, Videos und Kanäle suchen'))
            info['themes']['hell'] = LIGHT
            return info
        if path == 'status': return self.status(query.get('since'))
        if path == 'search' and 'q' not in query: return dict(recent=['ein früheres Wort', 'noch eines'])
        if path == 'suggest': return dict(list=[query['q'] + s for s in (' eins', ' zwei', ' drei')])
        if path == 'search': return dict(theme=query['app'], shelves=[] if query['q'] == 'nichts' else [dict(title='Videos', layout='grid', items=SHELF + MANY[:9])])
        if path.startswith('more/'):
            at = int(path[5:])
            return dict(items=MANY[at:at + 20], more=at + 20 < len(MANY))
        if body is not None: return self.change(path, body)
        if SWITCHES.get('not_ready'): raise Refusal(503, 'not_ready', 'Sofa ist noch nicht bereit.')
        if SWITCHES.get('down'): raise Refusal(500, 'failed', 'Die Mediathek antwortet nicht. Versuche es später noch einmal.')
        page = pages(path, query)
        if page is None: raise Refusal(410, 'page_gone', 'Diese Seite ist nicht mehr da.')
        return dict(theme='home', shelves=[]) if SWITCHES.get('empty') else page

    def status(self, since):
        for _ in range(50):
            with LOCK:
                on_way = downloads()
                if since != str(GEN[0]): return dict(gen=str(GEN[0]), tv=tv_now(), downloads=on_way)
            time.sleep(0.5)
        return dict(gen=str(GEN[0]), tv=tv_now(), downloads=[])

    def change(self, path, body):
        downloads()
        i = ITEMS.get((body.get('item') or {}).get('id')) or FOLDER_ITEM
        if path.startswith('stream/'):
            if path[7:] not in STREAMS or SWITCHES.get('lost'): raise Refusal(404, 'stream_gone', 'Diese Wiedergabe ist beendet.')
            stream = STREAMS[path[7:]]
            if body.get('position') is not None: stream['item']['_at'] = body['position']
            if body['state'] == 'closed': STREAMS.pop(path[7:])
            return dict(ok=True)
        if path == 'play': return self.play(i)
        if path == 'state':
            for k in ('later', 'watched'):
                if k in body: i[k] = body[k]
            if 'follow' in body: i['following'] = body['follow']
            if body.get('watched') is False or 'forget' in body: i.pop('progress', None)
            if 'keep' in body: i['dl']['kept'] = body['keep']
            if body.get('download'): i.update(dl=dict(state='running', progress=0), _since=time.time())
            elif 'download' in body: i['dl'] = dict(state='none'); i.pop('chip', None)
            changed()
            return dict(item=i)
        if path == 'tv/play':
            t = TV['now']
            if t and t['item'] is not i and not body.get('replace'): raise Refusal(409, 'tv_busy', 'Am Fernseher läuft gerade ein anderes Video.', busy=dict(title=t['item']['title']))
            tv_set(i)
            if body.get('at') is not None: tv_set(position=body['at'], at=time.time())
            return dict(tv=tv_now())
        if path == 'tv/control':
            now = tv_now()
            if not now: raise Refusal(404, 'tv_idle', 'Am Fernseher läuft nichts.')
            a = body['action']
            if a == 'stop': TV['now'] = None; changed(); return dict(tv=None)
            if a == 'seek': time.sleep(0.7)   # long enough for a status answer to overtake it
            tv_set(position=body['position'] if a == 'seek' else now['position'], at=time.time(), state={'play': 'playing', 'pause': 'paused'}.get(a, now['state']))
            return dict(tv=tv_now())
        return dict(ok=True)

    def play(self, i):
        if SWITCHES.get('noplay'): raise Refusal(500, 'failed', 'Dieses Video ist gerade nicht abrufbar.')
        SWITCHES['lost'] = None
        stream, live, ref = 's%d' % (time.time() * 1000), i['kind'] == 'live', i['id'].split(':')[-1]
        STREAMS[stream] = dict(item=i)
        name = 'live.m3u8' if live else 'clip.mp4' if ref == 'mp4' else 'missing.ts' if ref == 'fail' else 'index.m3u8'
        cards = end_cards() if ref == 'cards' else []
        return dict(stream=stream, kind='file' if name == 'clip.mp4' else 'hls', url='/m/%s/%s' % (stream, name), start=i.get('_at', DURATION * (i.get('progress') or 0)),
                    duration=0 if live else DURATION, live=live, title=i['title'], endCards=cards)


http.server.ThreadingHTTPServer(('127.0.0.1', PORT), Handler).serve_forever()
