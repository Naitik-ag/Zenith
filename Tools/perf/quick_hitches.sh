#!/bin/zsh
# Usage: quick_hitches.sh <name> <intervalMs> <sequence> [seconds]  -> hitch count for one benchmark run
set -u
N=$1; IV=$2; SEQ=$3; T=${4:-15}; EXTRA=${5:-}
mkdir -p perf/quick
pkill -x Zenith; sleep 1
open -n build/dd/Build/Products/Release/Zenith.app --args -ZenithBenchmarkCycles 500 -ZenithBenchmarkIntervalMs $IV -ZenithBenchmarkDelayMs 1000 -ZenithBenchmarkSequence $SEQ ${=EXTRA:-}
sleep 3
xcrun xctrace record --template 'Animation Hitches' --attach $(pgrep -x Zenith) --time-limit ${T}s --output perf/quick/$N.trace >/dev/null 2>&1
echo "$N ($SEQ @ ${IV}ms): $(python3 -I Tools/perf/analyze_hitches.py perf/quick/$N.trace | head -1)"
pkill -x Zenith
