#!/usr/bin/env bash
# Moonlight: a launcher for the client in the TrimUI stock firmware.
ID=moonlight VERSION=1.0.0
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "moonlight: aarch64 only" >&2; exit 0; }
stage
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "ML" "#6c6cf0" "#2a2a8f"
finish
