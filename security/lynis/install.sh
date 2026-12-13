#!/usr/bin/env bash
# Description: Installs Lynis on Rocky/RHEL (EPEL), adds a weekly audit timer and runs the first audit.
#
# Usage: sudo ./install.sh [--dry-run] [--yes] [--help]
#   Reports: /var/log/lynis-report.dat (latest), /var/log/lynis-reports/ (dated copies)
set -Eeuo pipefail
trap 'echo "install.sh: failed at line $LINENO" >&2' ERR

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRY=0
YES=0

usage() { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; }
run() { if ((DRY)); then echo "  [dry-run] $*"; else "$@"; fi; }

check_os() {
  # shellcheck source=/dev/null
  . /etc/os-release
  case " ${ID:-} ${ID_LIKE:-} " in
    *" rhel "* | *" fedora "* | *" rocky "* | *" almalinux "*) ;;
    *)
      echo "Only for Rocky/Alma/RHEL/Fedora (found ${ID:-unknown})" >&2
      exit 1
      ;;
  esac
  OS_ID="$ID"
}

enable_epel() {
  [[ "$OS_ID" == fedora ]] && return 0
  rpm -q epel-release >/dev/null 2>&1 && return 0
  echo "== Enabling CRB + EPEL"
  run dnf -y install dnf-plugins-core
  run dnf config-manager --set-enabled crb
  run dnf -y install epel-release
}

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
  check_os

  if ! ((YES || DRY)); then
    read -rp "Install Lynis and a weekly audit timer? [y/N] " a
    [[ "$a" == [yY]* ]] || exit 0
  fi

  enable_epel
  echo "== Installing Lynis"
  rpm -q lynis >/dev/null 2>&1 || run dnf -y install lynis

  echo "== Weekly audit timer (Sun ~04:30)"
  run install -m 644 "$DIR/lynis-audit.service" "$DIR/lynis-audit.timer" /etc/systemd/system/
  run systemctl daemon-reload
  run systemctl enable --now lynis-audit.timer

  echo "== First audit (a few minutes)"
  run systemctl start lynis-audit.service
  ((DRY)) || grep -E '^hardening_index=' /var/log/lynis-report.dat
  echo "Next: sudo ./harden.sh to apply the common fixes."
}
main "$@"
