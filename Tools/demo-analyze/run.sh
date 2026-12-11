#!/usr/bin/env bash
# Pre-analyzes a reference video for DemoMode, on a Mac with Xcode.
#
#   Tools/demo-analyze/run.sh --slug candle --video ~/Downloads/candle.mp4 \
#       --link https://vt.tiktok.com/ZSxxxx/ [--link …] [--model NAME]
#
# --slug   lowercase name for the files (demo-<slug>.mp4 / .json)
# --video  the reference mp4. Optional when the branch has TikTokLinkResolver.swift
#          (PR 33): then the first --link is downloaded.
# --link   every link you will paste in the demo (short and full are both fine;
#          a short TikTok link is expanded and the full one is added too)
#
# Key: GEMINI_API_KEY in the environment, Config/Secrets.xcconfig or Config/Base.xcconfig.
# Writes Mimicam/Resources/Demos/demo-<slug>.mp4, demo-<slug>.json and
# updates demo_library.json. Rebuild the app afterwards; DemoMode picks them up.
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
out="${TMPDIR:-/tmp}/demo-analyze"
sources=(
  "$repo/Tools/demo-analyze/main.swift"
  "$repo/Tools/demo-analyze/AppConfigShim.swift"
  "$repo/Mimicam/Features/Analysis/AnalysisPrompt.swift"
  "$repo/Mimicam/Features/Analysis/GeminiClient.swift"
  "$repo/Mimicam/Shared/Models/Contract.swift"
)
flags=()
resolver="$repo/Mimicam/Features/Import/TikTokLinkResolver.swift"
if [[ -f "$resolver" ]]; then
  sources+=("$resolver")
  flags+=(-D TIKTOK_RESOLVER)
fi

# ${flags[@]+…}: macOS bash 3.2 treats an empty array as unset under set -u.
xcrun swiftc -O -o "$out" ${flags[@]+"${flags[@]}"} "${sources[@]}"
exec "$out" --repo "$repo" "$@"
