#!/bin/bash
# common.sh — shared settings and helpers for the Scripts/vm/ tooling.
# Source it: source "$(dirname "$0")/common.sh"

# settings below are consumed by the scripts that source this file
# shellcheck disable=SC2034

VM="appfaders-dev"
CLEAN="appfaders-dev-clean"
REPO_HOST="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REPO_GUEST="/Volumes/My Shared Files/appfaders"
VM_LOG="${TMPDIR:-/tmp}"; VM_LOG="${VM_LOG%/}/appfaders-dev.log"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'

info() { echo -e "${GREEN}[INFO]${NC}  $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC}  $1"; }
fail() { echo -e "${RED}[FAIL]${NC}  $1" >&2; }

# vm_state <name> — prints the tart state (running/stopped) or nothing if the VM doesn't exist
vm_state() {
  tart list --source local 2>/dev/null | awk -v vm="$1" '$2 == vm { print $NF }'
}

vm_exists() { [[ -n "$(vm_state "$1")" ]]; }

# guest_ready — true when the guest agent answers within 5s
guest_ready() {
  local pid
  tart exec "$VM" true >/dev/null 2>&1 &
  pid=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid"
      return $?
    fi
    sleep 0.5
  done
  kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
  return 1
}

# require_running — exit 1 unless the VM is running and its guest agent responds
require_running() {
  if [[ "$(vm_state "$VM")" != "running" ]] || ! guest_ready; then
    fail "$VM is not running — run Scripts/vm/up.sh"
    exit 1
  fi
}
