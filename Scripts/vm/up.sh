#!/bin/bash
# up.sh — boot the appfaders-dev VM headless with the repo mounted read-only,
# then wait until the Tart guest agent responds.
#
# Usage: Scripts/vm/up.sh

set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

TIMEOUT=120

if ! vm_exists "$VM"; then
  fail "$VM does not exist — run Scripts/vm/reset.sh (or tart clone ghcr.io/cirruslabs/macos-tahoe-base:latest $VM)"
  exit 1
fi

if [[ "$(vm_state "$VM")" == "running" ]] && guest_ready; then
  info "$VM ready"
  exit 0
fi

if [[ "$(vm_state "$VM")" != "running" ]]; then
  info "Booting $VM (log: $VM_LOG)"
  nohup tart run --no-graphics --dir="appfaders:$REPO_HOST:ro" "$VM" >"$VM_LOG" 2>&1 &
  disown
fi

info "Waiting for guest agent (up to ${TIMEOUT}s)..."
deadline=$((SECONDS + TIMEOUT))
while ((SECONDS < deadline)); do
  if guest_ready; then
    info "$VM ready"
    exit 0
  fi
  sleep 2
done

fail "guest agent not ready after ${TIMEOUT}s (see $VM_LOG)"
exit 1
