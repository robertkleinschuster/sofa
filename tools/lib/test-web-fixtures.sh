# test-web's fixtures (sourced by tools/test-web; $SRC, $T set): a certificate for the test name, the
# media (H.264/AAC fMP4 pair, a stored YouTube video's VP9 or AV1 + Opus WebM, a mediathek's MP4, an
# ORF-like HLS presentation), and a Range-capable local source (serve_media, its port in MP).
NAME=sofa-test.invalid
/opt/local/bin/openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout "$T/k.pem" -out "$T/c.pem" \
  -days 2 -subj "/CN=$NAME" -addext "subjectAltName=DNS:$NAME" 2>/dev/null || { echo "openssl failed"; exit 1; }
mkdir -p "$T/media/x"
cp "$SRC/tests/fixtures/web/video.mp4" "$SRC/tests/fixtures/web/audio.mp4" "$T/media/x/"
# a stored YouTube video's kind of tracks: VP9 (50 fps, a keyframe every second - WebM cues) + Opus, 60 s
/opt/local/bin/ffmpeg -v error -y -f lavfi -i testsrc2=size=640x360:rate=50 -t 60 -c:v libvpx-vp9 -b:v 300k -g 50 -deadline realtime -cpu-used 8 \
  "$T/media/x/v.webm" && /opt/local/bin/ffmpeg -v error -y -f lavfi -i sine=f=440:d=60 -c:a libopus -b:a 48k "$T/media/x/a.webm" \
  || { echo "ffmpeg failed"; exit 1; }
# ... and its AV1 kind (SVT-AV1, closed GOPs, a keyframe every second; SVT reports to stderr itself)
/opt/local/bin/ffmpeg -v error -y -f lavfi -i testsrc2=size=640x360:rate=50 -t 60 -c:v libsvtav1 -preset 12 -crf 45 -g 50 \
  -svtav1-params irefresh-type=2 "$T/media/x/v-av1.webm" 2>"$T/svtav1.log" || { echo "ffmpeg (AV1) failed"; cat "$T/svtav1.log"; exit 1; }
# a mediathek's kind of file: H.264 720p50 + AAC in one MP4 (small: 12 s, a static-ish pattern)
/opt/local/bin/ffmpeg -v error -y -f lavfi -i testsrc2=size=1280x720:rate=50 -f lavfi -i sine=d=12 -t 12 -c:v libx264 -preset ultrafast \
  -b:v 400k -pix_fmt yuv420p -c:a aac -movflags +faststart "$T/media/x/file.mp4" || { echo "ffmpeg failed"; exit 1; }
# an on-demand HLS presentation as ORF sends it: a video-only variant and a separate audio rendition (a
# master), MPEG-TS whose timestamps don't start at 0 (10 s + the muxer's 1.4 s; the AAC's priming earlier)
mkdir -p "$T/media/hls" && (cd "$T/media/hls" && /opt/local/bin/ffmpeg -v error -y -f lavfi -i testsrc2=size=640x360:rate=50 -f lavfi -i sine=f=440 -t 12 \
  -map 0:v -map 1:a -c:v libx264 -preset ultrafast -g 50 -pix_fmt yuv420p -c:a aac -output_ts_offset 10 -f hls -hls_time 4 -hls_playlist_type vod \
  -hls_segment_filename 's_%v_%d.ts' -master_pl_name master.m3u8 -var_stream_map "v:0,agroup:aud a:0,agroup:aud,default:yes" 'p_%v.m3u8') \
  || { echo "ffmpeg failed"; exit 1; }
# live_media SECONDS: a live channel as a broadcaster sends it (Das Erste's kind: a master, a video variant
# and a separate audio rendition, 2-s segments, a sliding window of a minute) - here H.264 640x360 50 fps with a
# keyframe every 2 s and AAC in MPEG-TS (ADTS), made as it plays (ffmpeg -re) for SECONDS; its PID in LIVEGEN
live_media() {
  mkdir -p "$T/media/live"
  (cd "$T/media/live" && exec /opt/local/bin/ffmpeg -v error -re -f lavfi -i testsrc2=size=640x360:rate=50 -f lavfi -i sine=f=440:sample_rate=48000 \
    -t "$1" -map 0:v -map 1:a -c:v libx264 -preset ultrafast -g 100 -keyint_min 100 -sc_threshold 0 -pix_fmt yuv420p -b:v 600k -c:a aac -b:a 128k \
    -f hls -hls_time 2 -hls_list_size 30 -hls_flags delete_segments+independent_segments+temp_file -hls_segment_filename 'l_%v_%d.ts' \
    -master_pl_name master.m3u8 -var_stream_map "v:0,agroup:aud a:0,agroup:aud,default:yes" 'l_%v.m3u8' 2>"$T/live.log") & LIVEGEN=$!
}
cat > "$T/srv.py" <<'PY'
import http.server, sys, os
ROOT = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        try: self.serve()
        except (BrokenPipeError, ConnectionResetError): pass   # a reader that has what it wanted (a probe, a seek)
    def serve(self):
        F = os.path.join(ROOT, self.path.lstrip("/"))
        if not os.path.isfile(F): self.send_response(404); self.end_headers(); return
        size = os.path.getsize(F); start, end = 0, size
        r = self.headers.get("Range", "")
        if r.startswith("bytes=") and "," not in r:
            a, _, z = r[6:].partition("-"); start = int(a or 0); end = min(size, int(z) + 1) if z else size
            if start >= size: self.send_response(416); self.send_header("Content-Range", "bytes */%d" % size); self.end_headers(); return
            self.send_response(206); self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end - 1, size))
        else: self.send_response(200)
        self.send_header("Content-Length", str(end - start)); self.send_header("Content-Type", "video/mp4"); self.end_headers()
        with open(F, "rb") as f: f.seek(start); self.wfile.write(f.read(end - start))
s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
with open(sys.argv[2] + ".tmp", "w") as f: f.write(str(s.server_address[1]))
os.rename(sys.argv[2] + ".tmp", sys.argv[2])
s.serve_forever()
PY
# serve_media: the local source (again after test 13 took it away), its port in MP
serve_media() {
  rm -f "$T/media.port"
  /opt/local/bin/python3.14 -I "$T/srv.py" "$T" "$T/media.port" & SRV=$!
  for i in $(seq 1 150); do [ -s "$T/media.port" ] && break; sleep 0.1; done
  MP=$(cat "$T/media.port")
}
