#!/bin/sh
. ./bin/portal-service.sh
svc_stop
grep -q ' /etc/passwd ' /proc/mounts && umount /etc/passwd
rm -rf /tmp/portal-ssh
exit 0
