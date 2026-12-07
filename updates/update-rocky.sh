#!/usr/bin/env bash
# Description: Full system update for Rocky Linux: dnf upgrade, kernel and firmware checks, reboot check.
#   update        refresh metadata + upgrade all packages (asks to confirm)
#   update -y     same, no prompt
#   update -c     check only: list pending updates, change nothing
set -uo pipefail

ASSUME=""
CHECK=0
for a in "$@"; do
  case "$a" in
    -y | --yes) ASSUME="-y" ;;
    -c | --check) CHECK=1 ;;
    -h | --help)
      sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "unknown option: $a" >&2
      exit 2
      ;;
  esac
done

[[ $EUID -eq 0 ]] || exec sudo "$0" "$@"

b() { printf '\n\e[1;36m==> %s\e[0m\n' "$*"; }

if ((CHECK)); then
  b "Pending package updates"
  dnf check-update --refresh
  rc=$?
  [[ $rc -eq 0 ]] && echo "Everything is up to date."
  if command -v fwupdmgr >/dev/null; then
    b "Firmware updates"
    fwupdmgr refresh --force >/dev/null 2>&1
    fwupdmgr get-updates --no-unreported-check 2>/dev/null || true
  fi
  exit 0
fi

b "Upgrading packages (dnf)"
dnf upgrade --refresh $ASSUME || {
  echo "dnf upgrade failed" >&2
  exit 1
}

# No autoremove on purpose: removing kernels/deps here can cascade into
# dkms + the NVIDIA driver. Review `dnf autoremove` by hand if needed.

b "Default boot kernel"
def=$(grubby --default-kernel 2>/dev/null)
echo "$def"
if [[ "$def" != *elrepo* ]]; then
  printf '\e[1;33mWARNING: default kernel is not kernel-ml (ELRepo) — check 99-prefer-kernel-ml.install\e[0m\n'
fi

if command -v fwupdmgr >/dev/null; then
  b "Firmware updates (not applied automatically)"
  fwupdmgr refresh --force >/dev/null 2>&1
  fwupdmgr get-updates --no-unreported-check 2>/dev/null &&
    echo "Apply with: sudo fwupdmgr update" || true
fi

b "Reboot check"
if dnf needs-restarting -r >/dev/null 2>&1; then
  echo "No reboot needed."
else
  printf '\e[1;33mReboot recommended:\e[0m\n'
  dnf needs-restarting -r 2>/dev/null | sed -n '2,$p'
fi

echo
echo "rkhunter baseline is handled by the dnf hook (/var/log/rkhunter/after-dnf.log)."
