#!/bin/bash
# deploy.sh — build on the host, stream the artifacts into the running appfaders-dev
# VM, and install them there. Prints RESULT: PASS (exit 0) when the AppFaders device
# registers, RESULT: FAIL (exit 1) otherwise.
#
# Artifacts go over `tart exec` stdin (tar), not the repo share: the share serves
# stale content for files the host replaces, which every rebuild does.
#
# Usage: Scripts/vm/deploy.sh

set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

GUEST_WORK="/Users/admin/appfaders-deploy"

require_running

info "Building on host..."
if ! (cd "$REPO_HOST" && swift build); then
  fail "swift build failed"
  exit 1
fi

BUNDLE_SRC=$(find "$REPO_HOST/.build/plugins" -path "*BundleAssembler/AppFadersDriver.driver" -type d 2>/dev/null | head -1 || true)
if [[ -z "$BUNDLE_SRC" ]]; then
  fail "driver bundle skeleton not found (BundleAssembler output missing)"
  exit 1
fi

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/appfaders-stage.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
cp "$REPO_HOST/.build/debug/libAppFadersDriver.dylib" "$REPO_HOST/.build/debug/AppFadersHelper" \
  "$REPO_HOST/.build/debug/appfaders-ctl" "$STAGE/"
cp -R "$BUNDLE_SRC" "$STAGE/AppFadersDriver.driver"
cp "$REPO_HOST/Resources/com.fbreidenbach.appfaders.helper.plist" "$STAGE/"
cp "$REPO_HOST/Scripts/vm/guest-install.sh" "$STAGE/"

info "Streaming artifacts into $VM:$GUEST_WORK..."
COPYFILE_DISABLE=1 tar -C "$STAGE" -cf - . |
  tart exec -i "$VM" bash -c "rm -rf '$GUEST_WORK' && mkdir -p '$GUEST_WORK' && tar -xf - -C '$GUEST_WORK'"

info "Installing in $VM..."
tart exec "$VM" bash "$GUEST_WORK/guest-install.sh" "$GUEST_WORK"
