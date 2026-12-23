#!/usr/bin/env bash
# Read-only diagnosis of why Cockpit's Virtual machines page hangs with admin access.
# Run:  sudo ~/claude/cockpit-vm-diag.sh 2>&1 | tee ~/claude/cockpit-vm-diag.txt
[ "$(id -u)" -eq 0 ] || {
  echo "run with sudo"
  exit 1
}
t() {
  local s=$(date +%s.%N)
  timeout 15 "$@"
  local rc=$?
  printf '   (%s: rc=%s, %.1fs)\n' "$*" "$rc" "$(echo "$(date +%s.%N) - $s" | bc)"
}
V="virsh -c qemu:///system"

echo "== domains"
t "$V" list --all
echo "== networks"
t "$V" net-list --all
echo "== storage pools"
t "$V" pool-list --all --details
for p in $($V pool-list --all --name 2>/dev/null); do
  echo "-- pool $p"
  t "$V" pool-info "$p"
  path=$($V pool-dumpxml "$p" 2>/dev/null | sed -n 's:.*<path>\(.*\)</path>.*:\1:p' | head -1)
  echo "   target: $path $([ -e "$path" ] && echo exists || echo MISSING)"
  t "$V" pool-refresh "$p"
done
echo "== domain disks/ISOs (missing files make the page error)"
for d in $($V list --all --name 2>/dev/null); do
  $V domblklist "$d" --details 2>/dev/null | awk 'NR>2 && $4!="-" && $4!=""{print $4}' | while read -r f; do
    echo "   $d: $f $([ -e "$f" ] && echo ok || echo MISSING)"
  done
done
echo "== node devices / capabilities (cockpit calls these at load)"
t sh -c "$V nodedev-list >/dev/null"
t sh -c "$V capabilities >/dev/null"
t sh -c "$V domcapabilities >/dev/null"
echo "== libvirt-dbus as root (the path Cockpit admin mode uses)"
for m in ListDomains ListNetworks ListStoragePools; do
  t busctl --system call org.libvirt /org/libvirt/QEMU org.libvirt.Connect $m u 0
done
echo "== polkit rules"
ls -l /etc/polkit-1/rules.d/ /usr/share/polkit-1/rules.d/ | grep -iE "virt|total|^/"
echo "== recent libvirt / cockpit errors"
journalctl --since -2h -u 'virt*' -u libvirt-dbus -u 'cockpit*' -p warning --no-pager | tail -30
