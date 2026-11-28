#!/bin/zsh
# Usage: measure.sh <label> <outdir> [extra app launch args...]
# Release build: xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath build/dd build
set -u
E=$1; OUT=$2; shift 2; EXTRA=("$@"); mkdir -p $OUT
APP=build/dd/Build/Products/Release/Zenith.app
WS=$(pgrep -x WindowServer)
cpu() { ps -o cputime= -p $1 | awk -F'[:.]' '{ if (NF==3) print $1*60+$2+$3/100; else print $1*3600+$2*60+$3+$4/100 }'; }
start_app() { pkill -x Zenith; sleep 1; open -n $APP --args "${EXTRA[@]}" "$@"; sleep 3; pgrep -x Zenith; }

echo "== $E: idle 60s"
P=$(start_app); sleep 5
a=$(cpu $P); w=$(cpu $WS)
top -l 2 -s 60 -pid $P -stats pid,cpu,idlew,power,threads > $OUT/idle_top.txt
b=$(cpu $P); w2=$(cpu $WS)
echo "idle app cpu seconds over 60s: $(echo "$b - $a" | bc)  windowserver: $(echo "$w2 - $w" | bc)" | tee $OUT/idle_cpu.txt
footprint $P > $OUT/idle_footprint.txt 2>&1
xcrun xctrace record --template 'Activity Monitor' --attach $P --time-limit 30s --output $OUT/idle_activity.trace >/dev/null 2>&1

for IV in 700 200; do
  echo "== $E: morph benchmark interval ${IV}ms"
  P=$(start_app -ZenithBenchmarkCycles 200 -ZenithBenchmarkIntervalMs $IV -ZenithBenchmarkDelayMs 1000)
  sleep 2
  a=$(cpu $P); w=$(cpu $WS)
  top -l 2 -s 30 -pid $P -stats pid,cpu,idlew,power > $OUT/morph${IV}_top.txt
  b=$(cpu $P); w2=$(cpu $WS)
  echo "morph${IV} app cpu seconds over 30s: $(echo "$b - $a" | bc)  windowserver: $(echo "$w2 - $w" | bc)" | tee $OUT/morph${IV}_cpu.txt
  footprint $P > $OUT/morph${IV}_footprint.txt 2>&1
  xcrun xctrace record --template 'Time Profiler' --attach $P --time-limit 15s --output $OUT/morph${IV}_timeprofile.trace >/dev/null 2>&1
  xcrun xctrace record --template 'Animation Hitches' --attach $P --time-limit 15s --output $OUT/morph${IV}_hitches.trace > $OUT/morph${IV}_hitches.log 2>&1
done
pkill -x Zenith
echo "== baseline windowserver 30s without Zenith"
w=$(cpu $WS); sleep 30; w2=$(cpu $WS)
echo "baseline windowserver cpu seconds over 30s: $(echo "$w2 - $w" | bc)" | tee $OUT/baseline_ws.txt
