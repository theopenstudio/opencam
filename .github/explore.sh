#!/bin/bash
# For one trial only: every class on its own, so one that hangs doesn't hide the ones after it.
out="$RUNNER_TEMP/test.log"; : > "$out"
filter=$(swift test list --skip-build | python3 .github/test-shard.py "$1" 4); filter=${filter#* }
classes=$(echo "$filter" | sed -e 's/^\^(//' -e 's/)\/$//' -e 's/\\\././g' | tr '|' '\n')
for class in $classes; do
  echo "=== $class $(date -u +%T)" | tee -a "$out"
  NSUnbufferedIO=YES swift test --skip-build --filter "^${class/./\\.}/" >> "$out" 2>&1 &
  run=$!; size=0; quiet=0
  while kill -0 $run 2>/dev/null; do
    sleep 5; now=$(stat -f %z "$out")
    if [ "$now" = "$size" ]; then quiet=$((quiet + 5)); else quiet=0; size=$now; fi
    if [ $quiet -ge 420 ]; then
      echo "=== HUNG $class" | tee -a "$out"
      pid=$(pgrep -f "xctest.*RecorderPackageTests" | head -1)
      sample "$pid" 3 -file "$RUNNER_TEMP/hang-$class.txt.log" > /dev/null 2>&1
      pkill -9 -f "RecorderPackageTests"; kill -9 $run
    fi
  done
done
