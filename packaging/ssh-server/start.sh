#!/bin/sh
# Dropbear on port 22, login as root with the generated password (SFTP works
# through the firmware's /usr/libexec/sftp-server). The stock firmware's root
# account has no password, so while the server runs a copy of /etc/passwd
# with the password hash is bind-mounted over it; stop.sh removes it again.
# Nothing on the internal storage is changed.
. ./bin/portal-service.sh
svc_running && exit 0
pw="$(svc_password)"
hash="$(python3 -c 'import crypt, sys; print(crypt.crypt(sys.argv[1], crypt.mksalt(crypt.METHOD_SHA512)))' "${pw}" 2>/dev/null)"
[ -n "${hash}" ] || hash="$(printf '%s\n' "${pw}" | mkpasswd -m sha512 -s 2>/dev/null)"
[ -n "${hash}" ] || hash="$(mkpasswd -m sha512 "${pw}" 2>/dev/null)"
case "${hash}" in
  '$'*) ;;
  *) echo "ssh-server: cannot create a password hash (python3 crypt / mkpasswd)" >&2; exit 1 ;;
esac

run=/tmp/portal-ssh
mkdir -p "${run}" /etc/dropbear
grep -q ' /etc/passwd ' /proc/mounts && umount /etc/passwd
awk -F: -v h="${hash}" 'BEGIN { OFS = ":" } $1 == "root" { $2 = h } { print }' /etc/passwd >"${run}/passwd"
grep -q '^root:\$' "${run}/passwd" || { echo "ssh-server: no root entry in /etc/passwd" >&2; exit 1; }
chmod 644 "${run}/passwd"
mount --bind "${run}/passwd" /etc/passwd || { echo "ssh-server: bind mount failed" >&2; exit 1; }

if ! svc_start ./bin/dropbear -F -E -R -p 22; then
  umount /etc/passwd 2>/dev/null
  exit 1
fi
svc_info "ssh root@{ip}  ·  $(svc_text Password Passwort) ${pw}  ·  SFTP $(svc_text "port" "Port") 22"
