# test-web's live section (sourced by tools/test-web after the others, its helpers and $MP set): test 17 -
# a live channel (live_media, tools/lib/test-web-fixtures.sh) through Sofa's own live HLS (docs/streaming.md
# "Lives"): instance l for an AV1 client and the fallbacks, instance m with an encoder too slow for real time.
echo "==> instance l: a live channel for an AV1 client"
live_media 400
# the channel has run a while (its window holds more than the job's 12-s start, docs/streaming.md "Lives")
for i in $(seq 1 300); do n=$(grep -c '^l_0_' "$T/media/live/l_0.m3u8" 2>/dev/null); [ "${n:-0}" -ge 8 ] && break; sleep 0.1; done
PEERS=$OWN2
EXTRA="SOFA_TRANSCODE_IDLE=6"
start l "http://127.0.0.1:$MP/media/live/master.m3u8"
U="https://$NAME:$PORT"
LIVE=$(itemjson example:2 | /opt/local/bin/python3.14 -I -c 'import json,sys; d=json.load(sys.stdin); d["kind"]=1; print(json.dumps(d))')
lplay() { C -d "$(body "$LIVE" formats="$1")" "$U/api/v1/play"; }
P=$(lplay '["av01","hvc1","avc1","mp4a"]'); SID=$(echo "$P" | json 'd.get("stream","")')
check "17: a live channel for an AV1 client: Sofa's own live HLS, AV1 + the AAC copied" "$(echo "$P" | json 'd["kind"] + " " + d.get("segmented","-") + " " + str(d["live"])')" "hls libsvtav1+copy True"
logged 'transcode: live h264 640x360 50 fps \+ aac -> libsvtav1 640x360 50 fps' 5 && ok "17: ... planned: AV1 at the channel's 50 fps, slower: 25 fps, the H.264 copied" || bad "17: plan: $(grep 'transcode: live' "$LOG" | tail -1)"
PL=$(C "$U/m/$SID/index.m3u8")
has "17: a live playlist: its media sequence" "$PL" "#EXT-X-MEDIA-SEQUENCE:0"
has "17: ... the init section" "$PL" '#EXT-X-MAP:URI="init/0.mp4"'
case "$PL" in *ENDLIST*|*PLAYLIST-TYPE*) bad "17: ENDLIST or a playlist type in a live playlist";; *) ok "17: ... no ENDLIST, no playlist type";; esac
N=$(echo "$PL" | grep -c '^#EXTINF:4.000,')
[ "$N" -ge 3 ] && ok "17: ... answered with the player's three 4-s segments ($N)" || bad "17: $N segments of 4 s: $PL"
# lseg STREAM INIT N...: an init and those segments, one file ($T/seg.mp4); prints the HTTP codes
lseg() {
  local sid=$1 codes; codes=$(C -o "$T/seg.mp4" "$U/m/$sid/init/$2.mp4" -w '%{http_code}'); shift 2
  for n in "$@"; do codes="$codes $(C -o "$T/one.m4s" "$U/m/$sid/s/$n.m4s" -w '%{http_code}')"; cat "$T/one.m4s" >> "$T/seg.mp4"; done
  echo "$codes"
}
check "17: init and segments 0-2 answer" "$(lseg $SID 0 0 1 2)" "200 200 200 200"
F=$(probe "$T/seg.mp4" | facts 4)
has "17: AV1 + AAC" "$F" "codecs=av1,aac"
has "17: 12 s at 50 fps from the channel's start (+10 s), a keyframe opening each segment, no gap" "$F" "video=600 first=10.000 keys=[10.0, 14.0, 18.0] maxgap=0.020"
A0=$(echo "$F" | sed -n 's/.*audio=[0-9]* first=\([0-9.]*\).*/\1/p')
/opt/local/bin/python3.14 -I -c "import sys; sys.exit(0 if abs($A0 - 10.0) < 0.05 else 1)" && ok "17: ... the audio with it ($A0)" || bad "17: audio starts at $A0"
logged "live: stream ${SID:0:6} segment 0: 4.00 s made in [0-9.]+ s of work" 5 && ok "17: the job's pace is logged" || bad "17: no pace line"
# the window slides as the channel goes on (the player asks every few seconds)
for i in $(seq 1 25); do PL=$(C "$U/m/$SID/index.m3u8"); case "$PL" in *"MEDIA-SEQUENCE:0"*) sleep 2;; *) break;; esac; done
SEQ=$(echo "$PL" | sed -n 's/#EXT-X-MEDIA-SEQUENCE://p')
[ "${SEQ:-0}" -ge 1 ] && ok "17: the window slides (media sequence $SEQ)" || bad "17: the playlist did not slide: $PL"
check "17: ... six segments listed" "$(echo "$PL" | grep -c '^s/')" 6
LAST=$(echo "$PL" | grep '^s/' | tail -1 | sed 's|s/\([0-9]*\)\.m4s|\1|')
check "17: the newest three segments answer" "$(lseg $SID 0 $((LAST-2)) $((LAST-1)) $LAST)" "200 200 200 200"
F=$(probe "$T/seg.mp4" | facts 4)
W0=$(/opt/local/bin/python3.14 -I -c "print('%.1f' % (10 + 4 * ($LAST - 2)))")
has "17: ... continuous on the same timeline, a keyframe opening each" "$F" "video=600 first=$W0"
echo "$F" | grep -q "maxgap=0.020" && ok "17: ... no gap" || bad "17: gap: $F"
check "17: a segment far ahead: 404" "$(C -o /dev/null -w '%{http_code}' "$U/m/$SID/s/$((LAST+50)).m4s")" 404
# another device meanwhile: one encoder at a time - it gets the channel as it is
P2=$(IP='[::1]' lplay '["av01","avc1","mp4a"]')
check "17: another device while this one encodes: the channel as it is" "$(echo "$P2" | json 'd["kind"] + " " + d.get("segmented","-")')" "hls -"
IP='[::1]' closed "$(echo "$P2" | json 'd["stream"]')"
# nobody asks: the job stops; asked again, it runs again
logged "live: stream ${SID:0:6} idle - its job stops" 30 && ok "17: the job stops when nobody asks" || bad "17: no idle stop"
check "17: ... asked again, the playlist answers" "$(C -o /dev/null -w '%{http_code}' "$U/m/$SID/index.m3u8")" 200
logged "live: stream ${SID:0:6} asked again - its job runs" 5 && ok "17: ... and the job runs again" || bad "17: the job did not run again"
for i in $(seq 1 40); do PL=$(C "$U/m/$SID/index.m3u8"); case "$PL" in *init/1.mp4*) break;; esac; sleep 1; done
has "17: ... behind a discontinuity, with its own init" "$PL" '#EXT-X-DISCONTINUITY
#EXT-X-MAP:URI="init/1.mp4"'
closed "$SID"
logged "web: stream ${SID:0:6} ended \(closed by the client\)" 5 && ok "17: closing ends it" || bad "17: the stream did not end"
logged "live: stream ${SID:0:6} - its job ended \(closed\)" 10 && ok "17: ... its job with it" || bad "17: the job did not end"
check "17: ... its segments are gone" "$(C -o /dev/null -w '%{http_code}' "$U/m/$SID/s/0.m4s")" 410
P=$(lplay '["hvc1","avc1","mp4a"]')
check "17: the channel for a client without AV1: as it is" "$(echo "$P" | json 'd["kind"] + " " + d.get("segmented","-")')" "hls -"
has "17: ... its own playlist (H.264), relayed" "$(C "$U$(echo "$P" | json 'd["url"]')")" 'CODECS="avc1'
closed "$(echo "$P" | json 'd["stream"]')"
echo quit 1<>"$FIFO" 2>/dev/null; dev_wait_exit $APP || kill $APP 2>/dev/null

