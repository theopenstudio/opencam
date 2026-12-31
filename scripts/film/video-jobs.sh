#!/bin/bash
# Draw the real Jobs room with a made-up video and no sound.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
AI_JOB_SHOTS="$dir" swift test --filter AIJobTests/testFeaturePageShots
i=0
for name in videos requests parts log; do
    cp "$dir/$name.png" "$dir/frame$i.png"
    i=$((i+1))
done
ffmpeg -loglevel error -framerate 1/3 -i "$dir/frame%d.png" -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -t 12 -c:v libx264 -crf 18 -an -movflags +faststart -y Resources/HowTo/Films/video-jobs.mp4
