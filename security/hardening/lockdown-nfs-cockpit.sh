#!/usr/bin/env bash
# Description: Disables and masks the NFS server stack, and removes NFS, rpcbind and Cockpit from firewalld's public zone.
#
# Usage: sudo ./lockdown-nfs-cockpit.sh [--dry-run] [--yes] [--help]
#   Cockpit stays reachable from any other zone you've allowed it in (for example trusted, for a VPN interface).
#   Undo: systemctl unmask nfs-server rpcbind.socket rpcbind; firewall-cmd --permanent --zone=public --add-service=cockpit
set -Eeuo pipefail
trap 'echo "lockdown-nfs-cockpit.sh: failed at line $LINENO" >&2' ERR

ZONE="${ZONE:-public}"
UNITS=(nfs-server nfs-mountd nfsdcld nfs-idmapd rpc-statd rpcbind.socket rpcbind)
DRY=0
YES=0

usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; }
run() { if ((DRY)); then echo "  [dry-run] $*"; else "$@"; fi; }

main() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) DRY=1 ;;
      -y | --yes) YES=1 ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        usage
        exit 2
        ;;
    esac
    shift
  done
  ((DRY)) || [[ $EUID -eq 0 ]] || {
    echo "Run with sudo" >&2
    exit 1
  }
  echo "Will disable: ${UNITS[*]}"
  echo "Will remove from zone '$ZONE': nfs nfs3 mountd rpc-bind cockpit, 9090/tcp"
  if ! ((YES || DRY)); then
    read -rp "Continue? [y/N] " a
    [[ "$a" == [yY]* ]] || exit 0
  fi

  local s
  run systemctl disable --now "${UNITS[@]}" 2>/dev/null || true
  run systemctl mask nfs-server rpcbind.socket rpcbind
  for s in nfs nfs3 mountd rpc-bind cockpit; do
    run firewall-cmd -q --permanent --zone="$ZONE" --remove-service="$s" 2>/dev/null || true
  done
  run firewall-cmd -q --permanent --zone="$ZONE" --remove-port=9090/tcp 2>/dev/null || true
  run firewall-cmd --reload

  ((DRY)) && return 0
  echo "=== zone $ZONE ==="
  firewall-cmd --zone="$ZONE" --list-all
  echo "=== NFS units ==="
  systemctl is-active "${UNITS[@]}" | paste -sd' ' || true
}
main "$@"
