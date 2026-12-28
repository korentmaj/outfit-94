#!/usr/bin/env bash
# OUTFIT '94 test runner (owned by the level+look agent).
# Runs: core selftest (if present), screenshot tour, playthrough bot, perf probe. Prints a summary.
# Usage: tools/run_tests.sh [--no-perf] [--no-tour]
# Every rendering run is off-screen, muted, never grabs the mouse.
set -u
G=${G:-godot}
P=${P:-.}
R="--audio-driver Dummy --position -4000,-4000 --resolution 1280x720"
OUT="$P/screens"
mkdir -p "$OUT/tour"
DO_PERF=1; DO_TOUR=1
for a in "$@"; do
	case $a in --no-perf) DO_PERF=0 ;; --no-tour) DO_TOUR=0 ;; esac
done
declare -a SUMMARY

step() { # name, log, command...
	local name=$1 log=$2; shift 2
	echo "== $name"
	local t0=$(date +%s)
	timeout 1200 "$@" > "$log" 2>&1
	local code=$?
	local errs=$(grep -cE "SCRIPT ERROR|^ERROR" "$log")
	local dt=$(( $(date +%s) - t0 ))
	local st="PASS"; [ $code -ne 0 ] && st="FAIL"
	SUMMARY+=("$(printf '%-12s %s  exit=%d  errors=%d  %ds  log=%s' "$name" "$st" "$code" "$errs" "$dt" "$log")")
}

# class_name cache (Godot only resolves class_name globals from it; no --import allowed)
[ -f "$P/scripts/core/gen_class_cache.py" ] && python "$P/scripts/core/gen_class_cache.py" > /dev/null

# 1. core selftest
if [ -f "$P/scripts/core/selftest_core.gd" ]; then
	step selftest "$OUT/log_selftest.txt" "$G" --path "$P" $R -- --selftest=core
fi

# 1b. destruction selftest (S10 panels, wall damage rule, perf of 10 panels shot to nothing)
if [ -f "$P/scripts/test/selftest_destruction.gd" ]; then
	step destruction "$OUT/log_selftest_destruction.txt" "$G" --path "$P" --headless --audio-driver Dummy --fixed-fps 60 -- --selftest=destruction
fi

# 1c. penetration selftest on the real level (only glass / drywall / plaster / thin wood + car doors let rounds through)
if [ -f "$P/scripts/test/selftest_pen.gd" ]; then
	step pen "$OUT/log_selftest_pen.txt" "$G" --path "$P" --headless --audio-driver Dummy --fixed-fps 60 -- --selftest=pen
fi

# 2. screenshot tour (through main.gd when it boots the Level, else level-only standalone)
if [ $DO_TOUR -eq 1 ]; then
	if grep -q "level/level.gd" "$P/scripts/core/main.gd" 2>/dev/null; then
		step tour "$OUT/log_tour.txt" "$G" --path "$P" $R -- --shots="$OUT/tour"
	else
		step tour "$OUT/log_tour.txt" "$G" --path "$P" $R -s res://scripts/test/standalone.gd -- --shots="$OUT/tour"
	fi
fi

# 3. playthrough bot (logic only: headless, fixed 60 fps game clock => runs faster than real time)
if grep -q "playthrough_bot" "$P/scripts/core/main.gd" 2>/dev/null; then
	step playthrough "$OUT/log_playthrough.txt" "$G" --path "$P" --headless --audio-driver Dummy --fixed-fps 60 -- --test=playthrough --report="$OUT/playthrough.json"
	grep -E "^\[bot\] (PASS|FAIL|RESULT)" "$OUT/log_playthrough.txt"
else
	SUMMARY+=("playthrough  SKIP (main.gd does not add the bot yet)")
fi

# 4. perf probe, 30 s camera flight at 1920x1080 (fx on, then fx off for comparison)
if [ $DO_PERF -eq 1 ]; then
	step perf "$OUT/log_perf.txt" "$G" --path "$P" $R -s res://scripts/test/standalone.gd -- --test=perf --report="$OUT/perf.json"
	step perf_fxoff "$OUT/log_perf_fxoff.txt" "$G" --path "$P" $R -s res://scripts/test/standalone.gd -- --test=perf --fx=off --report="$OUT/perf_fxoff.json"
	if command -v nvidia-smi > /dev/null; then
		echo "GPU busy before/after perf (other jobs skew fps): $(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader)"
	fi
fi

echo
echo "================ SUMMARY ================"
for s in "${SUMMARY[@]}"; do echo "$s"; done
[ -f "$OUT/playthrough.json" ] && echo "playthrough: $(tr -d '\n ' < "$OUT/playthrough.json" | grep -oE '"pass":(true|false)'), report $OUT/playthrough.json"
[ -f "$OUT/perf.json" ] && echo "perf (fx on):  $(tr -d '\n ' < "$OUT/perf.json" | grep -oE '"fps_1pct_low":[0-9.]+|"fps_avg":[0-9.]+|"fps_min":[0-9.]+' | tr '\n' ' ')"
[ -f "$OUT/perf_fxoff.json" ] && echo "perf (fx off): $(tr -d '\n ' < "$OUT/perf_fxoff.json" | grep -oE '"fps_1pct_low":[0-9.]+|"fps_avg":[0-9.]+|"fps_min":[0-9.]+' | tr '\n' ' ')"
[ $DO_TOUR -eq 1 ] && echo "screenshots: $(ls "$OUT/tour"/*.png 2>/dev/null | wc -l) in $OUT/tour"
for s in "${SUMMARY[@]}"; do case $s in *FAIL*) exit 1 ;; esac; done
exit 0
