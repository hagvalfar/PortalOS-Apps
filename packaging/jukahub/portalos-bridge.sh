#!/bin/sh
# PortalOS -> JukaHub bridge. Runs before JukaHub starts (see build.sh).
#
# JukaHub lists the card's Apps/<folder>/config.json (the stock TrimUI
# format), ROMs from Roms/<system> and PortMaster ports from Data/ports. The
# retro ROMs, PSP games in Roms/PSP, ports and RPG Maker games (their scripts
# in Data/ports) are already where JukaHub looks. What it cannot see are the
# PortalOS apps in PortalOS/apps/<id>, so this script gives each one a small
# folder Apps/PortalOS-<id>/ whose launch.sh starts it through PortalOS'
# app_runner.sh (same environment as from the XMB). The way back to the XMB
# is PortalOS' own stock-menu entry Apps/PortalOS: inside a running PortalOS
# its launch.sh closes JukaHub, and runportal.sh shows the XMB again.
#
# Every folder made here holds .portalos-managed (so My Apps in the XMB skips
# it) and .portalos-bridge; folders with that mark whose app is gone are
# removed. Folders without the mark are never touched.
#
#   portalos-bridge.sh sync
set -u

SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
PDIR="${SD}/PortalOS"
APPS_OUT="${SD}/Apps"
LANG_CODE="${PORTAL_LANG:-en}"
LOG="${PDIR}/logs/jukahub-bridge.log"

mkdir -p "${PDIR}/logs" 2>/dev/null
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >>"${LOG}"; }

# Apps JukaHub brings itself, or that are JukaHub.
skip_id() {
  case "$1" in
    jukahub|portmaster) return 0 ;;
  esac
  return 1
}

# Value of "key": "value" on its own line (app.json is written one key per
# line by portalapp.py). Escaped quotes are kept as they are.
json_line() {
  sed -n "s/^[[:space:]]*\"$1\"[[:space:]]*:[[:space:]]*\"\\(.*\\)\"[[:space:]]*,\\{0,1\\}[[:space:]]*\$/\\1/p" "$2" | head -n 1
}

# Localised string of an object such as "name": { "en": ..., "de": ... }.
json_i18n() {
  block="$(sed -n "/^[[:space:]]*\"$1\"[[:space:]]*:[[:space:]]*{/,/}/p" "$2")"
  for l in "${LANG_CODE}" en; do
    v="$(printf '%s\n' "${block}" | sed -n "s/^[[:space:]]*\"${l}\"[[:space:]]*:[[:space:]]*\"\\(.*\\)\"[[:space:]]*,\\{0,1\\}[[:space:]]*\$/\\1/p" | head -n 1)"
    [ -n "${v}" ] && { printf '%s' "${v}"; return; }
  done
}

json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# Writes a file only when its content changed (fewer FAT writes, and
# JukaHub's library index sees no change).
put() {
  tmp="$1.tmp.$$"
  cat >"${tmp}" || { rm -f "${tmp}"; return 1; }
  if [ -f "$1" ] && cmp -s "${tmp}" "$1" 2>/dev/null; then
    rm -f "${tmp}"
  else
    mv -f "${tmp}" "$1"
  fi
}

make_entry() {  # make_entry <folder> <label> <description> <icon source> <launch.sh body>
  dir="${APPS_OUT}/$1"
  mkdir -p "${dir}" || return 1
  : >"${dir}/.portalos-managed"
  : >"${dir}/.portalos-bridge"
  if [ -f "$4" ]; then
    { [ -f "${dir}/icon.png" ] && cmp -s "$4" "${dir}/icon.png" 2>/dev/null; } || cp -f "$4" "${dir}/icon.png"
  fi
  printf '{\n    "label": "%s",\n    "icon": "icon.png",\n    "launch": "launch.sh",\n    "description": "%s"\n}\n' \
    "$(json_escape "$2")" "$(json_escape "$3")" | put "${dir}/config.json"
  printf '%s\n' "$5" | put "${dir}/launch.sh"
  chmod +x "${dir}/launch.sh" 2>/dev/null
}

sync_apps() {
  mkdir -p "${APPS_OUT}" || return 1
  wanted=" "
  made=0
  for app in "${PDIR}"/apps/*/; do
    app="${app%/}"
    [ -f "${app}/app.json" ] || continue
    id="$(basename "${app}")"
    skip_id "${id}" && continue
    [ "$(json_line type "${app}/app.json")" = "service" ] && continue
    launch="$(json_line launch "${app}/app.json")"
    [ -n "${launch}" ] && [ -f "${app}/${launch}" ] || continue
    name="$(json_i18n name "${app}/app.json")"
    desc="$(json_i18n description "${app}/app.json")"
    make_entry "PortalOS-${id}" "${name:-${id}}" "${desc}" "${app}/icon.png" "#!/bin/sh
# Made by PortalOS (jukahub/portalos-bridge.sh); rewritten on every JukaHub start.
unset PORTAL_APP_ID PORTAL_APP_DIR PORTAL_DATA_DIR PORTAL_LOG_FILE PORTAL_MESSAGE_FILE
exec sh '${PDIR}/app_runner.sh' run '${app}' '${launch}'" && made=$((made + 1))
    wanted="${wanted}PortalOS-${id} "
  done

  # Remove bridge folders of apps that are gone.
  for d in "${APPS_OUT}"/*/; do
    d="${d%/}"
    [ -f "${d}/.portalos-bridge" ] || continue
    case "${wanted}" in *" $(basename "${d}") "*) continue ;; esac
    rm -rf "${d}" && log "removed ${d}"
  done
  log "sync: ${made} PortalOS apps linked into ${APPS_OUT}"
}

case "${1:-sync}" in
  sync) sync_apps ;;
  *) echo "usage: $0 sync" >&2; exit 2 ;;
esac
exit 0