echo "==> instance m: a live encoder too slow for real time"
EXTRA="SOFA_LIVE_THROTTLE=6"
start m "http://127.0.0.1:$MP/media/live/master.m3u8"
U="https://$NAME:$PORT"
P=$(lplay '["av01","avc1","mp4a"]'); SID=$(echo "$P" | json 'd.get("stream","")')
check "17: a slow encoder: it starts in AV1" "$(echo "$P" | json 'd.get("segmented","-")')" "libsvtav1+copy"
logged "live: stream ${SID:0:6} - libsvtav1\+copy falls behind real time \([0-9.]+ s\): libsvtav1\+copy takes over" 60 && ok "17: ... behind by a segment: AV1 at half the frame rate" || bad "17: no step to 25 fps: $(grep "live: stream" "$LOG" | tail -3)"
logged "live: stream ${SID:0:6} job from segment [0-9]+ at [0-9.]+ s \(copy\+copy\)" 60 && ok "17: ... still behind: the channel's own video copied" || bad "17: no step to the copy: $(grep "live: stream" "$LOG" | tail -3)"
for i in $(seq 1 40); do PL=$(C "$U/m/$SID/index.m3u8"); case "$PL" in *init/2.mp4*) [ "$(echo "$PL" | sed -n '/init\/2.mp4/,$p' | grep -c '^s/')" -ge 2 ] && break;; esac; sleep 1; done
has "17: ... each behind a discontinuity with its own init" "$PL" '#EXT-X-DISCONTINUITY
#EXT-X-MAP:URI="init/2.mp4"'
COPYSEG=$(echo "$PL" | sed -n '/init\/2.mp4/,$p' | grep '^s/' | head -1 | sed 's|s/\([0-9]*\)\.m4s|\1|')
check "17: ... the copied segment answers" "$(lseg $SID 2 $COPYSEG)" "200 200"
F=$(probe "$T/seg.mp4" | facts 4)
has "17: ... H.264 + AAC" "$F" "codecs=h264,aac"
echo "$F" | grep -qE 'video=(19[0-9]|20[0-9]) .*keys=\[[0-9.]+(, [0-9.]+)?\] maxgap=0.020' && ok "17: ... 4 s at 50 fps from the channel's keyframes, no gap" || bad "17: copy segment: $F"
V0=$(echo "$F" | sed -n 's/^video=[0-9]* first=\([0-9.]*\).*/\1/p'); A0=$(echo "$F" | sed -n 's/.*audio=[0-9]* first=\([0-9.]*\).*/\1/p')
/opt/local/bin/python3.14 -I -c "import sys; sys.exit(0 if abs($A0 - $V0) < 0.05 else 1)" && ok "17: ... the audio starts with its video ($A0)" || bad "17: copy: video at $V0, audio at $A0"
HALF=$(echo "$PL" | sed -n '/init\/1.mp4/,/init\/2.mp4/p' | grep '^s/' | head -1 | sed 's|s/\([0-9]*\)\.m4s|\1|')
if [ -n "$HALF" ]; then
  check "17: ... a half-rate segment answers" "$(lseg $SID 1 $HALF)" "200 200"
  has "17: ... AV1 at 25 fps: 100 frames, a keyframe opening it" "$(probe "$T/seg.mp4" | facts 4)" "video=100"
else ok "17: (the half-rate segments slid out of the window already)"; fi
closed "$SID"
echo quit 1<>"$FIFO" 2>/dev/null; dev_wait_exit $APP || kill $APP 2>/dev/null
kill $LIVEGEN 2>/dev/null; wait $LIVEGEN 2>/dev/null; LIVEGEN=

