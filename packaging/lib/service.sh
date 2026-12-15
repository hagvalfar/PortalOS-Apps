#!/bin/sh
# Helpers for the start/stop/status scripts of PortalOS services, sourced as
# `. ./bin/portal-service.sh`. Uses the variables app_runner.sh exports
# (PORTAL_APP_ID, PORTAL_DATA_DIR, PORTAL_LOG_FILE, PORTAL_LANG, ...).

SVC_PIDFILE="/tmp/portal-svc-${PORTAL_APP_ID}.pid"
SVC_INFO="${PORTAL_DATA_DIR}/service-info.txt"

# svc_running: exit 0 while the daemon of this service runs.
svc_running() {
  [ -f "${SVC_PIDFILE}" ] && kill -0 "$(cat "${SVC_PIDFILE}")" 2>/dev/null
}

# svc_start <program> [args...]: start the daemon detached, in its own
# process group, output to the app log. Fails if it exits within a second.
svc_start() {
  svc_running && return 0
  setsid "$@" </dev/null >>"${PORTAL_LOG_FILE}" 2>&1 &
  echo $! >"${SVC_PIDFILE}"
  sleep 1
  if ! svc_running; then
    echo "service ${PORTAL_APP_ID}: $1 exited right after start" >&2
    rm -f "${SVC_PIDFILE}" "${SVC_INFO}"
    return 1
  fi
  return 0
}

# svc_stop: stop the daemon and its children; SIGKILL after 3 seconds.
svc_stop() {
  if [ -f "${SVC_PIDFILE}" ]; then
    pid="$(cat "${SVC_PIDFILE}")"
    kill -- "-${pid}" 2>/dev/null || kill "${pid}" 2>/dev/null
    i=0
    while kill -0 "${pid}" 2>/dev/null && [ "${i}" -lt 6 ]; do
      sleep 0.5 2>/dev/null || sleep 1
      i=$((i + 1))
    done
    kill -9 -- "-${pid}" 2>/dev/null || kill -9 "${pid}" 2>/dev/null
  fi
  rm -f "${SVC_PIDFILE}" "${SVC_INFO}"
  return 0
}

# svc_password: the service's password, generated on first use and kept in
# appdata/<id>/password (edit that file to choose your own).
svc_password() {
  f="${PORTAL_DATA_DIR}/password"
  if [ ! -s "${f}" ]; then
    pw="$(tr -dc 'abcdefghjkmnpqrstuvwxyz23456789' </dev/urandom 2>/dev/null | head -c 10)"
    [ -n "${pw}" ] || pw="portal$(date +%s | tail -c 5)"
    printf '%s\n' "${pw}" >"${f}"
  fi
  head -n 1 "${f}" | tr -d '\r\n'
}

# svc_text <english> <german>: text in the PortalOS language.
svc_text() {
  case "${PORTAL_LANG:-en}" in
    de) printf '%s' "$2" ;;
    *) printf '%s' "$1" ;;
  esac
}

# svc_info <line>: what My Apps shows while the service runs ({ip} allowed).
svc_info() {
  printf '%s\n' "$1" >"${SVC_INFO}"
}
