#!/usr/bin/env bash
# PPSSPP Game Profiles: curated per-game performance configs (TG5050 & TG5040).
ID=ppsspp-profiles VERSION=1.0.0
source "$(dirname "$0")/../common.sh"
stage
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "PP" "#2ea06b" "#145238"
finish
