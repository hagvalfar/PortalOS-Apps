#!/bin/sh
# PortalOS Sync USB-C helper:
#   gadget-start : expose bottom DC port as USB Ethernet (10.77.0.2/24)
#   gadget-stop  : tear down USB Ethernet gadget
#   host-net     : configure top HOST port usb0 (10.77.0.1/24) if present
#   usb-mount    : mount first USB drive plugged into top HOST port at /tmp/portal_sync_usb
#   usb-unmount  : unmount /tmp/portal_sync_usb
set -u

CMD="${1:-}"
GADGET="/sys/kernel/config/usb_gadget/g_sync"
MNT="/tmp/portal_sync_usb"

gadget_stop() {
  if [ -d "${GADGET}" ]; then
    echo "" > "${GADGET}/UDC" 2>/dev/null || true
    rm -f "${GADGET}/configs/c.1/ecm.usb0" "${GADGET}/configs/c.1/rndis.usb0" 2>/dev/null || true
    rmdir "${GADGET}/configs/c.1/strings/0x409" 2>/dev/null || true
    rmdir "${GADGET}/configs/c.1" 2>/dev/null || true
    rmdir "${GADGET}/functions/ecm.usb0" "${GADGET}/functions/rndis.usb0" 2>/dev/null || true
    rmdir "${GADGET}/strings/0x409" 2>/dev/null || true
    rmdir "${GADGET}" 2>/dev/null || true
  fi
  ip addr flush dev usb0 2>/dev/null || true
  ip link set usb0 down 2>/dev/null || ifconfig usb0 down 2>/dev/null || true
}

gadget_start() {
  # Do not disturb active MTP gadget
  [ -f /tmp/portal_mtp_active ] && return 1
  modprobe libcomposite 2>/dev/null || true
  modprobe usb_f_ecm 2>/dev/null || true
  modprobe usb_f_rndis 2>/dev/null || true
  [ -d /sys/kernel/config/usb_gadget ] || mount -t configfs none /sys/kernel/config 2>/dev/null || true
  [ -d /sys/kernel/config/usb_gadget ] || return 1

  UDC="$(ls /sys/class/udc 2>/dev/null | head -n 1)"
  [ -n "${UDC}" ] || return 1

  gadget_stop
  mkdir -p "${GADGET}/strings/0x409" "${GADGET}/configs/c.1/strings/0x409" 2>/dev/null || return 1
  echo 0x1d6b > "${GADGET}/idVendor"
  echo 0x0104 > "${GADGET}/idProduct"
  echo "PortalOS" > "${GADGET}/strings/0x409/manufacturer"
  echo "PortalOS Sync" > "${GADGET}/strings/0x409/product"
  echo "PORTALSYNC01" > "${GADGET}/strings/0x409/serialnumber"
  echo "USB Ethernet" > "${GADGET}/configs/c.1/strings/0x409/configuration"

  FUNC=""
  if mkdir -p "${GADGET}/functions/ecm.usb0" 2>/dev/null; then
    FUNC="ecm.usb0"
  elif mkdir -p "${GADGET}/functions/rndis.usb0" 2>/dev/null; then
    FUNC="rndis.usb0"
  else
    gadget_stop
    return 1
  fi

  ln -s "${GADGET}/functions/${FUNC}" "${GADGET}/configs/c.1/${FUNC}" 2>/dev/null || { gadget_stop; return 1; }
  echo "${UDC}" > "${GADGET}/UDC" 2>/dev/null || { gadget_stop; return 1; }
  sleep 1
  ip addr flush dev usb0 2>/dev/null || true
  ip addr add 10.77.0.2/24 dev usb0 2>/dev/null || ifconfig usb0 10.77.0.2 netmask 255.255.255.0 up 2>/dev/null || true
  ip link set usb0 up 2>/dev/null || true
  echo "OK:${FUNC}"
  return 0
}

host_net() {
  modprobe cdc_ether 2>/dev/null || true
  modprobe rndis_host 2>/dev/null || true
  if [ -d /sys/class/net/usb0 ]; then
    ip addr flush dev usb0 2>/dev/null || true
    ip addr add 10.77.0.1/24 dev usb0 2>/dev/null || ifconfig usb0 10.77.0.1 netmask 255.255.255.0 up 2>/dev/null || true
    ip link set usb0 up 2>/dev/null || true
    echo "OK:usb0"
    return 0
  fi
  return 1
}

usb_mount() {
  mkdir -p "${MNT}"
  if mountpoint -q "${MNT}" 2>/dev/null; then
    echo "${MNT}"
    return 0
  fi
  for dev in /dev/sda1 /dev/sdb1 /dev/sdc1 /dev/sda /dev/sdb; do
    [ -b "${dev}" ] || continue
    if mount -o ro "${dev}" "${MNT}" 2>/dev/null; then
      echo "${MNT}"
      return 0
    fi
  done
  return 1
}

usb_unmount() {
  if mountpoint -q "${MNT}" 2>/dev/null; then
    umount "${MNT}" 2>/dev/null || umount -l "${MNT}" 2>/dev/null || true
  fi
}

case "${CMD}" in
  gadget-start) gadget_start ;;
  gadget-stop)  gadget_stop ;;
  host-net)     host_net ;;
  usb-mount)    usb_mount ;;
  usb-unmount)  usb_unmount ;;
  *) echo "Usage: $0 {gadget-start|gadget-stop|host-net|usb-mount|usb-unmount}"; exit 1 ;;
esac
