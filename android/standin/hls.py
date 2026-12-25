"""Cuts clip.es (MakeClip.java) into an HLS playlist with MPEG-TS segments of about SEGMENT seconds."""
import os
import struct

SEGMENT = 4
PMT, VIDEO, AUDIO = 0x1000, 0x100, 0x101


def samples(path):
    data = open(path, 'rb').read()
    at = 0
    while at < len(data):
        kind, key, us, n = struct.unpack_from('>cBqi', data, at)
        at += 14
        yield kind == b'v', key == 1, us, data[at:at + n]
        at += n


def crc(data):
    c = 0xFFFFFFFF
    for b in data:
        c ^= b << 24
        for _ in range(8):
            c = (c << 1 ^ 0x04C11DB7 if c & 0x80000000 else c << 1) & 0xFFFFFFFF
    return struct.pack('>I', c)


def section(table, number, body):
    s = bytes([table]) + struct.pack('>H', 0xB000 | len(body) + 9) + struct.pack('>H', number) + b'\xC1\0\0' + body
    return b'\0' + s + crc(s)


def adts(n):
    """The header of an AAC-LC frame, 48 kHz, stereo."""
    n += 7
    return bytes([0xFF, 0xF1, 0x4C, 0x80 | n >> 11, n >> 3 & 0xFF, (n & 7) << 5 | 0x1F, 0xFC])


class Segment:
    def __init__(self, counters):
        self.out, self.counters = bytearray(), counters
        self.packets(0, section(0, 1, struct.pack('>HH', 1, 0xE000 | PMT)))
        streams = b''.join(struct.pack('>BHH', t, 0xE000 | pid, 0xF000) for t, pid in ((0x1B, VIDEO), (0x0F, AUDIO)))
        self.packets(PMT, section(2, 1, struct.pack('>HH', 0xE000 | VIDEO, 0xF000) + streams), )

    def sample(self, video, key, us, data):
        t = us * 9 // 100 + 90000
        stamp = bytes([0x21 | t >> 29 & 0xE]) + struct.pack('>HH', (t >> 14 & 0xFFFE) | 1, (t << 1 & 0xFFFE) | 1)
        data = b'\0\0\0\1\x09\xF0' + data if video else adts(len(data)) + data
        length = 0 if video else len(data) + 8
        pes = b'\0\0\1' + (b'\xE0' if video else b'\xC0') + struct.pack('>H', length) + b'\x80\x80\x05' + stamp + data
        clock = None
        if video:
            base = t - 9000
            clock = bytes([0x50 if key else 0x10]) + struct.pack('>IH', base >> 1, (base & 1) << 15 | 0x7E00)
        self.packets(VIDEO if video else AUDIO, pes, clock)

    def packets(self, pid, data, clock=None):
        first = True
        while data or first:
            field = clock if first and clock else None
            room = 184 - (len(field) + 1 if field else 0)
            part, data = data[:room], data[room:]
            pad = room - len(part)
            if pid in (0, PMT): part, pad = part + b'\xFF' * pad, 0   # a section is filled up behind it
            if pad and field: field += b'\xFF' * pad
            elif pad: field = b'' if pad == 1 else b'\0' + b'\xFF' * (pad - 2)
            n = self.counters[pid] = (self.counters.get(pid, -1) + 1) % 16
            self.out += struct.pack('>BHB', 0x47, (0x4000 if first else 0) | pid, (0x10 if field is None else 0x30) | n)
            if field is not None: self.out += bytes([len(field)]) + field
            self.out += part
            first = False


def cut(folder):
    """Writes 0.ts, 1.ts … and gives their lengths in seconds."""
    counters, segment, start, last, lengths = {}, None, 0, 0, []

    def close(end):
        with open(os.path.join(folder, '%d.ts' % len(lengths)), 'wb') as f: f.write(segment.out)
        lengths.append((end - start) / 1e6)

    for video, key, us, data in samples(os.path.join(folder, 'clip.es')):
        if video and key and (segment is None or us - start >= SEGMENT * 1_000_000):
            if segment: close(us)
            segment, start = Segment(counters), us
        if segment: segment.sample(video, key, us, data)
        last = max(last, us)
    close(last + 100_000)
    return lengths


def playlist(lengths, live=False):
    lines = ['#EXTM3U', '#EXT-X-VERSION:3', '#EXT-X-TARGETDURATION:%d' % (max(lengths) + 1), '#EXT-X-MEDIA-SEQUENCE:0']
    if not live: lines.append('#EXT-X-PLAYLIST-TYPE:VOD')
    for i, s in enumerate(lengths): lines += ['#EXTINF:%.3f,' % s, '%d.ts' % i]
    return '\n'.join(lines + ([] if live else ['#EXT-X-ENDLIST'])) + '\n'
