#!/usr/bin/env bash
# Description: Restarts libvirt-dbus and virtqemud when Cockpit says the virtualization service is not active.
# Cockpit "Virtualization service (libvirt) is not active" = Cockpit's first call to
# libvirt-dbus (system bus, as root) failed. Test it, restart the bridge, test again.
# Run:  sudo ~/claude/fix-cockpit-vms.sh
[ "$(id -u)" -eq 0 ] || {
  echo "run with sudo"
  exit 1
}
test_call() {
  echo "-- libvirt-dbus GetVersion as root:"
  timeout 15 busctl --system get-property org.libvirt /org/libvirt/QEMU org.libvirt.Connect LibVersion 2>&1
  echo "-- direct virsh:"
  timeout 15 virsh -c qemu:///system list --all 2>&1
}
echo "== before"
test_call
echo "== restarting libvirt-dbus + virtqemud (no VM is running)"
systemctl restart libvirt-dbus.service virtqemud.service
sleep 2
echo "== after"
test_call
echo "== errors since restart"
journalctl --since -1min -u libvirt-dbus -u virtqemud -p warning --no-pager
echo
echo "Now reload Cockpit → Virtual machines (Ctrl+Shift+R)."
