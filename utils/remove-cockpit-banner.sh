#!/bin/bash
# Removes Cockpit's "Web console: https://..." banner from SSH (motd) and console (issue) logins.
# _netsharedpath stops rpm from re-creating the symlinks when cockpit-ws updates.
# Run:  sudo ~/claude/remove-cockpit-banner.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || {
  echo "run with sudo"
  exit 1
}
echo '%_netsharedpath /etc/motd.d/cockpit:/etc/issue.d/cockpit.issue' >/etc/rpm/macros.no-cockpit-banner
rm -f /etc/motd.d/cockpit /etc/issue.d/cockpit.issue
ls -l /etc/motd.d/ /etc/issue.d/
echo "rpm: $(rpm --eval '%_netsharedpath')"
