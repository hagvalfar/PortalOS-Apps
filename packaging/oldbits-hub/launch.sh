#!/bin/sh
# OldBits Hub for PortalOS: installs or updates the hub, then starts it.
#
# OldBits Hub is proprietary software of oldbits.net and is not part of this
# package. Like JukaHub's OldBits entry, this script reads OldBits' public
# catalogue (the JSON the hub itself reads), whose "hub" object names the
# current archive with its URL, size and SHA-256, downloads that archive and
# unpacks it unchanged into the card's ports folder:
#   /Data/ports/OldBits Hub.sh + /Data/ports/oldbits-hub/
# PortalOS lists it there in the Game tab, JukaHub in its OldBits console. The
# hub keeps its games in /Data/oldbits (next to the ports folder) and updates
# itself; this script only installs it when it is missing, or replaces it when
# the catalogue names a newer build than the one it installed.
set -u

SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
PORTS="${SD}/Data/ports"
SCRIPT="${PORTS}/OldBits Hub.sh"
STAMP="${PORTS}/oldbits-hub/.portalos-build"
TMP="${SD}/PortalOS/cache/oldbits-hub"
CATALOG_URL="https://oldbits.net/api/v1/catalog?kind=web&device_id=portalos&syslang=${PORTAL_LANG:-en}&web=1&page=home"
MSG="${PORTAL_MESSAGE_FILE:-/tmp/portal_app_message}"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }
say() {  # say <en> <de>: up to three lines for the XMB toast
  if [ "${PORTAL_LANG:-en}" = de ]; then printf '%s\n' "$2" >"${MSG}"; else printf '%s\n' "$1" >"${MSG}"; fi
  log "$1"
}

# Value of a field in the catalogue's one-line "hub":{...} object.
hub_field() {
  printf '%s' "${HUB}" | sed -n "s/.*\"$1\":\"\\{0,1\\}\\([^\",}]*\\)\"\\{0,1\\}.*/\\1/p"
}

install_hub() {
  mkdir -p "${TMP}" "${PORTS}" || return 1
  if ! curl -fsSL --connect-timeout 15 --max-time 60 -A "PortalOS" -o "${TMP}/catalog.json" "${CATALOG_URL}"; then
    [ -f "${SCRIPT}" ] && { log "catalogue not reachable, starting the installed hub"; return 0; }
    say "OldBits Hub: no connection to oldbits.net. Turn on Wi-Fi and try again." \
        "OldBits Hub: keine Verbindung zu oldbits.net. WLAN einschalten und erneut versuchen."
    return 1
  fi
  HUB="$(grep -o '"hub":{[^}]*}' "${TMP}/catalog.json" | head -n 1)"
  url="$(hub_field url)"; sha="$(hub_field sha256)"; build="$(hub_field build)"; version="$(hub_field version)"
  case "${url}" in https://oldbits.net/*) ;; *) url="" ;; esac
  if [ -z "${url}" ] || [ "${#sha}" -ne 64 ]; then
    [ -f "${SCRIPT}" ] && { log "no hub in the catalogue, starting the installed hub"; return 0; }
    say "OldBits Hub: the catalogue of oldbits.net names no hub right now." \
        "OldBits Hub: der Katalog von oldbits.net nennt gerade keinen Hub."
    return 1
  fi
  if [ -f "${SCRIPT}" ] && [ -f "${PORTS}/oldbits-hub/lbhub" ]; then
    have="$(cat "${STAMP}" 2>/dev/null)"
    # A hub this script did not install, or one that updated itself, is kept.
    if [ -z "${have}" ] || [ "${have}" -ge "${build:-0}" ] 2>/dev/null; then
      log "hub present (installed build ${have:-unknown}, catalogue ${build}), starting it"
      return 0
    fi
  fi
  log "downloading OldBits Hub ${version} (${build}) from ${url}"
  rm -f "${TMP}/hub.tar.gz"
  if ! curl -fsSL --connect-timeout 15 --max-time 900 -A "PortalOS" -o "${TMP}/hub.tar.gz" "${url}"; then
    rm -f "${TMP}/hub.tar.gz"
    [ -f "${SCRIPT}" ] && return 0
    say "OldBits Hub: download failed. Check Wi-Fi and free space on the SD card." \
        "OldBits Hub: Download fehlgeschlagen. WLAN und freien Platz auf der SD-Karte prüfen."
    return 1
  fi
  got="$(sha256sum "${TMP}/hub.tar.gz" 2>/dev/null | cut -d' ' -f1)"
  if [ "${got}" != "${sha}" ]; then
    log "sha256 mismatch: got '${got}', catalogue ${sha}"
    rm -f "${TMP}/hub.tar.gz"
    [ -f "${SCRIPT}" ] && return 0
    say "OldBits Hub: the download is damaged (checksum). Please try again." \
        "OldBits Hub: der Download ist beschädigt (Prüfsumme). Bitte erneut versuchen."
    return 1
  fi
  # busybox tar has no -z: gzip -dc | tar -xf -. Unpack beside, then swap in.
  rm -rf "${TMP}/x" && mkdir -p "${TMP}/x"
  if ! gzip -dc "${TMP}/hub.tar.gz" | tar -xf - -C "${TMP}/x" || [ ! -f "${TMP}/x/oldbits-hub/lbhub" ]; then
    rm -rf "${TMP}/x" "${TMP}/hub.tar.gz"
    say "OldBits Hub: the archive could not be unpacked." "OldBits Hub: das Archiv ließ sich nicht entpacken."
    return 1
  fi
  # Keep the hub's own data (sessions, settings, games_root.txt) on update.
  [ -d "${PORTS}/oldbits-hub/data" ] && [ ! -d "${TMP}/x/oldbits-hub/data" ] && cp -a "${PORTS}/oldbits-hub/data" "${TMP}/x/oldbits-hub/"
  rm -rf "${PORTS}/oldbits-hub.old"
  [ -d "${PORTS}/oldbits-hub" ] && mv "${PORTS}/oldbits-hub" "${PORTS}/oldbits-hub.old"
  if mv "${TMP}/x/oldbits-hub" "${PORTS}/oldbits-hub" && cp -f "${TMP}/x/OldBits Hub.sh" "${SCRIPT}"; then
    rm -rf "${PORTS}/oldbits-hub.old"
  else
    rm -rf "${PORTS}/oldbits-hub"
    [ -d "${PORTS}/oldbits-hub.old" ] && mv "${PORTS}/oldbits-hub.old" "${PORTS}/oldbits-hub"
    say "OldBits Hub: could not write to /Data/ports." "OldBits Hub: /Data/ports ist nicht beschreibbar."
    return 1
  fi
  echo "${build}" >"${STAMP}"
  chmod +x "${SCRIPT}" "${PORTS}/oldbits-hub/lbhub" 2>/dev/null
  rm -rf "${TMP}"
  sync
  log "installed OldBits Hub ${version} to ${PORTS}"
}

install_hub || exit 1
# The hub's scripts also run on BusyBox ash (as on CrossMix-OS, where bash
# is ash) but call "bash" by name. Firmware without bash (the Trimui Brick):
# a "bash" in PATH that hands over to sh.
if ! command -v bash >/dev/null 2>&1; then
  SHIM="/tmp/portal-oldbits-bin"
  mkdir -p "${SHIM}" && printf '#!/bin/sh\nexec sh "$@"\n' > "${SHIM}/bash" && chmod +x "${SHIM}/bash"
  export PATH="${SHIM}:${PATH}"
  log "no bash on this firmware, using sh"
fi
cd "${PORTS}" || exit 1
exec bash "${SCRIPT}"
