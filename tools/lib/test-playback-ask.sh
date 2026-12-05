# test-playback's way of talking to its instance (sourced by tools/test-playback after start/stop and
# its globals APP, FIFO, LOG are set): commands through the FIFO, marks in the log, and every check of an
# answer waits for that answer - a deadline, not a delay.
cmd() {
  if ! kill -0 "$APP" 2>/dev/null; then [ -z "${dead:-}" ] && bad "app not running (crashed?)"; dead=1; return; fi
  echo "$*" 1<>"$FIFO"
}
since() { log_since "$1" "$LOG"; }   # log lines written after mark $1
mark() { log_mark "$LOG"; }
# waitlog MARK PATTERN [TRIES]: until PATTERN appears after MARK (TRIES x 0.25 s, default 10 s)
waitlog() { for i in $(seq 1 ${3:-40}); do since $1 | grep -q "$2" && return 0; sleep 0.25; done; return 1; }
# shot FILE: screenshot, waits until it is written (a fixed sleep was flaky under load)
shot() { local m; m=$(mark); cmd "shot $1"; waitlog $m "dev: shot written $1" 40; }
keep() { [ -n "${PLAYTEST_SHOTS:-}" ] && [ -s "$1" ] && cp "$1" "$PLAYTEST_SHOTS/$INST-$(basename "$1")"; return 0; }   # per part: both keep a sofa.log
mpvtime() { since "$1" | grep 'mpv time-pos = ' | tail -1 | sed 's/.*= //'; }   # last reported position
pos() { local n; n=$(mark); cmd "mpvprop time-pos"; waitlog $n 'mpv time-pos = '; mpvtime $n; }   # asks mpv, waits for the answer
# Every check of an answer waits for that answer (a deadline, not a delay): under test-all's load the
# instance's main thread answered a FIFO command only seconds later (a fixed "sleep 0.5" after
# "mpvprop sid" failed 6b, 2026-12-05).
# mpvis PROP VALUE: asks mpv until PROP has VALUE (each answer awaited; 0 = it has)
mpvis() {
  local i n
  for i in $(seq 1 20); do
    n=$(mark); cmd "mpvprop $1"; waitlog $n "dev: mpv $1 = " && since $n | grep -q "dev: mpv $1 = $2\$" && return 0; sleep 0.25
  done; return 1
}
# acked MARK KEY [N]: until the instance has taken the Nth "key KEY" after MARK (default the first) -
# its handling ran then: sendKey works synchronously right after the "dev:" line, and a later FIFO
# command is only read after it (one main thread)
acked() { local i; for i in $(seq 1 120); do [ "$(since $1 | grep -c "dev: key $2\$")" -ge "${3:-1}" ] && return 0; sleep 0.25; done; return 1; }
vo() {   # vo MARK: ask mpv until it reports a configured video output (60 answers, 0.25 s apart)
  for i in $(seq 1 60); do local n; n=$(mark); cmd "mpvprop vo-configured"; waitlog $n 'mpv vo-configured'; since $1 | grep -q 'mpv vo-configured = yes' && return 0; sleep 0.25; done; return 1
}
