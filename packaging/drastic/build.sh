#!/usr/bin/env bash
ID=drastic VERSION=1.0.0
source "$(dirname "$0")/../common.sh"
stage
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "NDS" "#0ea5e9" "#1e3a8a"
finish
