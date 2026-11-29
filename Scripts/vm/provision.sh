#!/bin/bash
# provision.sh — one-time (idempotent) guest setup for appfaders-dev.
# Installs sox and checks sudo, the shared repo mount, and audio output.
# Only needed when building a VM from scratch; the clean snapshot already has it.
#
# Usage: Scripts/vm/provision.sh

set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

require_running

tart exec -i "$VM" bash -s -- "$REPO_GUEST" <<'GUEST'
set -euo pipefail
REPO_GUEST="$1"
export PATH="/opt/homebrew/bin:$PATH"

if command -v sox >/dev/null; then
  echo "[INFO]  sox already installed: $(command -v sox)"
else
  echo "[INFO]  Installing sox..."
  HOMEBREW_NO_AUTO_UPDATE=1 brew install --quiet sox
fi

if sudo -n true 2>/dev/null; then
  echo "[INFO]  passwordless sudo OK"
else
  echo "[FAIL]  passwordless sudo not available" >&2
  exit 1
fi

if [[ -d "$REPO_GUEST" ]]; then
  echo "[INFO]  shared repo mounted at $REPO_GUEST"
else
  echo "[FAIL]  shared repo not found at $REPO_GUEST (boot with Scripts/vm/up.sh)" >&2
  exit 1
fi

AUDIO=$(system_profiler SPAudioDataType 2>/dev/null)
if echo "$AUDIO" | grep -q "Output Channels"; then
  echo "[INFO]  audio output device present:"
  echo "$AUDIO" | grep -B6 "Output Channels" | sed 's/^/        /'
else
  echo "[FAIL]  no audio output device in system_profiler" >&2
  echo "$AUDIO" >&2
  exit 1
fi

echo "[INFO]  SIP: $(csrutil status)"
echo "[INFO]  provision complete"
GUEST
