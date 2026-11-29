#!/bin/bash
# reset.sh — throw away appfaders-dev and re-clone it from the clean snapshot.
#
# Usage:
#   Scripts/vm/reset.sh             # restore appfaders-dev from appfaders-dev-clean
#   Scripts/vm/reset.sh --snapshot  # (re)take appfaders-dev-clean from the current appfaders-dev

set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

stop_vm() {
  if [[ "$(vm_state "$VM")" == "running" ]]; then
    info "Stopping $VM..."
    tart stop "$VM" >/dev/null 2>&1 || true
  fi
}

case "${1:-}" in
  --snapshot)
    if ! vm_exists "$VM"; then
      fail "$VM does not exist — nothing to snapshot"
      exit 1
    fi
    stop_vm
    if vm_exists "$CLEAN"; then
      info "Deleting old $CLEAN..."
      tart delete "$CLEAN"
    fi
    tart clone "$VM" "$CLEAN"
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
