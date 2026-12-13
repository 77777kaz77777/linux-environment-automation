#!/usr/bin/env bash
# Description: Read-only firewalld and sshd exposure report: active zones, policies, bound interfaces/sources, SSH listen and auth.
#
# Usage: sudo ./firewall-audit.sh [--help]
set -Eeuo pipefail
trap 'echo "firewall-audit.sh: failed at line $LINENO" >&2' ERR

main() {
  [[ "${1:-}" == -h || "${1:-}" == --help ]] && {
    sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
  }
  [[ $EUID -eq 0 ]] || {
    echo "Run with sudo" >&2
    exit 1
  }
  command -v firewall-cmd >/dev/null || {
    echo "firewalld not installed" >&2
    exit 1
  }
  local z p i s
  for z in $(firewall-cmd --get-active-zones | grep -v '^ ' | awk '{print $1}'); do
    echo "### zone $z"
    firewall-cmd --zone="$z" --list-all
  done
  echo "### default zone: $(firewall-cmd --get-default-zone)"
  for p in $(firewall-cmd --get-policies); do
    echo "### policy $p"
    firewall-cmd --info-policy="$p"
  done
  echo "### zones with sources/interfaces (permanent)"
  for z in $(firewall-cmd --get-zones); do
    i=$(firewall-cmd --permanent --zone="$z" --list-interfaces)
    s=$(firewall-cmd --permanent --zone="$z" --list-sources)
    [[ -n "$i$s" ]] && echo "$z: interfaces=[$i] sources=[$s]"
  done
  echo "### sshd effective listen/auth"
  sshd -T 2>/dev/null | grep -Ei '^(listenaddress|port|passwordauthentication|permitrootlogin) ' || true
}
main "$@"
