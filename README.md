# 🐧 Linux Environment Automation

[![Multi-distro test](https://github.com/77777kaz77777/linux-environment-automation/actions/workflows/Multi-Distribution-Execution-Test.yml/badge.svg)](https://github.com/77777kaz77777/linux-environment-automation/actions/workflows/Multi-Distribution-Execution-Test.yml)
[![Bash lint](https://github.com/77777kaz77777/linux-environment-automation/actions/workflows/bash-lint-and-fix.yml/badge.svg)](https://github.com/77777kaz77777/linux-environment-automation/actions/workflows/bash-lint-and-fix.yml)
[![Deploy site](https://github.com/77777kaz77777/linux-environment-automation/actions/workflows/deploy-mkdocs.yml/badge.svg)](https://github.com/77777kaz77777/linux-environment-automation/actions/workflows/deploy-mkdocs.yml)
[![License: MIT](https://img.shields.io/github/license/77777kaz77777/linux-environment-automation)](LICENSE)

Scripts and configs for provisioning, hardening, updating, and maintaining Linux workstations across Fedora, Arch, and Debian-based systems.

**📖 Browse the scripts with explanations: [77777kaz77777.github.io/linux-environment-automation](https://77777kaz77777.github.io/linux-environment-automation/)**

## How It's Organised

| Folder | What's in it |
| --- | --- |
| [`provisioning/`](provisioning/) | First-run setup for new installs |
| [`updates/`](updates/) | Per-distro update scripts |
| [`maintenance/`](maintenance/) | Cleanup and housekeeping |
| [`security/`](security/) | ClamAV scanning, hardening, and network tools |
| [`configs/`](configs/) | Dotfiles and the scripts that install them |
| [`desktop-tweaks/`](desktop-tweaks/) | KDE Plasma and desktop customisation |
| [`utils/`](utils/) | Health report, VPN toggles, and everyday helpers |
| [`tools/`](tools/) | Repository tooling (site generator, redirects); not end-user scripts |

Every push is syntax-checked on Fedora, Rocky Linux, Ubuntu, Debian, Arch, and Alpine, and the main scripts are run on the distros they target.

> **Read a script before running it.** Most of these change system settings and need `sudo`.

---

## 🌳 Repository Structure

<!-- START_SECTION:tree -->
### 📁 configs (Terminal & CLI tool dotfiles)

| File | Description |
| --- | --- |
| <a href="configs/alacritty.toml"><code>alacritty.toml</code></a> | Configuration file for the Alacritty terminal emulator. |
| <a href="configs/dnf.conf"><code>dnf.conf</code></a> | Optimized Fedora DNF package manager config tweaked for max download speeds, parallel downloads, and clean dependency management. |
| <a href="configs/fastfetch-laptop1-config.jsonc"><code>fastfetch-laptop1-config.jsonc</code></a> | Fastfetch system info configuration for the primary laptop (ASUS ROG Zephyrus G15). |
| <a href="configs/fastfetch-laptop2-config.jsonc"><code>fastfetch-laptop2-config.jsonc</code></a> | Fastfetch system info configuration for the secondary laptop (Lenovo ThinkPad T470). |

### 📁 configs/setup-scripts (Dotfile Deployment Scripts)

| File | Description |
| --- | --- |
| <a href="configs/setup-scripts/setup-alacritty.sh"><code>setup-alacritty.sh</code></a> | Automates Alacritty installation, font setup, and configuration for Fedora |
| <a href="configs/setup-scripts/setup-bashrc.sh"><code>setup-bashrc.sh</code></a> | safely installs the custom .bashrc configuration and aliases. |

### 📁 desktop-tweaks (UI customization & desktop scripts)

| File | Description |
| --- | --- |
| <a href="desktop-tweaks/konsole-white-on-black.sh"><code>konsole-white-on-black.sh</code></a> | Script to force the Konsole terminal background to solid black (#000000) with pure white text. |
| <a href="desktop-tweaks/set-login-wallpaper.sh"><code>set-login-wallpaper.sh</code></a> | Script to set a solid black background on the GDM login screen (Ubuntu's GDM). |

### 📁 maintenance (Cleanup & debloat routines)

| File | Description |
| --- | --- |
| <a href="maintenance/clean-mint.sh"><code>clean-mint.sh</code></a> | Cleanup routine for clearing out old APT packages and caches on Linux Mint. |
| <a href="maintenance/debloat-fedora-kde.sh"><code>debloat-fedora-kde.sh</code></a> | Script to remove Akonadi/PIM bloat, unused media tools, office suites, and clear caches on Fedora KDE. |
| <a href="maintenance/fedora-cleanup.sh"><code>fedora-cleanup.sh</code></a> | Full-system cleanup routine for Fedora (Caches, Orphans, Logs, KDE, Trash). |
| <a href="maintenance/slim-services.sh"><code>slim-services.sh</code></a> | Turn off services G15 doesn't use + small tuning for a container host. |
| <a href="maintenance/system-cleanup.sh"><code>system-cleanup.sh</code></a> | Safe cleanup script for wiping temporary files and old system logs |

### 📁 provisioning (Workstation Bootstrap & Setup)

| File | Description |
| --- | --- |
| <a href="provisioning/fedora-rog-setup.sh"><code>fedora-rog-setup.sh</code></a> | Optimization and Setup Script for ASUS ROG Zephyrus G15 on Fedora  KDE |
| <a href="provisioning/setup.sh"><code>setup.sh</code></a> | Automated Linux workstation bootstrap: toolstack, repositories, debloat, scripts, terminal and desktop setup. |

### 📁 security/clamav (ClamAV antivirus setup, scans & signatures)

| File | Description |
| --- | --- |
| <a href="security/clamav/clamav-nightly-scan.service"><code>clamav-nightly-scan.service</code></a> | systemd service that runs the nightly ClamAV scan (clamav-nightly-scan.sh). |
| <a href="security/clamav/clamav-nightly-scan.sh"><code>clamav-nightly-scan.sh</code></a> | Nightly ClamAV scan of /home and system binaries, run by clamav-nightly-scan.timer. |
| <a href="security/clamav/clamav-nightly-scan.timer"><code>clamav-nightly-scan.timer</code></a> | systemd timer that runs clamav-nightly-scan.service every day at 2:00 AM. |
| <a href="security/clamav/clamsig.sh"><code>clamsig.sh</code></a> | Force a ClamAV signature update with freshclam. |
| <a href="security/clamav/setup-clamav-fedora.sh"><code>setup-clamav-fedora.sh</code></a> | Automated script to install and set up ClamAV on Fedora. |
| <a href="security/clamav/sys-scan.sh"><code>sys-scan.sh</code></a> | Manual multi-threaded ClamAV daemon scan of /home and system binaries. |

### 📁 security/hardening (OS hardening scripts per distro)

| File | Description |
| --- | --- |
| <a href="security/hardening/cachyos-hardening.sh"><code>cachyos-hardening.sh</code></a> | Hardening script to apply firewall, AppArmor, and sysctl security tweaks on CachyOS. |
| <a href="security/hardening/fedora-kde-hardening.sh"><code>fedora-kde-hardening.sh</code></a> | Automated security hardening, kernel parameter tuning, and session protection script designed for Fedora KDE. |
| <a href="security/hardening/lockdown-nfs-cockpit.sh"><code>lockdown-nfs-cockpit.sh</code></a> | Disables and masks the NFS server stack, and removes NFS, rpcbind and Cockpit from firewalld's public zone. |
| <a href="security/hardening/mint-hardening.sh"><code>mint-hardening.sh</code></a> | Hardening script to disable unnecessary services, apply sysctl network/kernel protections, and enforce strict file permissions on Linux Mint. |

### 📁 security/lynis (Lynis audits, hardening & rkhunter for Rocky/RHEL)

| File | Description |
| --- | --- |
| <a href="security/lynis/10-ssh-hardening.conf"><code>10-ssh-hardening.conf</code></a> | Installed by harden.sh to /etc/ssh/sshd_config.d/10-hardening.conf |
| <a href="security/lynis/50-hardening.rules"><code>50-hardening.rules</code></a> | Installed by harden.sh (Lynis ACCT-9630) |
| <a href="security/lynis/70-lynis-hardening.conf"><code>70-lynis-hardening.conf</code></a> | Installed by harden.sh (Lynis KRNL-6000 / KRNL-5820) |
| <a href="security/lynis/90-nocore.conf"><code>90-nocore.conf</code></a> | Installed by harden.sh (Lynis KRNL-5820) |
| <a href="security/lynis/coredump-disable.conf"><code>coredump-disable.conf</code></a> | Installed by harden.sh (Lynis KRNL-5820) |
| <a href="security/lynis/custom.prf"><code>custom.prf</code></a> | Lynis profile overrides, installed by harden.sh to /etc/lynis/custom.prf |
| <a href="security/lynis/harden.sh"><code>harden.sh</code></a> | Applies the common Lynis fixes on Rocky/RHEL: sysctl, no core dumps, SSH, auditd rules, rkhunter. |
| <a href="security/lynis/install-dnf-hook.sh"><code>install-dnf-hook.sh</code></a> | Installs a dnf hook that safely refreshes rkhunter's baseline after every package update. |
| <a href="security/lynis/install.sh"><code>install.sh</code></a> | Installs Lynis on Rocky/RHEL (EPEL), adds a weekly audit timer and runs the first audit. |
| <a href="security/lynis/lynis-audit.service"><code>lynis-audit.service</code></a> | Lynis overwrites its report each run: keep a dated copy |
| <a href="security/lynis/lynis-audit.timer"><code>lynis-audit.timer</code></a> | |
| <a href="security/lynis/rkhunter-after-dnf"><code>rkhunter-after-dnf</code></a> | After each dnf transaction, refreshes rkhunter's baseline only if RPM still verifies the tracked files. |
| <a href="security/lynis/rkhunter.action"><code>rkhunter.action</code></a> | /etc/dnf/plugins/post-transaction-actions.d/rkhunter.action |
| <a href="security/lynis/rkhunter.conf.local"><code>rkhunter.conf.local</code></a> | Installed by harden.sh: matches PermitRootLogin no in 10-ssh-hardening.conf |

### 📁 security/network-tools (Port scanner, firewall audit & OSI security reference)

| File | Description |
| --- | --- |
| <a href="security/network-tools/firewall-audit.sh"><code>firewall-audit.sh</code></a> | Read-only firewalld and sshd exposure report: active zones, policies, bound interfaces/sources, SSH listen and auth. |
| <a href="security/network-tools/osi-security-overview.sh"><code>osi-security-overview.sh</code></a> | Custom reference utility that provides a breakdown of security at each OSI layer. |
| <a href="security/network-tools/port-scanner.py"><code>port-scanner.py</code></a> | Educational multi-threaded TCP socket scanner (College Project) |

### 📁 tools (Site generator & repository tooling)

| File | Description |
| --- | --- |
| <a href="tools/apply-organization.py"><code>apply-organization.py</code></a> | This script reads the generated JSON manifest, moves and renames the script files into sanitized category subdirectories, and automatically compiles a ⁠README.md⁠ index table documenting them all. |
| <a href="tools/generate_redirects.py"><code>generate_redirects.py</code></a> | Writes redirect pages so old links to moved scripts keep working on the site. |
| <a href="tools/generate_site_config.py"><code>generate_site_config.py</code></a> | Generates the website's script pages, folder overviews and home page before the build. |
| <a href="tools/organize-scripts.py"><code>organize-scripts.py</code></a> | This script scans a local directory of bash scripts, uses a local LLM via LM Studio to analyze and categorize each one, and compiles the metadata into a JSON manifest file. |
| <a href="tools/update_links.sh"><code>update_links.sh</code></a> | Rewrites relative script/config links in Markdown files to full GitHub URLs. |

### 📁 updates (Full-system update routines per distro)

| File | Description |
| --- | --- |
| <a href="updates/update-arch.sh"><code>update-arch.sh</code></a> | Automated system maintenance and update script for Arch Linux and CachyOS. |
| <a href="updates/update-fedora.sh"><code>update-fedora.sh</code></a> | Automated system maintenance, backup, and upgrade script designed for Fedora KDE. |
| <a href="updates/update-mint.sh"><code>update-mint.sh</code></a> | Automated system update script for Debian/Mint handling APT, Flatpaks, and cleanups. |
| <a href="updates/update-rocky.sh"><code>update-rocky.sh</code></a> | Full system update for Rocky Linux: dnf upgrade, kernel and firmware checks, reboot check. |
| <a href="updates/update-ubuntu.sh"><code>update-ubuntu.sh</code></a> | Automated system update and maintenance script tailored for Ubuntu and Debian. |

### 📁 updates/kernel-ml (ELRepo mainline kernel updates for Rocky/RHEL)

| File | Description |
| --- | --- |
| <a href="updates/kernel-ml/install.sh"><code>install.sh</code></a> | Sets up ELRepo's mainline kernel (kernel-ml) on Rocky/RHEL with a weekly auto-update timer. |
| <a href="updates/kernel-ml/kernel-ml-update.service"><code>kernel-ml-update.service</code></a> | Installed by install.sh: upgrades ELRepo kernel-ml packages (timer: weekly). |
| <a href="updates/kernel-ml/kernel-ml-update.timer"><code>kernel-ml-update.timer</code></a> | |
| <a href="updates/kernel-ml/kernel-update.sh"><code>kernel-update.sh</code></a> | Installs the newest kernel-ml, then checks NVIDIA DKMS, kernel args and the default boot entry before you reboot. |

### 📁 utils (General standalone helper scripts)

| File | Description |
| --- | --- |
| <a href="utils/browser-import.py"><code>browser-import.py</code></a> | Merges Brave/Firefox bookmark exports into one linkding import file, turning folders into tags. |
| <a href="utils/cockpit-vm-diag.sh"><code>cockpit-vm-diag.sh</code></a> | Read-only: why does Cockpit → Virtual machines hang with admin access? |
| <a href="utils/create-script-template.sh"><code>create-script-template.sh</code></a> | Interactive generator that scaffolds a new, executable Bash script with standard headers and strict error handling flags. |
| <a href="utils/fix-cockpit-vms.sh"><code>fix-cockpit-vms.sh</code></a> | Restarts libvirt-dbus and virtqemud when Cockpit says the virtualization service is not active. |
| <a href="utils/manage-vpn.sh"><code>manage-vpn.sh</code></a> | Quick toggle script to bring WireGuard connections up or down using WG-Quick. |
| <a href="utils/pull-script.sh"><code>pull-script.sh</code></a> | Interactively pulls and downloads an individual shell script from  a specified folder within the remote GitHub repository, then makes it executable. |
| <a href="utils/remove-cockpit-banner.sh"><code>remove-cockpit-banner.sh</code></a> | Remove Cockpit's "Web console: https://..." banner from SSH (motd) and console (issue) logins. |
| <a href="utils/system-health-report.sh"><code>system-health-report.sh</code></a> | Diagnostic script that generates a quick report on system health, disk usage, and failed services. |
| <a href="utils/toggle-tailscale.sh"><code>toggle-tailscale.sh</code></a> | Script to easily toggle Tailscale connections, including a prompt for selecting an exit node. |
| <a href="utils/virt-remover.sh"><code>virt-remover.sh</code></a> | Interactive script to uninstall virt-manager or completely purge the KVM/libvirt virtualization stack. |
| <a href="utils/zipscan.py"><code>zipscan.py</code></a> | Checks each entry in a zip, even a truncated one, for completeness and CRC errors. |
<!-- END_SECTION:tree -->
