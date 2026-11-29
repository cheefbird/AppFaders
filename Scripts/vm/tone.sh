#!/bin/bash
# tone.sh — play a 440 Hz sine directly to the AppFaders device inside the VM.
# Plays to the device by name, so the VM's default output is left untouched.
#
# Usage: Scripts/vm/tone.sh [seconds=3] [amplitude 0..1=0.5]

set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

DEVICE="AppFaders"   # kAudioObjectPropertyName in Sources/AppFadersDriver/VirtualDevice.swift
SECS="${1:-3}"
VOL="${2:-0.5}"

require_running

info "Playing ${SECS}s 440 Hz sine at amplitude $VOL to \"$DEVICE\"..."
tart exec "$VM" sox -q -n -t coreaudio "$DEVICE" synth "$SECS" sine 440 vol "$VOL"
