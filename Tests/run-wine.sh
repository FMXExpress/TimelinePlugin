#!/usr/bin/env bash
# Run prebuilt Win64 programs. Pass the directory containing the executables.
set -euo pipefail
cd "${1:-build}"
runner="${WINE:-wine}"
command -v "$runner" >/dev/null || { echo "Set WINE to the Wine executable" >&2; exit 1; }
display=()
if [[ -z "${DISPLAY:-}" ]]; then
  display=(xvfb-run -a -s "-screen 0 1280x900x24 -nolisten tcp")
fi
for name in MotionTests MotionClipTests MotionAudioTests MotionExportTests MotionGIFTests MotionShapeTests MotionSceneTests MotionPropertyTests MotionAVITests MotionHTMLTests MotionSymbolTests MotionPresetTests MotionFMXTests MotionHarness; do
  args=()
  if [[ $name == MotionHarness ]]; then args=(-test -capture); fi
  echo "Running $name"
  timeout 120s "${display[@]}" "$runner" "./$name.exe" "${args[@]}"
done
