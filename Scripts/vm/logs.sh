#!/bin/bash
# logs.sh — show AppFaders logs (host app, helper, driver) from the appfaders-dev VM.
#
# Usage: Scripts/vm/logs.sh [--last <window>]   # window as accepted by `log show`, default 1m

set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

LAST="1m"
if [[ "${1:-}" == "--last" ]]; then
  [[ -n "${2:-}" ]] || { fail "usage: Scripts/vm/logs.sh [--last <window>]"; exit 2; }
  LAST="$2"
elif [[ -n "${1:-}" ]]; then
  fail "usage: Scripts/vm/logs.sh [--last <window>]"
  exit 2
fi

require_running

tart exec "$VM" log show --last "$LAST" --info --debug --style compact \
  --predicate 'subsystem BEGINSWITH "com.fbreidenbach.appfaders"'
