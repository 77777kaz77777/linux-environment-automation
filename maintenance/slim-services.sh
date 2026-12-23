#!/bin/bash
# Turns off services that a laptop used as a container host doesn't need, and applies small tuning. Dry run by default.
#   sudo ~/slim-services.sh            # dry run: show what would change
#   sudo ~/slim-services.sh -y         #  apply
#   sudo ~/slim-services.sh -y --kdump # also drop kdump + its 256M RAM reservation
# Undo any unit:  sudo systemctl enable --now <unit>
set -uo pipefail
[[ $EUID -eq 0 ]] || {
  echo "run with sudo"
  exit 1
}
APPLY=0
KDUMP=0
for a in "$@"; do case $a in -y) APPLY=1 ;; --kdump) KDUMP=1 ;; esac done
run() { if ((APPLY)); then "$@"; else echo "    would: $*"; fi; }

off() { # off "<reason>" unit...
  local why=$1
  shift
  local todo=()
  for u in "$@"; do
    systemctl cat "$u" &>/dev/null || continue
    { systemctl is-enabled -q "$u" 2>/dev/null || systemctl is-active -q "$u"; } && todo+=("$u")
  done
  ((${#todo[@]})) || return 0
  echo "  - $why: ${todo[*]}"
  run systemctl disable --now "${todo[@]}" -q
}

echo "== Services"
# PCP: nothing reads it (cockpit-pcp not installed, nothing consumes it). ~9s boot, constant writes to the NV2.
off "PCP metrics (unused)" \
  pmcd pmlogger pmie pmie_farm pmlogger_farm pmproxy \
  pmie_check.timer pmie_daily.timer pmie_farm_check.timer pmlogger_check.timer pmlogger_daily.timer pmlogger_farm_check.timer

[[ -z $(ls -A /var/lib/bluetooth/*/ 2>/dev/null | grep -E '^([0-9A-F]{2}:){5}') ]] && off "Bluetooth (no paired devices)" bluetooth
grep -q '^md' /proc/mdstat || off "MD RAID (no arrays)" mdmonitor raid-check.timer
[[ -z $(ls -A /etc/iscsi/nodes 2>/dev/null) ]] && off "iSCSI (no targets)" iscsi-onboot iscsi-starter iscsid.socket iscsiuio.socket iscsid
[[ -f /etc/multipath.conf ]] || off "Multipath (not configured)" multipathd multipathd.socket
off "NVMe-over-Fabrics boot connect (no fabrics)" nvmefc-boot-connections
off "libstoragemgmt (SAN array management)" libstoragemgmt
off "gssproxy (Kerberos/NFS helper; NFS is masked)" gssproxy
[[ -z $(atq 2>/dev/null) ]] && off "atd (no queued jobs; cron + timers in use)" atd
echo "  = libvirt kept (kaz has a VM in Cockpit)"
virsh -c qemu:///system list --all 2>/dev/null | sed -n '3,$p' | grep . | sed 's/^/      /'

if ((KDUMP)); then
  echo "  - kdump + crashkernel=… (frees 256M RAM, ~15s boot; loses kernel crash dumps)"
  run systemctl disable --now kdump -q
  run grubby --update-kernel=ALL --remove-args=crashkernel
else
  echo "  = kdump kept (pass --kdump to drop it; frees 256M, but no crash dumps on kernel-ml panics)"
fi

echo "== Tuning (tuned profile 'homelab' = balanced + container-host tweaks)"
echo "  - THP always->madvise (Postgres/Redis prefer it), swappiness 60->10, overcommit=1 (fixes Redis warning)"
if ((APPLY)); then
  d=/etc/tuned/homelab
  [[ -d /etc/tuned/profiles ]] && d=/etc/tuned/profiles/homelab
  mkdir -p $d
  cat >$d/tuned.conf <<'EOF'
[main]
summary=balanced + homelab container host tweaks
include=balanced

[vm]
transparent_hugepages=madvise

[sysctl]
vm.swappiness=10
vm.overcommit_memory=1
EOF
  tuned-adm profile homelab
fi

echo
echo "== Result"
if ((APPLY)); then
  echo "  active tuned: $(tuned-adm active | sed 's/.*: //')   THP: $(cat /sys/kernel/mm/transparent_hugepage/enabled)"
  echo "  swappiness=$(sysctl -n vm.swappiness) overcommit=$(sysctl -n vm.overcommit_memory)"
  echo "  failed units: $(systemctl --failed --no-legend --plain | awk '{print $1}' | paste -sd' ' | sed 's/^$/none/')"
  echo "  running services: $(systemctl list-units --type=service --state=running --no-legend | wc -l)"
else
  echo "  dry run only — re-run with -y to apply"
fi
