#!/bin/bash
# reset.sh — throw away appfaders-dev and re-clone it from the clean snapshot.
#
# Usage:
#   Scripts/vm/reset.sh             # restore appfaders-dev from appfaders-dev-clean
#   Scripts/vm/reset.sh --snapshot  # (re)take appfaders-dev-clean from the current appfaders-dev

set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

STOP_TIMEOUT="${STOP_TIMEOUT:-30}"

# stop_vm — stop $VM and wait until tart reports it stopped; exit 1 if it won't
stop_vm() {
  [[ "$(vm_state "$VM")" == "running" ]] || return 0
  info "Stopping $VM..."
  tart stop "$VM" >/dev/null 2>&1 || true
  local deadline=$((SECONDS + STOP_TIMEOUT))
  while [[ "$(vm_state "$VM")" == "running" ]]; do
    if ((SECONDS >= deadline)); then
      fail "$VM still running after ${STOP_TIMEOUT}s — not touching any VMs"
      exit 1
    fi
    sleep 1
  done
}

case "${1:-}" in
  --snapshot)
    if ! vm_exists "$VM"; then
      fail "$VM does not exist — nothing to snapshot"
      exit 1
    fi
    stop_vm
    # clone to a temp name first so a failed clone never costs the existing snapshot
    TMP_CLEAN="$CLEAN-new"
    if vm_exists "$TMP_CLEAN"; then
      tart delete "$TMP_CLEAN"
    fi
    if ! tart clone "$VM" "$TMP_CLEAN"; then
      fail "clone failed — existing $CLEAN left untouched"
      exit 1
    fi
    if vm_exists "$CLEAN"; then
      tart delete "$CLEAN"
    fi
    tart rename "$TMP_CLEAN" "$CLEAN"
    info "Snapshot taken: $CLEAN"
    ;;
  "")
    if ! vm_exists "$CLEAN"; then
      fail "$CLEAN does not exist — take one first with Scripts/vm/reset.sh --snapshot"
      exit 1
    fi
    stop_vm
    if vm_exists "$VM"; then
      tart delete "$VM"
    fi
    tart clone "$CLEAN" "$VM"
    info "$VM restored from $CLEAN — boot it with Scripts/vm/up.sh"
    ;;
  *)
    fail "usage: Scripts/vm/reset.sh [--snapshot]"
    exit 2
    ;;
esac
