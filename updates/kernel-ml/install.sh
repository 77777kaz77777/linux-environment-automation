#!/usr/bin/env bash
# Description: Sets up ELRepo's mainline kernel (kernel-ml) on Rocky/RHEL with a weekly auto-update timer.
#
# Usage: sudo ./install.sh [--dry-run] [--yes] [--help]
#   Adds the ELRepo repo if missing, installs kernel-ml, enables kernel-ml-update.timer (Sun ~03:30).
#   Does not change the default boot kernel or reboot: use kernel-update.sh to check before rebooting.
set -Eeuo pipefail
trap 'echo "install.sh: failed at line $LINENO" >&2' ERR

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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
  # shellcheck source=/dev/null
  . /etc/os-release
  case " ${ID:-} ${ID_LIKE:-} " in
    *" rhel "* | *" rocky "* | *" almalinux "*) ;;
    *)
      echo "Only for Rocky/Alma/RHEL (found ${ID:-unknown})" >&2
      exit 1
      ;;
  esac
  local major="${VERSION_ID%%.*}"

  if ! ((YES || DRY)); then
    read -rp "Install kernel-ml from ELRepo and enable weekly updates? [y/N] " a
    [[ "$a" == [yY]* ]] || exit 0
  fi

  if ! rpm -q elrepo-release >/dev/null 2>&1; then
    echo "== Adding ELRepo"
    run rpm --import https://www.elrepo.org/RPM-GPG-KEY-elrepo.org
    run dnf -y install "https://www.elrepo.org/elrepo-release-${major}.el${major}.elrepo.noarch.rpm"
  fi
  echo "== Installing kernel-ml"
  rpm -q kernel-ml-core >/dev/null 2>&1 || run dnf -y --enablerepo=elrepo-kernel install kernel-ml

  echo "== Weekly update timer"
  run install -m 644 "$DIR/kernel-ml-update.service" "$DIR/kernel-ml-update.timer" /etc/systemd/system/
  run systemctl daemon-reload
  run systemctl enable --now kernel-ml-update.timer
  ((DRY)) || systemctl list-timers --no-pager kernel-ml-update.timer | head -2
}
main "$@"
