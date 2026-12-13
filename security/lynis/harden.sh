#!/usr/bin/env bash
# Description: Applies the common Lynis fixes on Rocky/RHEL: sysctl, no core dumps, SSH, auditd rules, rkhunter.
#
# Usage: sudo ./harden.sh [--dry-run] [--yes] [--only STEP,...] [--help]
#   Steps: sysctl, coredump, ssh, auditd, rkhunter, lynis   (default: all, in that order)
#   Run install.sh first. Password SSH login stays on (see 10-ssh-hardening.conf).
set -Eeuo pipefail
trap 'echo "harden.sh: failed at line $LINENO" >&2' ERR

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRY=0
YES=0
ONLY="sysctl,coredump,ssh,auditd,rkhunter,lynis"
LOCK=/run/lynis-harden.lock

usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; }
run() { if ((DRY)); then echo "  [dry-run] $*"; else "$@"; fi; }
want() { [[ ",$ONLY," == *",$1,"* ]]; }

# Install src to dst only when the content differs; keep a backup of the old file.
put() {
  local mode="$1" src="$2" dst="$3"
  if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
    echo "  unchanged: $dst"
    return 0
  fi
  if [[ -f "$dst" ]]; then run cp -p "$dst" "$dst.bak-$(date +%F)"; fi
  run install -D -m "$mode" "$src" "$dst"
}

step_sysctl() {
  echo "== Kernel sysctl hardening"
  put 644 "$DIR/70-lynis-hardening.conf" /etc/sysctl.d/70-lynis-hardening.conf
  run sysctl --system >/dev/null
  # catch a later file overriding these values
  ((DRY)) || sysctl fs.protected_fifos fs.suid_dumpable kernel.dmesg_restrict \
    kernel.kptr_restrict kernel.yama.ptrace_scope net.core.bpf_jit_harden
}

step_coredump() {
  echo "== Disable core dumps"
  put 644 "$DIR/90-nocore.conf" /etc/security/limits.d/90-nocore.conf
  put 644 "$DIR/coredump-disable.conf" /etc/systemd/coredump.conf.d/disable.conf
}

step_ssh() {
  echo "== SSH hardening"
  local dst=/etc/ssh/sshd_config.d/10-hardening.conf bak
  if ((DRY)); then
    put 600 "$DIR/10-ssh-hardening.conf" "$dst"
    return 0
  fi
  bak="$(mktemp)"
  if [[ -f "$dst" ]]; then cp -p "$dst" "$bak"; fi
  put 600 "$DIR/10-ssh-hardening.conf" "$dst"
  if sshd -t; then
    systemctl reload sshd
    sshd -T | grep -E '^(permitrootlogin|maxauthtries|loglevel|passwordauthentication) '
  else
    echo "sshd config test FAILED: restoring previous file" >&2
    if [[ -s "$bak" ]]; then cp -p "$bak" "$dst"; else rm -f "$dst"; fi
    rm -f "$bak"
    exit 1
  fi
  rm -f "$bak"
}

step_auditd() {
  echo "== auditd rules"
  rpm -q audit >/dev/null 2>&1 || run dnf -y install audit
  put 600 "$DIR/50-hardening.rules" /etc/audit/rules.d/50-hardening.rules
  ((DRY)) && return 0
  if auditctl -s | grep -q '^enabled 2'; then
    echo "  rules are locked (enabled 2): they load on next reboot"
  else
    augenrules --load
  fi
  echo "  active keyed rules: $(auditctl -l | grep -c -- '-k ' || true)"
}

step_rkhunter() {
  echo "== rkhunter (EPEL)"
  rpm -q rkhunter >/dev/null 2>&1 || run dnf -y install rkhunter
  put 640 "$DIR/rkhunter.conf.local" /etc/rkhunter.conf.local
  ((DRY)) && return 0
  rkhunter -C
  rkhunter --update --nocolors >/dev/null 2>&1 || true # non-zero is normal when nothing changed
  rkhunter --propupd --nocolors                        # baseline of the current binaries
  rkhunter --check --sk --rwo --nocolors || true
  echo "  After dnf updates rkhunter flags changed binaries: see install-dnf-hook.sh"
}

step_lynis() {
  echo "== Lynis profile + re-audit"
  put 640 "$DIR/custom.prf" /etc/lynis/custom.prf
  ((DRY)) && return 0
  if systemctl cat lynis-audit.service >/dev/null 2>&1; then
    systemctl start lynis-audit.service
    grep -E '^hardening_index=' /var/log/lynis-report.dat
    echo "  warnings: $(grep -c '^warning\[\]=' /var/log/lynis-report.dat || true)"
  else
    echo "  lynis-audit.service missing: run install.sh first"
  fi
}

main() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) DRY=1 ;;
      -y | --yes) YES=1 ;;
      --only)
        ONLY="${2:?--only needs a list}"
        shift
        ;;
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
  if ! ((DRY)); then
    exec 9>"$LOCK"
    flock -n 9 || {
      echo "harden.sh is already running" >&2
      exit 1
    }
  fi
  if ! ((YES || DRY)); then
    read -rp "Apply steps: $ONLY ? [y/N] " a
    [[ "$a" == [yY]* ]] || exit 0
  fi
  want sysctl && step_sysctl
  want coredump && step_coredump
  want ssh && step_ssh
  want auditd && step_auditd
  want rkhunter && step_rkhunter
  want lynis && step_lynis
  echo "Done."
}
main "$@"
