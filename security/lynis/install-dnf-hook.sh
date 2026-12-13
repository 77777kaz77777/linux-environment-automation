#!/usr/bin/env bash
# Description: Installs a dnf hook that safely refreshes rkhunter's baseline after every package update.
#
# Usage: sudo ./install-dnf-hook.sh [--dry-run] [--help]
#   Log: /var/log/rkhunter/after-dnf.log
set -Eeuo pipefail
trap 'echo "install-dnf-hook.sh: failed at line $LINENO" >&2' ERR

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRY=0

usage() { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; }
run() { if ((DRY)); then echo "  [dry-run] $*"; else "$@"; fi; }

main() {
  case "${1:-}" in
    --dry-run) DRY=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    "") ;;
    *)
      usage
      exit 2
      ;;
  esac
  ((DRY)) || [[ $EUID -eq 0 ]] || {
    echo "Run with sudo" >&2
    exit 1
  }
  command -v rkhunter >/dev/null || ((DRY)) || {
    echo "rkhunter not installed: run harden.sh first" >&2
    exit 1
  }

  rpm -q python3-dnf-plugin-post-transaction-actions >/dev/null 2>&1 ||
    run dnf -y install python3-dnf-plugin-post-transaction-actions
  run install -m 755 -o root -g root "$DIR/rkhunter-after-dnf" /usr/local/sbin/rkhunter-after-dnf
  run restorecon /usr/local/sbin/rkhunter-after-dnf || true
  run install -d /etc/dnf/plugins/post-transaction-actions.d
  run install -m 644 -o root -g root "$DIR/rkhunter.action" /etc/dnf/plugins/post-transaction-actions.d/rkhunter.action

  echo "Installed. Test run started in the background (about 3 min):"
  run systemd-run --quiet --no-block --collect --unit=rkhunter-after-dnf /usr/local/sbin/rkhunter-after-dnf
  echo "  follow with: sudo tail -f /var/log/rkhunter/after-dnf.log"
}
main "$@"
