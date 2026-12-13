#!/usr/bin/env bash
# Description: Installs the newest kernel-ml, then checks NVIDIA DKMS, kernel args and the default boot entry before you reboot.
#
# Usage: sudo ./kernel-update.sh [--dry-run] [--help]
#   KERNEL_ARGS="arg1 arg2"  kernel arguments that must be on the new kernel (default: none)
#   Does NOT reboot. Fixes what it can and asks you to re-run to confirm.
set -Eeuo pipefail
trap 'echo "kernel-update.sh: failed at line $LINENO" >&2' ERR

KERNEL_ARGS="${KERNEL_ARGS:-}"
DRY=0
FAIL=0

usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; }
run() { if ((DRY)); then echo "  [dry-run] $*"; else "$@"; fi; }
ok() { echo "  [OK]   $*"; }
bad() {
  echo "  [FAIL] $*"
  FAIL=1
}

has_nvidia() {
  local d
  for d in /sys/bus/pci/devices/*; do # NVIDIA (0x10de) display device (class 0x03xxxx)
    [[ "$(cat "$d/vendor" 2>/dev/null)" == 0x10de && "$(cat "$d/class" 2>/dev/null)" == 0x03* ]] && return 0
  done
  return 1
}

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
  rpm -q kernel-ml-core >/dev/null 2>&1 || {
    echo "kernel-ml not installed: run install.sh first" >&2
    exit 1
  }

  echo "== Installing"
  if systemctl cat kernel-ml-update.service >/dev/null 2>&1; then
    run systemctl start kernel-ml-update.service || bad "update failed: journalctl -u kernel-ml-update"
  else
    run dnf -y --enablerepo=elrepo-kernel upgrade 'kernel-ml*' || bad "dnf upgrade failed"
  fi

  local new img args a def
  new=$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-ml-core | sort -V | tail -1)
  img=/boot/vmlinuz-$new
  echo
  echo "== Newest kernel-ml: $new"

  echo "== NVIDIA DKMS"
  if ! has_nvidia; then
    ok "no NVIDIA GPU: skipped"
  elif dkms status | grep -q "$new.*installed"; then
    ok "$(dkms status | grep "$new")"
  else
    echo "  building..."
    run dkms autoinstall -k "$new" || true
    dkms status | grep -q "$new.*installed" && ok "built for $new" || bad "NVIDIA module NOT built for $new: don't reboot into it"
  fi

  echo "== Boot entry"
  [[ -f "$img" ]] && ok "$img present" || bad "$img missing"
  args=$(grubby --info="$img" 2>/dev/null | sed -n 's/^args=//p')
  for a in $KERNEL_ARGS; do
    if grep -q -- "$a" <<<"$args"; then
      ok "$a"
    else
      run grubby --update-kernel="$img" --args="$a"
      bad "$a was missing: added, re-run to confirm"
    fi
  done
  def=$(grubby --default-kernel)
  if [[ "$def" == "$img" ]]; then
    ok "default: $def"
  else
    run grubby --set-default="$img"
    bad "default was $def: set to $img, re-run to confirm"
  fi

  echo
  if ((FAIL)); then
    echo "== CHECK ABOVE before rebooting"
    exit 1
  fi
  echo "== READY: reboot when convenient"
}
main "$@"
