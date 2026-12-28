#!/bin/bash
# For one trial only: the classes that hang, each on its own, with where they are stuck.
out="$RUNNER_TEMP/test.log"; : > "$out"
for class in MasksFollowTests FilmVersionTests SoundTests GuestTests SoundLiveTests CallPageTests PausedPlaybackTests ContentTests SnippetRecordingTests; do
  echo "=== $class $(date -u +%T)" | tee -a "$out"
  NSUnbufferedIO=YES swift test --skip-build --filter "^RecorderTests\.$class/" >> "$out" 2>&1 &
  run=$!; size=0; quiet=0
  while kill -0 $run 2>/dev/null; do
    sleep 5; now=$(stat -f %z "$out")
    if [ "$now" = "$size" ]; then quiet=$((quiet + 5)); else quiet=0; size=$now; fi
    if [ $quiet -ge 200 ]; then
      echo "=== HUNG $class" | tee -a "$out"
      ps -axo pid,ppid,command | grep -E "xctest|swiftpm-testing" | grep -v grep | cut -c1-200 >> "$out"
      for pid in $(pgrep -x xctest); do sudo sample "$pid" 3 -file "$RUNNER_TEMP/hang-$class.log" >> "$out" 2>&1; done
      sudo pkill -9 -x xctest; kill -9 $run 2>/dev/null
    fi
  done
done
