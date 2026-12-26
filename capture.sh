#!/usr/bin/env bash
set -euo pipefail

run() { /usr/bin/time -p "$@"; }
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURE_URL="${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL to capture.}"
CAPTURE_DIR="${CAPTURE_DIR:?Set CAPTURE_DIR to an output directory outside the project.}"
[[ "$CAPTURE_URL" =~ ^https?:// ]] || { echo 'CAPTURE_URL must be an http(s) URL.' >&2; exit 1; }
CAPTURE_DIR="$(run realpath -m "$CAPTURE_DIR")"
case "$CAPTURE_DIR/" in
  "$PROJECT_DIR/"*) echo 'Capture evidence must be outside the project directory.' >&2; exit 1 ;;
esac

run mkdir -p "$CAPTURE_DIR"
[[ -f "${RUNTIME_DIR:-}/scripts/default-capture.mjs" ]] || { echo 'The configured browser capture runtime is unavailable.' >&2; exit 75; }
# The runtime launches its own Chromium, waits for rendered content, captures both
# viewports, and closes that browser without stopping the app server.
export CAPTURE_URL CAPTURE_DIR CAPTURE_STRICT=1
set +e
run node "${RUNTIME_DIR}/scripts/default-capture.mjs"
status=$?
set -e
if (( status == 75 || status == 1)); then
  exit "$status"
fi
if (( status == 0)); then
  [[ -s "$CAPTURE_DIR/final-desktop.png" && -s "$CAPTURE_DIR/final-mobile.png" ]] || {
    echo 'Capture completed without both required PNG outputs.' >&2
    exit 1
  }
  exit 0
fi
echo "Capture runtime failed with exit $status." >&2
exit 1
