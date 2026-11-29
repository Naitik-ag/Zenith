#!/bin/zsh
# Perf gate for PLAN.md §7. Fails (exit 1) when Zenith is over budget.
#
#   Tools/perf/perf_gate.sh [outdir]          (default perf/gate)
#
# Builds Release, then measures on this Mac:
#   1. Dormant idle, 60 s:          CPU 0.0% (≤ 0.05 s of CPU), idle wakeups < 1/s, footprint < 35 MB
#   2. Compact idle with sample activities, 60 s: same CPU/wakeup budget (static content must cost nothing)
#   3. Morphing every 700 ms, 30 s: app CPU < 3%
#   4. Animation Hitches, full cycle at 700 ms and 200 ms (retargets), 15 s each: 0 hitches
#   5. Now Playing compact (art + live bars) with a test track playing, 60 s: app CPU < 1%,
#      plus the perl helper's CPU and footprint
# Close other animating apps first; WindowServer and hitch numbers include everything on screen.
set -u
cd "$(dirname "$0")/../.."
OUT=${1:-perf/gate}; mkdir -p $OUT
APP=build/dd/Build/Products/Release/Zenith.app
FAIL=0

xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath build/dd build -quiet 2>&1 | grep -E "error:|warning:" | grep -v appintents
[[ -d $APP ]] || { echo "FAIL build"; exit 1; }

# xctrace occasionally hangs past --time-limit (seen once for 49 min): kill it after `limit + 45 s`.
trace() { # seconds args...
  local secs=$1; shift
  xcrun xctrace record "$@" >/dev/null 2>&1 &
  local T=$!
  ( sleep $((secs + 45)); kill $T 2>/dev/null && echo "WARN  xctrace hung, killed" ) &
  local W=$!
  wait $T 2>/dev/null
  kill $W 2>/dev/null
}
cpu() { ps -o cputime= -p $1 | awk -F'[:.]' '{ if (NF==3) print $1*60+$2+$3/100; else print $1*3600+$2*60+$3+$4/100 }'; }
start_app() { pkill -x Zenith; sleep 1; open -n $APP --args "$@"; sleep 4; pgrep -x Zenith; }
check() { # name value op limit unit
  local ok; ok=$(echo "$2 $3 $4" | bc -l)
  if [[ $ok == 1 ]]; then echo "PASS  $1: $2 $5 ($3 $4)"; else echo "FAIL  $1: $2 $5 (budget $3 $4)"; FAIL=1; fi
}
idle() { # label args...
  local label=$1; shift
  local P=$(start_app "$@"); sleep 5
  local a=$(cpu $P)
  top -l 2 -s 60 -pid $P -stats pid,cpu,idlew,power > $OUT/${label}_top.txt
  local b=$(cpu $P)
  local wake=$(tail -1 $OUT/${label}_top.txt | awk '{print $3}' | tr -d '+')
  local fp=$(footprint $P 2>/dev/null | sed -nE 's/.*Footprint: ([0-9.]+) (MB|KB).*/\1 \2/p' | awk '{ if ($2=="KB") print $1/1024; else print $1 }')
  echo "$label: cpu_seconds=$(echo "$b - $a" | bc) idle_wakeups_60s=$wake footprint_mb=$fp" | tee $OUT/${label}.txt
  check "$label CPU seconds over 60 s" "$(echo "$b - $a" | bc)" "<=" 0.05 "s"
  check "$label idle wakeups per second" "$(echo "scale=3; $wake / 60" | bc)" "<" 1 "/s"
  check "$label footprint" "$fp" "<" 35 "MB"
}

echo "== 1. Dormant idle"
idle dormant
echo "== 2. Compact idle (sample activities)"
idle compact -ZenithDemo YES

echo "== 3. Morph CPU (every 700 ms)"
P=$(start_app -ZenithBenchmarkCycles 200 -ZenithBenchmarkIntervalMs 700 -ZenithBenchmarkDelayMs 500)
sleep 2; a=$(cpu $P); sleep 30; b=$(cpu $P)
pct=$(echo "scale=3; ($b - $a) / 30 * 100" | bc)
echo "morph700: cpu_seconds=$(echo "$b - $a" | bc) cpu_percent=$pct" | tee $OUT/morph700.txt
check "Morph CPU" "$pct" "<" 3 "%"
trace 15 --template 'Time Profiler' --attach $P --time-limit 15s --output $OUT/morph700_timeprofile.trace
footprint $P > $OUT/morph700_footprint.txt 2>&1

echo "== 4. Hitches"
for IV in 700 200; do
  P=$(start_app -ZenithBenchmarkCycles 500 -ZenithBenchmarkIntervalMs $IV -ZenithBenchmarkDelayMs 500)
  sleep 1
  trace 15 --template 'Animation Hitches' --attach $P --time-limit 15s --output $OUT/hitches$IV.trace
  n=$(python3 -I Tools/perf/analyze_hitches.py $OUT/hitches$IV.trace | tee $OUT/hitches$IV.txt | sed -nE 's/^hitches: ([0-9]+).*/\1/p')
  check "Hitches, morph every ${IV} ms (15 s)" "${n:-999}" "==" 0 ""
done
echo "== 5. Now Playing compact (live bars)"
PLAYER=$OUT/np_player
swiftc -O Tools/perf/nowplaying_player.swift -o $PLAYER 2>/dev/null
say -o $OUT/np_clip.aiff "Zenith now playing test" >/dev/null 2>&1
$PLAYER $OUT/np_clip.aiff 100 >/dev/null 2>&1 &
PP=$!
P=$(start_app); sleep 5
H=$(pgrep -f "nowplaying.pl" | head -1)
a=$(cpu $P); ha=$(cpu $H)
top -l 2 -s 60 -pid $P -stats pid,cpu,idlew,power > $OUT/nowplaying_top.txt
b=$(cpu $P); hb=$(cpu $H)
pct=$(echo "scale=3; ($b - $a) / 60 * 100" | bc)
hpct=$(echo "scale=3; ($hb - $ha) / 60 * 100" | bc)
hfp=$(footprint $H 2>/dev/null | sed -nE 's/.*Footprint: ([0-9.]+) (MB|KB).*/\1 \2/p')
echo "nowplaying: app_cpu_percent=$pct helper_cpu_percent=$hpct helper_footprint=$hfp" | tee $OUT/nowplaying.txt
check "Now Playing compact app CPU" "$pct" "<" 1 "%"
check "Now Playing helper CPU" "$hpct" "<" 1 "%"
kill $PP 2>/dev/null

pkill -x Zenith
[[ $FAIL == 0 ]] && echo "PERF GATE: PASS" || echo "PERF GATE: FAIL"
exit $FAIL
