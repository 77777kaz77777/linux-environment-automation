#!/usr/bin/env bash
# Automated Linux workstation bootstrap: toolstack, repositories, debloat, scripts, terminal and desktop setup.
# Supports Fedora / RHEL-family (dnf, dnf5) and Arch-family (pacman) systems. Run with sudo.
#
# No `set -e` on purpose: each step records its own failures and the script carries on,
# then prints a summary. The ERR trap below logs the line number of every failed command.
set -Euo pipefail

# -----------------------------------------------------------------------------
# Constants (the repo URLs can be overridden from the environment)
# -----------------------------------------------------------------------------
REPO_URL="${REPO_URL:-https://github.com/77777kaz77777/linux-environment-automation.git}"
WALLPAPER_REPO_URL="${WALLPAPER_REPO_URL:-https://github.com/77777kaz77777/wallpapers.git}"
INSTALL_DIR="/usr/local/bin"
NERD_FONTS_VERSION="v3.5.1"
ALL_STEPS=(PREREQS CORE DEBLOAT FLATPAKS GITHUB TERM DESKTOP)

# -----------------------------------------------------------------------------
# Options
# -----------------------------------------------------------------------------
DRY_RUN=0
ASSUME_YES=0
ONLY=""
TARGET_USER=""

usage() {
  cat <<EOF
Usage: sudo bash $(basename "$0") [options]

Sets up a Fedora / RHEL-family / Arch-family workstation. With no options it shows a menu.

Options:
  -y, --yes          Don't show menus or questions; use the default choices
                     (and remove the debloat list without asking)
      --only STEPS   Run only these steps, comma-separated, no step menu:
                     ${ALL_STEPS[*]}
  -n, --dry-run      Show what would be done, change nothing (works without sudo)
      --user NAME    Set up this user's home folder (default: the user who ran sudo)
  -h, --help         Show this help

Examples:
  sudo bash $(basename "$0")
  sudo bash $(basename "$0") --only CORE,FLATPAKS
  bash $(basename "$0") --dry-run --yes
EOF
}

while (($# > 0)); do
  case "$1" in
    -y | --yes) ASSUME_YES=1 ;;
    -n | --dry-run) DRY_RUN=1 ;;
    --only)
      [[ $# -ge 2 ]] || {
        echo "--only needs a list of steps" >&2
        exit 2
      }
      ONLY="$2"
      shift
      ;;
    --only=*) ONLY="${1#*=}" ;;
    --user)
      [[ $# -ge 2 ]] || {
        echo "--user needs a user name" >&2
        exit 2
      }
      TARGET_USER="$2"
      shift
      ;;
    --user=*) TARGET_USER="${1#*=}" ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ -n "$ONLY" ]]; then
  ONLY="${ONLY^^}"
  IFS=',' read -ra ONLY_LIST <<<"$ONLY"
  for s in "${ONLY_LIST[@]}"; do
    if [[ " ${ALL_STEPS[*]} " != *" $s "* ]]; then
      echo "Unknown step in --only: '$s' (valid: ${ALL_STEPS[*]})" >&2
      exit 2
    fi
  done
fi

# -----------------------------------------------------------------------------
# Pre-flight checks
# -----------------------------------------------------------------------------
if [[ "$EUID" -ne 0 && $DRY_RUN -eq 0 ]]; then
  echo "This script must be run as root. Re-run it with: sudo bash $0"
  echo "(Or preview it without changes: bash $0 --dry-run)"
  exit 1
fi

# As root, the target is the user who ran sudo; without root (dry run) it is yourself
if [[ "$EUID" -eq 0 ]]; then
  REAL_USER="${TARGET_USER:-${SUDO_USER:-}}"
else
  REAL_USER="${TARGET_USER:-$(id -un)}"
fi
if [[ -z "$REAL_USER" || "$REAL_USER" == "root" ]]; then
  echo "Run this with sudo from your normal user account (not as root directly),"
  echo "or name the user with --user NAME, so your shell, terminal and desktop"
  echo "settings go to the right home folder."
  exit 1
fi
if ! getent passwd "$REAL_USER" >/dev/null; then
  echo "User '$REAL_USER' does not exist."
  exit 1
fi
REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
REAL_GROUP=$(id -gn "$REAL_USER")
if [[ -z "$REAL_HOME" || ! -d "$REAL_HOME" ]]; then
  echo "Could not find the home folder for user '$REAL_USER'."
  exit 1
fi

# Log to /var/log when root, otherwise (dry run without sudo) to a temp file
if [[ "$EUID" -eq 0 ]]; then
  LOG_FILE="/var/log/workstation-setup-$(date +%Y%m%d-%H%M%S).log"
  LOCK_DIR="/run/workstation-setup.lock"
else
  LOG_FILE=$(mktemp "${TMPDIR:-/tmp}/workstation-setup-XXXXXX.log")
  LOCK_DIR="${TMPDIR:-/tmp}/workstation-setup-$EUID.lock"
fi
echo "=== Workstation setup log: $(date) ===" >"$LOG_FILE"

# fd 5 is the screen, so dry-run messages show even when a command's output goes to the log
exec 5>&1

# -----------------------------------------------------------------------------
# Logging, cleanup and result tracking
# -----------------------------------------------------------------------------
FAILURES=()
TMP_DIRS=()
LOCK_HELD=0

log() { echo -e "$1" | tee -a "$LOG_FILE"; }
ok() { log "[✔] $1"; }
info() { log "[+] $1"; }
skip() { log "[=] $1"; }
warn() { log "[!] $1"; }
fail() {
  log "[✘] $1"
  FAILURES+=("$1")
}
# Report what a dry run would do (always shown on screen, also logged)
would() {
  echo "[~] would: $*" >&5
  echo "[~] would: $*" >>"$LOG_FILE"
}

# shellcheck disable=SC2329 # called from the ERR trap
on_err() {
  echo "[debug] line $1 exited $2: $3" >>"$LOG_FILE"
}
trap 'on_err "$LINENO" "$?" "$BASH_COMMAND"' ERR

# shellcheck disable=SC2329 # called from the EXIT trap
cleanup() {
  local d
  for d in "${TMP_DIRS[@]}"; do rm -rf "$d"; done
  if [[ $LOCK_HELD -eq 1 ]]; then rm -rf "$LOCK_DIR"; fi
}
trap cleanup EXIT

# make_tmp_dir VAR: create a temp dir, store its path in VAR, remove it on exit
make_tmp_dir() {
  local d
  d=$(mktemp -d) || return 1
  TMP_DIRS+=("$d")
  printf -v "$1" '%s' "$d"
}

# Run a command, or only report it in a dry run
run() {
  if [[ $DRY_RUN -eq 1 ]]; then
    would "$*"
    return 0
  fi
  "$@"
}

# Run a command as the real (non-root) user, with their HOME
as_user() {
  if [[ "$EUID" -eq 0 ]]; then
    sudo -u "$REAL_USER" -H "$@"
  else
    "$@"
  fi
}

# -----------------------------------------------------------------------------
# Lock: only one copy at a time (a lock left by a killed run is taken over)
# -----------------------------------------------------------------------------
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  OLD_PID=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
  if [[ -n "$OLD_PID" ]] && kill -0 "$OLD_PID" 2>/dev/null; then
    echo "Another copy of this script is already running (PID $OLD_PID)."
    exit 1
  fi
  rm -rf "$LOCK_DIR"
  mkdir "$LOCK_DIR" || {
    echo "Could not create the lock $LOCK_DIR"
    exit 1
  }
fi
LOCK_HELD=1
echo $$ >"$LOCK_DIR/pid"

# -----------------------------------------------------------------------------
# System detection
# -----------------------------------------------------------------------------
DISTRO="unknown"
DISTRO_LIKE=""
OS_VERSION=""
if [[ -f /etc/os-release ]]; then
  # shellcheck disable=SC1091
  source /etc/os-release
  DISTRO="${ID:-unknown}"
  DISTRO_LIKE="${ID_LIKE:-}"
  OS_VERSION="${VERSION_ID%%.*}"
fi

IS_EL=0
case "$DISTRO" in
  rhel | centos | rocky | almalinux) IS_EL=1 ;;
esac
IS_CACHYOS=0
[[ "$DISTRO" == "cachyos" ]] && IS_CACHYOS=1

# The user's login shell (CachyOS defaults to fish), so aliases go where they're loaded
USER_SHELL=$(basename "$(getent passwd "$REAL_USER" | cut -d: -f7)")

DE="generic"
if pgrep -x plasmashell >/dev/null || pgrep -x kwin_wayland >/dev/null || pgrep -x kwin_x11 >/dev/null; then
  DE="kde"
elif pgrep -x gnome-shell >/dev/null; then
  DE="gnome"
elif pgrep -f cosmic-comp >/dev/null || pgrep -f cosmic-session >/dev/null; then
  DE="cosmic"
else
  COMBINED="${XDG_CURRENT_DESKTOP:-} ${DESKTOP_SESSION:-}"
  COMBINED="${COMBINED,,}"
  case "$COMBINED" in
    *kde* | *plasma*) DE="kde" ;;
    *gnome*) DE="gnome" ;;
    *cosmic*) DE="cosmic" ;;
  esac
fi

if command -v dnf5 &>/dev/null; then
  PKG_MGR="dnf5"
elif command -v dnf &>/dev/null; then
  PKG_MGR="dnf"
elif command -v pacman &>/dev/null; then
  PKG_MGR="pacman"
else
  echo "Unsupported system: no dnf, dnf5 or pacman found."
  exit 1
fi

# Atomic systems (Fedora COSMIC Atomic, Silverblue, Kinoite, ...) can't install with dnf
if [[ -e /run/ostree-booted ]]; then
  echo "This is an atomic (rpm-ostree) system, such as Fedora COSMIC Atomic."
  echo "Its base system is read-only, so this script's dnf steps can't work here."
  echo "Use Flatpaks, toolbox/distrobox, or 'rpm-ostree install' instead."
  exit 1
fi

# -----------------------------------------------------------------------------
# Network check
# -----------------------------------------------------------------------------
net_ok() {
  if command -v curl &>/dev/null; then
    curl -fsS --max-time 15 -o /dev/null https://github.com
  else
    getent hosts github.com >/dev/null
  fi
}
if ! net_ok; then
  if [[ $DRY_RUN -eq 1 ]]; then
    warn "No network access to github.com; the dry run may list packages as not found."
  else
    echo "No network access (could not reach github.com). Connect and re-run."
    exit 1
  fi
fi

# -----------------------------------------------------------------------------
# Package helpers
# -----------------------------------------------------------------------------
pkg_install() {
  if [[ $DRY_RUN -eq 1 ]]; then
    would "install $*"
    return 0
  fi
  case "$PKG_MGR" in
    dnf5) dnf5 install -y "$@" ;;
    dnf) dnf install -y "$@" ;;
    pacman) pacman -S --needed --noconfirm "$@" ;;
  esac
}

pkg_remove() {
  if [[ $DRY_RUN -eq 1 ]]; then
    would "remove $*"
    return 0
  fi
  case "$PKG_MGR" in
    dnf5) dnf5 remove -y "$@" ;;
    dnf) dnf remove -y "$@" ;;
    pacman) pacman -Rns --noconfirm "$@" ;;
  esac
}

# rpm: also true when another package provides the name (Fedora's wget2-wget provides wget)
pkg_installed() {
  if [[ "$PKG_MGR" == "pacman" ]]; then
    pacman -Qq "$1" &>/dev/null
  else
    rpm -q --whatprovides "$1" &>/dev/null
  fi
}

# -y lets dnf import a new repo's signing key instead of failing the lookup;
# repoquery --whatprovides finds names that another package provides.
pkg_available() {
  case "$PKG_MGR" in
    dnf5 | dnf)
      "$PKG_MGR" -y -q info "$1" &>/dev/null ||
        [[ -n "$("$PKG_MGR" -y -q repoquery --whatprovides "$1" 2>/dev/null)" ]]
      ;;
    pacman) pacman -Si "$1" &>/dev/null ;;
  esac
}

# Install a list of packages: one fast batch, then one-by-one for anything that failed.
install_packages() {
  local to_install=() pkg
  for pkg in "$@"; do
    if pkg_installed "$pkg"; then
      skip "$pkg already installed"
    elif pkg_available "$pkg"; then
      to_install+=("$pkg")
    elif [[ $DRY_RUN -eq 1 ]]; then
      # Repos this run would add (Brave, Tailscale, EPEL, ...) aren't added in a dry run
      warn "$pkg not found in the repos configured now (it may come from a repo this run would add)"
      to_install+=("$pkg")
    else
      fail "$pkg is not available in the configured repositories"
    fi
  done
  [[ ${#to_install[@]} -eq 0 ]] && return 0

  if pkg_install "${to_install[@]}" >>"$LOG_FILE" 2>&1; then
    [[ $DRY_RUN -eq 1 ]] || ok "Installed: ${to_install[*]}"
    return 0
  fi
  warn "Batch install failed; retrying packages one at a time..."
  for pkg in "${to_install[@]}"; do
    if pkg_install "$pkg" >>"$LOG_FILE" 2>&1; then
      ok "Installed: $pkg"
    else
      fail "Could not install $pkg (see $LOG_FILE)"
    fi
  done
}

# Make sure a command exists, installing its package if needed.
require_cmd() {
  local cmd="$1" pkg="${2:-$1}"
  command -v "$cmd" &>/dev/null && return 0
  if [[ $DRY_RUN -eq 1 ]]; then
    would "install $pkg (needed for this step)"
    return 0
  fi
  info "Installing $pkg (needed for this step)..."
  pkg_install "$pkg" >>"$LOG_FILE" 2>&1 && command -v "$cmd" &>/dev/null
}

# Set key=value inside the [main] section of an INI file, keeping everything else.
set_ini_main_key() {
  local file="$1" key="$2" value="$3"
  if [[ $DRY_RUN -eq 1 ]]; then
    would "set $key=$value in $file"
    return 0
  fi
  [[ -f "$file" ]] || printf '[main]\n' >"$file"
  grep -q '^\[main\]' "$file" || sed -i '1i [main]' "$file"
  if awk -v k="$key" '
      /^\[/ { in_main = ($0 == "[main]") }
      in_main && $0 ~ "^[[:space:]]*" k "[[:space:]]*=" { found = 1 }
      END { exit !found }' "$file"; then
    awk -v k="$key" -v v="$value" '
      /^\[/ { in_main = ($0 == "[main]") }
      in_main && $0 ~ "^[[:space:]]*" k "[[:space:]]*=" { print k "=" v; next }
      { print }' "$file" >"$file.tmp" && cat "$file.tmp" >"$file" && rm -f "$file.tmp"
  else
    sed -i "/^\[main\]/a ${key}=${value}" "$file"
  fi
}

# Add a dnf repo from a .repo URL (skipped if the repo file already exists).
add_dnf_repo() {
  local name="$1" repo_url="$2" key_url="${3:-}"
  if [[ -f "/etc/yum.repos.d/${name}.repo" ]]; then
    skip "$name repository already configured"
    return 0
  fi
  if [[ $DRY_RUN -eq 1 ]]; then
    would "add the $name repository ($repo_url)"
    return 0
  fi
  if [[ -n "$key_url" ]] && ! rpm --import "$key_url" >>"$LOG_FILE" 2>&1; then
    fail "Could not import the signing key for $name"
    return 1
  fi
  local added=1
  if [[ "$PKG_MGR" == "dnf5" ]]; then
    dnf5 config-manager addrepo --from-repofile="$repo_url" >>"$LOG_FILE" 2>&1 && added=0
  else
    dnf config-manager --add-repo "$repo_url" >>"$LOG_FILE" 2>&1 && added=0
  fi
  if [[ $added -eq 0 ]]; then ok "Added $name repository"; else fail "Could not add $name repository"; fi
  return $added
}

# Install a release package from a URL unless the named package is already installed
# (used for epel-release and rpmfusion-free-release on RHEL-family systems).
install_release_rpm() {
  local name="$1" url="$2"
  if pkg_installed "$name"; then
    skip "$name already installed"
  elif pkg_install "$url" >>"$LOG_FILE" 2>&1; then
    [[ $DRY_RUN -eq 1 ]] || ok "Installed $name"
  else
    fail "Could not install $name from $url"
  fi
}

# Enable EPEL and CRB (needed for btop, fastfetch and others) and RPM Fusion Free (VLC)
enable_el_repos() {
  info "Enabling EPEL, CRB and RPM Fusion Free for ${DISTRO^^} ${OS_VERSION}..."
  if [[ "$DISTRO" == "rhel" ]]; then
    install_release_rpm epel-release \
      "https://dl.fedoraproject.org/pub/epel/epel-release-latest-${OS_VERSION}.noarch.rpm"
    if run subscription-manager repos --enable "codeready-builder-for-rhel-${OS_VERSION}-$(uname -m)-rpms" >>"$LOG_FILE" 2>&1; then
      ok "CodeReady Builder enabled"
    else
      fail "Could not enable CodeReady Builder (is the system registered?)"
    fi
  else
    if pkg_installed epel-release; then
      skip "epel-release already installed"
    else
      install_packages epel-release
    fi
    local crb_ok=1
    if [[ $DRY_RUN -eq 1 ]]; then
      would "enable the crb repository"
      crb_ok=0
    elif command -v crb &>/dev/null; then
      crb enable >>"$LOG_FILE" 2>&1 && crb_ok=0
    elif [[ "$PKG_MGR" == "dnf5" ]]; then
      dnf5 config-manager setopt crb.enabled=1 >>"$LOG_FILE" 2>&1 && crb_ok=0
    else
      dnf config-manager --set-enabled crb >>"$LOG_FILE" 2>&1 && crb_ok=0
    fi
    if [[ $crb_ok -eq 0 ]]; then
      [[ $DRY_RUN -eq 1 ]] || ok "CRB repository enabled"
    else
      fail "Could not enable the CRB repository"
    fi
  fi
  install_release_rpm rpmfusion-free-release \
    "https://mirrors.rpmfusion.org/free/el/rpmfusion-free-release-${OS_VERSION}.noarch.rpm"
}

# -----------------------------------------------------------------------------
# COSMIC settings
# -----------------------------------------------------------------------------
# COSMIC keeps each setting as one RON value in ~/.config/cosmic/<ID>/v1/<key> and
# applies changes live. Files are written in place (a renamed-in file isn't noticed),
# and old values are backed up OUTSIDE ~/.config/cosmic, because any extra file in a
# v1 folder is read as a key and can break loading the whole config.
COSMIC_BACKUP_DIR="$REAL_HOME/.config/cosmic-setup-backups/$(date +%Y%m%d-%H%M%S)"

# True if JetBrainsMono Nerd Font is installed (user folder or a system package)
nerd_font_present() {
  [[ -d "$REAL_HOME/.local/share/fonts/JetBrainsMono" ]] && return 0
  command -v fc-list &>/dev/null && grep -qi 'JetBrainsMono Nerd Font' < <(fc-list 2>/dev/null)
}

# cosmic_set ID KEY VALUE
cosmic_set() {
  local id="$1" key="$2" value="$3"
  local dir="$REAL_HOME/.config/cosmic/$id/v1"
  local file="$dir/$key"
  if [[ -f "$file" && "$(cat "$file")" == "$value" ]]; then
    return 0
  fi
  if [[ $DRY_RUN -eq 1 ]]; then
    would "set COSMIC $id $key to: ${value//$'\n'/ }"
    return 0
  fi
  as_user mkdir -p "$dir" || return 1
  if [[ -f "$file" ]]; then
    as_user mkdir -p "$COSMIC_BACKUP_DIR/$id/v1" &&
      as_user cp -a "$file" "$COSMIC_BACKUP_DIR/$id/v1/$key" || return 1
  fi
  printf '%s\n' "$value" | as_user tee "$file" >/dev/null
}

# -----------------------------------------------------------------------------
# Menus: matte black whiptail theme
# -----------------------------------------------------------------------------
export NEWT_COLORS='
root=lightgray,black
roottext=gray,black
window=lightgray,black
border=gray,black
shadow=black,black
title=white,black
textbox=lightgray,black
acttextbox=black,lightgray
label=lightgray,black
helpline=lightgray,black
button=black,lightgray
actbutton=black,white
compactbutton=lightgray,black
checkbox=lightgray,black
actcheckbox=black,lightgray
listbox=lightgray,black
actlistbox=black,lightgray
sellistbox=white,black
actsellistbox=black,white
entry=white,black
disentry=gray,black
emptyscale=,black
fullscale=,gray
'

# Menus are only needed when choices are not given on the command line
NEED_MENU=0
[[ $ASSUME_YES -eq 0 ]] && NEED_MENU=1

if [[ $NEED_MENU -eq 1 ]] && ! command -v whiptail &>/dev/null; then
  if [[ $DRY_RUN -eq 1 ]]; then
    echo "whiptail is not installed, so the menus can't be shown in a dry run."
    echo "Re-run with --yes (and optionally --only STEPS) to preview the default choices."
    exit 1
  fi
  info "Installing whiptail for the menu..."
  if [[ "$PKG_MGR" == "pacman" ]]; then
    if ! pacman -Syu --needed --noconfirm libnewt >>"$LOG_FILE" 2>&1; then
      echo "pacman -Syu failed (see $LOG_FILE). Fix the update problem first, then re-run."
      exit 1
    fi
  else
    pkg_install newt >>"$LOG_FILE" 2>&1 || true
  fi
  if ! command -v whiptail &>/dev/null; then
    echo "Could not install whiptail (package 'newt' or 'libnewt'). Install it and re-run."
    exit 1
  fi
fi

# Ask yes/no: whiptail normally, "yes" with --yes
confirm() {
  local title="$1" text="$2"
  [[ $ASSUME_YES -eq 1 ]] && return 0
  whiptail --title "$title" --yesno "$text" 20 86 3>&1 1>&2 2>&3
}

# Pick the steps: --only, else defaults with --yes, else the menu
DESKTOP_DEFAULT="OFF"
[[ "$DE" == "kde" || "$DE" == "cosmic" ]] && DESKTOP_DEFAULT="ON"

if [[ -n "$ONLY" ]]; then
  CHOICES=" ${ONLY_LIST[*]} "
elif [[ $ASSUME_YES -eq 1 ]]; then
  CHOICES=" PREREQS CORE DEBLOAT FLATPAKS GITHUB TERM "
  [[ "$DESKTOP_DEFAULT" == "ON" ]] && CHOICES+="DESKTOP "
else
  MENU_OUT=$(whiptail --title "Linux Workstation Bootstrap" \
    --backtitle "Distro: ${DISTRO^^} ${OS_VERSION} | Desktop: ${DE^^} | User: $REAL_USER | Packages: $PKG_MGR" \
    --checklist "Choose what to set up (space toggles, enter confirms):" 20 86 7 \
    "PREREQS" "Prerequisites, DNF tuning and third-party repositories" ON \
    "CORE" "Core apps (Brave, Firefox, Zed, Podman, btop, VLC, ...)" ON \
    "DEBLOAT" "Remove preinstalled apps you don't use (asks first)" ON \
    "FLATPAKS" "Flatpaks (LM Studio, Collabora Office, Warehouse, Eloquent, ...)" ON \
    "GITHUB" "Install scripts from linux-environment-automation" ON \
    "TERM" "Shell aliases; Alacritty, COSMIC Terminal and Konsole themes" ON \
    "DESKTOP" "Wallpaper (KDE or COSMIC); COSMIC dark mode" "$DESKTOP_DEFAULT" \
    3>&1 1>&2 2>&3) || MENU_OUT=""
  CHOICES=" ${MENU_OUT//\"/} "
fi

if [[ -z "${CHOICES// /}" ]]; then
  log "Nothing selected. Exiting."
  exit 0
fi

selected() { [[ "$CHOICES" == *" $1 "* ]]; }

[[ $DRY_RUN -eq 1 ]] && log "--- DRY RUN: nothing will be changed ---"
log "--- Starting setup on $DISTRO ($PKG_MGR, $DE) for $REAL_USER: ${CHOICES# } ---"

if [[ "$PKG_MGR" == "pacman" ]] && { selected PREREQS || selected CORE || selected FLATPAKS; }; then
  # Installing against a stale package database risks a partial upgrade on Arch,
  # so a failed upgrade stops the script.
  if [[ $DRY_RUN -eq 1 ]]; then
    would "sync and upgrade everything first (pacman -Syu)"
  else
    info "Syncing package databases and upgrading first (pacman -Syu)..."
    if ! pacman -Syu --noconfirm >>"$LOG_FILE" 2>&1; then
      log "[✘] pacman -Syu failed (see $LOG_FILE). Fix the update problem first, then re-run."
      exit 1
    fi
  fi
fi

# -----------------------------------------------------------------------------
# 1. Prerequisites & repositories
# -----------------------------------------------------------------------------
if selected PREREQS; then
  info "Installing prerequisites..."
  if [[ "$PKG_MGR" == "pacman" ]]; then
    # pacman-contrib provides paccache, which the update-arch.sh cache cleanup uses
    install_packages curl flatpak go git wget unzip fontconfig pacman-contrib
  else
    install_packages curl flatpak golang git wget unzip fontconfig
  fi

  if [[ "$PKG_MGR" != "pacman" ]]; then
    # Tune dnf.conf without wiping existing settings
    run cp -a /etc/dnf/dnf.conf "/etc/dnf/dnf.conf.bak-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
    set_ini_main_key /etc/dnf/dnf.conf gpgcheck 1
    set_ini_main_key /etc/dnf/dnf.conf installonly_limit 3
    set_ini_main_key /etc/dnf/dnf.conf clean_requirements_on_remove True
    set_ini_main_key /etc/dnf/dnf.conf max_parallel_downloads 10
    [[ $DRY_RUN -eq 1 ]] || ok "Tuned /etc/dnf/dnf.conf (backup saved next to it)"

    # config-manager comes from these plugin packages
    if [[ "$PKG_MGR" == "dnf5" ]]; then install_packages dnf5-plugins; else install_packages dnf-plugins-core; fi

    [[ $IS_EL -eq 1 ]] && enable_el_repos

    case "$DISTRO" in
      centos | rocky | almalinux) TS_REPO="https://pkgs.tailscale.com/stable/centos/${OS_VERSION}/tailscale.repo" ;;
      rhel) TS_REPO="https://pkgs.tailscale.com/stable/rhel/${OS_VERSION}/tailscale.repo" ;;
      *) TS_REPO="https://pkgs.tailscale.com/stable/fedora/tailscale.repo" ;;
    esac

    add_dnf_repo brave-browser \
      https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo \
      https://brave-browser-rpm-release.s3.brave.com/brave-core.asc
    add_dnf_repo tailscale "$TS_REPO"

    # Load the new repos' metadata (and accept their signing keys) once, up front
    if [[ $DRY_RUN -eq 0 ]]; then
      if "$PKG_MGR" -y makecache >>"$LOG_FILE" 2>&1; then
        ok "Repository metadata refreshed"
      else
        fail "Could not refresh repository metadata (see $LOG_FILE)"
      fi
    fi
  else
    if [[ $IS_CACHYOS -eq 1 ]]; then
      skip "CachyOS: Brave is skipped in CORE below (CachyOS's brave-bin is rebuilt from the AUR, and no AUR packages are used)"
    else
      skip "Arch: Brave is AUR-only, so it is skipped in CORE below (no AUR packages are used)"
    fi
  fi
fi

# -----------------------------------------------------------------------------
# 2. Core toolstack
# -----------------------------------------------------------------------------
if selected CORE; then
  info "Installing core apps..."
  CORE_PKGS=(firefox podman btop vlc nmap fastfetch tailscale alacritty)
  if [[ "$PKG_MGR" != "pacman" ]]; then
    CORE_PKGS=(brave-origin "${CORE_PKGS[@]}")
  else
    # Zed is in Arch's official 'extra' repository (not the AUR)
    CORE_PKGS+=(zed)
  fi
  [[ "$DE" == "kde" ]] && CORE_PKGS+=(dolphin)
  # Alacritty isn't packaged for every RHEL-family release (not in EPEL 10): skip it there
  if [[ $IS_EL -eq 1 && $DRY_RUN -eq 0 ]] && ! pkg_installed alacritty && ! pkg_available alacritty; then
    skip "Alacritty isn't packaged for ${DISTRO^^} ${OS_VERSION} (EPEL/RPM Fusion); skipped"
    KEEP=()
    for pkg in "${CORE_PKGS[@]}"; do [[ "$pkg" == "alacritty" ]] || KEEP+=("$pkg"); done
    CORE_PKGS=("${KEEP[@]}")
  fi
  install_packages "${CORE_PKGS[@]}"

  # Zed on Fedora/RHEL: not in the distro repos, so use Zed's official installer
  # (zed.dev). It installs for your user into ~/.local and needs a Vulkan-capable GPU.
  if [[ "$PKG_MGR" != "pacman" ]]; then
    if [[ -x "$REAL_HOME/.local/bin/zed" ]]; then
      skip "Zed already installed"
    elif [[ $DRY_RUN -eq 1 ]]; then
      would "install Zed for $REAL_USER with the official installer from zed.dev"
    elif as_user bash -c 'set -e; t=$(mktemp); trap "rm -f \"$t\"" EXIT
        curl -fsSL -o "$t" https://zed.dev/install.sh; sh "$t"' >>"$LOG_FILE" 2>&1; then
      ok "Zed installed from zed.dev (in ~/.local/bin)"
    else
      fail "Could not install Zed from zed.dev (see $LOG_FILE)"
    fi
  fi

  if pkg_installed tailscale || [[ $DRY_RUN -eq 1 ]]; then
    run systemctl enable --now tailscaled >>"$LOG_FILE" 2>&1 &&
      { [[ $DRY_RUN -eq 1 ]] || ok "tailscaled enabled (run 'sudo tailscale up' to log in)"; }
  fi
fi

# -----------------------------------------------------------------------------
# 3. Debloat
# -----------------------------------------------------------------------------
if selected DEBLOAT; then
  info "Checking for unused apps for ${DE^^} on $DISTRO..."
  BLOAT=(thunderbird libreoffice-core libreoffice-writer libreoffice-calc libreoffice-impress)
  case "$DE" in
    kde) BLOAT+=(akonadi kmail kontact korganizer kaddressbook akregator pim-data-exporter kfind kleopatra kmouth ktnef
      dragon dragonplayer elisa-player kamoso kmahjongg kmines kpat krdc krfb mediawriter kdepim-addons
      kmail-account-wizard neochat kwrite pim-sieve-editor kdepim-runtime) ;;
    gnome) BLOAT+=(gnome-tour epiphany gnome-weather gnome-clocks gnome-maps totem cheese) ;;
    # cosmic-player: the spin's work-in-progress media player (VLC is installed in CORE)
    cosmic) BLOAT+=(totem evince gnome-calendar cheese cosmic-player) ;;
  esac

  TO_REMOVE=()
  for pkg in "${BLOAT[@]}"; do
    pkg_installed "$pkg" && TO_REMOVE+=("$pkg")
  done

  if [[ ${#TO_REMOVE[@]} -eq 0 ]]; then
    skip "None of the listed apps are installed"
  else
    info "Found ${#TO_REMOVE[@]} packages to remove: ${TO_REMOVE[*]}"
    LIST=$(printf '  %s\n' "${TO_REMOVE[@]}")
    if [[ $DRY_RUN -eq 0 ]] && ! confirm "Remove these apps?" \
      "These ${#TO_REMOVE[@]} packages will be removed, then unused dependencies are cleaned up:\n\n$LIST"; then
      skip "Debloat cancelled; nothing removed"
    else
      if pkg_remove "${TO_REMOVE[@]}" >>"$LOG_FILE" 2>&1; then
        [[ $DRY_RUN -eq 1 ]] || ok "Removed ${#TO_REMOVE[@]} packages"
      else
        warn "Batch removal failed; removing packages one at a time..."
        for pkg in "${TO_REMOVE[@]}"; do
          # A package may already be gone as a dependency of an earlier one
          pkg_installed "$pkg" || continue
          if pkg_remove "$pkg" >>"$LOG_FILE" 2>&1; then
            ok "Removed: $pkg"
          else
            fail "Could not remove $pkg (see $LOG_FILE)"
          fi
        done
      fi

      case "$PKG_MGR" in
        dnf5) run dnf5 autoremove -y >>"$LOG_FILE" 2>&1 || true ;;
        dnf) run dnf autoremove -y >>"$LOG_FILE" 2>&1 || true ;;
        pacman)
          ORPHANS=$(pacman -Qdtq 2>/dev/null || true)
          # shellcheck disable=SC2086
          [[ -n "$ORPHANS" ]] && run pacman -Rns --noconfirm $ORPHANS >>"$LOG_FILE" 2>&1 || true
          ;;
      esac
    fi
  fi
fi

# -----------------------------------------------------------------------------
# 4. Flatpaks & Trayscale
# -----------------------------------------------------------------------------
if selected FLATPAKS; then
  info "Installing Flatpaks..."
  if require_cmd flatpak; then
    run flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo >>"$LOG_FILE" 2>&1 || true

    FLATPAK_NAMES=("LM Studio" "Podman Desktop" "Zenmap" "Trayscale"
      "Eloquent" "Switcheroo" "Warehouse" "Collabora Office")
    FLATPAK_IDS=(ai.lmstudio.lm-studio io.podman_desktop.PodmanDesktop org.nmap.Zenmap dev.deedles.Trayscale
      re.sonny.Eloquent io.gitlab.adhami3310.Converter io.github.flattool.Warehouse com.collaboraoffice.Office)
    for i in "${!FLATPAK_IDS[@]}"; do
      name="${FLATPAK_NAMES[$i]}" id="${FLATPAK_IDS[$i]}"
      if command -v flatpak &>/dev/null && flatpak info --system "$id" &>/dev/null; then
        skip "$name already installed"
      elif [[ $DRY_RUN -eq 1 ]]; then
        would "install Flatpak $name ($id) from Flathub"
      elif flatpak install -y --noninteractive flathub "$id" >>"$LOG_FILE" 2>&1; then
        ok "$name installed"
      elif [[ "$id" == "dev.deedles.Trayscale" ]] && command -v go &>/dev/null; then
        warn "Trayscale Flatpak failed; building it with Go instead..."
        if as_user go install deedles.dev/trayscale/cmd/trayscale@latest >>"$LOG_FILE" 2>&1 &&
          install -m 755 "$REAL_HOME/go/bin/trayscale" "$INSTALL_DIR/trayscale"; then
          ok "Trayscale built and installed to $INSTALL_DIR"
        else
          fail "Could not install Trayscale"
        fi
      else
        fail "Could not install Flatpak: $name"
      fi
    done
  else
    fail "Flatpak is not available; skipped Flatpaks"
  fi
fi

# -----------------------------------------------------------------------------
# 5. Scripts from linux-environment-automation
# -----------------------------------------------------------------------------
if selected GITHUB; then
  info "Fetching scripts from linux-environment-automation..."
  if [[ $DRY_RUN -eq 1 ]] && ! command -v git &>/dev/null; then
    would "install git, then offer the update command and tool scripts"
  elif require_cmd git && make_tmp_dir REPO_TMP &&
    git clone -q --depth 1 "$REPO_URL" "$REPO_TMP" >>"$LOG_FILE" 2>&1; then

    # 5a. The 'update' command: pick the update script, preselecting the one for this distro
    case "$DISTRO $DISTRO_LIKE" in
      *fedora* | *rhel* | *centos*) SUGGESTED="update-fedora.sh" ;;
      *arch*) SUGGESTED="update-arch.sh" ;;
      *ubuntu*) SUGGESTED="update-ubuntu.sh" ;;
      *linuxmint* | *debian*) SUGGESTED="update-mint.sh" ;;
      *) SUGGESTED="" ;;
    esac
    if [[ $ASSUME_YES -eq 1 ]]; then
      SEL="${SUGGESTED:-SKIP}"
      [[ -f "$REPO_TMP/updates/$SEL" ]] || SEL="SKIP"
    else
      UPDATE_ITEMS=()
      for f in "$REPO_TMP"/updates/update-*.sh; do
        [[ -f "$f" ]] || continue
        base=$(basename "$f")
        state="OFF"
        [[ "$base" == "$SUGGESTED" ]] && state="ON"
        UPDATE_ITEMS+=("$base" "$(sed -n '2s/^#[[:space:]]*//p' "$f" | cut -c1-50)" "$state")
      done
      UPDATE_ITEMS+=("SKIP" "Don't install an update command" "OFF")
      SEL=$(whiptail --title "The 'update' command" \
        --radiolist "Install which script as '$INSTALL_DIR/update'?" 16 86 6 \
        "${UPDATE_ITEMS[@]}" 3>&1 1>&2 2>&3) || SEL="SKIP"
    fi
    if [[ -n "$SEL" && "$SEL" != "SKIP" ]]; then
      run install -m 755 "$REPO_TMP/updates/$SEL" "$INSTALL_DIR/update" &&
        { [[ $DRY_RUN -eq 1 ]] || ok "Installed $SEL as $INSTALL_DIR/update"; }
      for old in /usr/local/sbin/update /usr/sbin/update; do
        # On Fedora 42+ and Arch, sbin is a link to bin, so this can be the file just installed
        [[ -e "$old" && ! "$old" -ef "$INSTALL_DIR/update" ]] && warn "An older '$old' also exists and may run instead of the new one. Remove it with: sudo rm $old"
      done
    fi

    # 5b. Tool scripts from utils/, maintenance/ and security/ (including its subfolders),
    #     installed without the .sh/.py extension. Nothing is preselected, so --yes installs none.
    if [[ $ASSUME_YES -eq 1 ]]; then
      skip "Tool scripts: none selected (run without --yes to choose)"
    else
      TOOL_ITEMS=()
      for f in "$REPO_TMP"/utils/*.sh "$REPO_TMP"/utils/*.py \
        "$REPO_TMP"/maintenance/*.sh \
        "$REPO_TMP"/security/*/*.sh "$REPO_TMP"/security/*/*.py; do
        [[ -f "$f" ]] || continue
        rel="${f#"$REPO_TMP"/}"
        TOOL_ITEMS+=("$rel" "$(sed -n '2s/^#[[:space:]]*//p' "$f" | cut -c1-45)" "OFF")
      done
      if [[ ${#TOOL_ITEMS[@]} -gt 0 ]]; then
        TOOLS=$(whiptail --title "Tool scripts" \
          --checklist "Install which tools into $INSTALL_DIR? (installed without the extension)" 20 96 10 \
          "${TOOL_ITEMS[@]}" 3>&1 1>&2 2>&3) || TOOLS=""
        for rel in $TOOLS; do
          rel="${rel//\"/}"
          name=$(basename "$rel")
          name="${name%.*}"
          if run install -m 755 "$REPO_TMP/$rel" "$INSTALL_DIR/$name"; then
            [[ $DRY_RUN -eq 1 ]] || ok "Installed $rel as $INSTALL_DIR/$name"
          else
            fail "Could not install $rel"
          fi
        done
      fi
    fi
  else
    fail "Could not download linux-environment-automation (need git and network access)"
  fi
fi

# -----------------------------------------------------------------------------
# 6. Shell aliases & terminal themes
# -----------------------------------------------------------------------------
if selected TERM; then
  info "Setting up shell aliases and terminal themes..."
  BASHRC="$REAL_HOME/.bashrc"

  if [[ $DRY_RUN -eq 1 ]]; then
    would "write ~/.bashrc.d/workstation-aliases.sh for $REAL_USER"
    grep -qs 'bashrc\.d' "$BASHRC" || would "add a ~/.bashrc.d loader to ~/.bashrc (with a backup)"
    command -v fish &>/dev/null && would "write ~/.config/fish/conf.d/workstation-aliases.fish"
    [[ "$USER_SHELL" == "zsh" ]] && would "write ~/.zshrc.d/workstation-aliases.zsh and load it from ~/.zshrc"
    { [[ "$DE" == "kde" ]] || command -v konsole &>/dev/null; } && would "apply the PureWhiteOnBlack Konsole scheme to every profile"
    if [[ "$PKG_MGR" == "pacman" ]]; then
      install_packages ttf-jetbrains-mono-nerd
    elif ! nerd_font_present; then
      would "download JetBrainsMono Nerd Font $NERD_FONTS_VERSION (checksum verified)"
    fi
    would "write ~/.config/alacritty/alacritty.toml (existing one backed up)"
    if command -v cosmic-term &>/dev/null; then
      would "set COSMIC Terminal to JetBrainsMono Nerd Font and the dark theme"
    fi
  else
    # Aliases go in ~/.bashrc.d so the existing ~/.bashrc is kept, not replaced
    as_user mkdir -p "$REAL_HOME/.bashrc.d"
    cat >"$REAL_HOME/.bashrc.d/workstation-aliases.sh" <<'EOF'
# Added by linux-environment-automation provisioning/setup.sh
if [ -x /usr/bin/dircolors ]; then
  test -r ~/.dircolors && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
  alias ls='ls --color=auto'
  alias grep='grep --color=auto'
fi

alias ll='ls -alF'
alias la='ls -A'
alias l='ls -CF'
alias c='clear'
alias u='sudo update'
alias g='ssh -T git@github.com'
alias s='sudo shutdown now'
export PS1="\u@\h:\w\$ "
EOF
    chown "$REAL_USER:$REAL_GROUP" "$REAL_HOME/.bashrc.d/workstation-aliases.sh"

    # Fedora's default .bashrc already loads ~/.bashrc.d; add the loader once if it doesn't
    if ! grep -qs 'bashrc\.d' "$BASHRC"; then
      [[ -f "$BASHRC" ]] && cp -a "$BASHRC" "$BASHRC.bak-$(date +%Y%m%d-%H%M%S)"
      cat >>"$BASHRC" <<'EOF'

# Load extra shell config from ~/.bashrc.d (added by setup.sh)
if [ -d ~/.bashrc.d ]; then
  for rc in ~/.bashrc.d/*; do [ -f "$rc" ] && . "$rc"; done
  unset rc
fi
EOF
      chown "$REAL_USER:$REAL_GROUP" "$BASHRC"
      ok "Added a ~/.bashrc.d loader to ~/.bashrc (backup saved next to it)"
    fi
    ok "Aliases installed to ~/.bashrc.d/workstation-aliases.sh"

    # fish (CachyOS's default shell): conf.d files load automatically. Only the
    # shortcuts are added; CachyOS's own fish config already sets ls/ll/la (with eza)
    # and the prompt, and loads after conf.d, so those would be overridden anyway.
    if command -v fish &>/dev/null; then
      as_user mkdir -p "$REAL_HOME/.config/fish/conf.d"
      cat >"$REAL_HOME/.config/fish/conf.d/workstation-aliases.fish" <<'EOF'
# Added by linux-environment-automation provisioning/setup.sh
alias c='clear'
alias u='sudo update'
alias g='ssh -T git@github.com'
alias s='sudo shutdown now'
EOF
      chown "$REAL_USER:$REAL_GROUP" "$REAL_HOME/.config/fish/conf.d/workstation-aliases.fish"
      ok "fish aliases installed to ~/.config/fish/conf.d/workstation-aliases.fish"
    fi

    # zsh (if it's your login shell): same shortcuts, loaded from ~/.zshrc
    if [[ "$USER_SHELL" == "zsh" ]]; then
      ZSHRC="$REAL_HOME/.zshrc"
      as_user mkdir -p "$REAL_HOME/.zshrc.d"
      cat >"$REAL_HOME/.zshrc.d/workstation-aliases.zsh" <<'EOF'
# Added by linux-environment-automation provisioning/setup.sh
alias c='clear'
alias u='sudo update'
alias g='ssh -T git@github.com'
alias s='sudo shutdown now'
EOF
      chown "$REAL_USER:$REAL_GROUP" "$REAL_HOME/.zshrc.d/workstation-aliases.zsh"
      if ! grep -qs 'zshrc\.d' "$ZSHRC"; then
        [[ -f "$ZSHRC" ]] && cp -a "$ZSHRC" "$ZSHRC.bak-$(date +%Y%m%d-%H%M%S)"
        cat >>"$ZSHRC" <<'EOF'

# Load extra shell config from ~/.zshrc.d (added by setup.sh)
for rc in ~/.zshrc.d/*.zsh(N); do . "$rc"; done
unset rc
EOF
        chown "$REAL_USER:$REAL_GROUP" "$ZSHRC"
      fi
      ok "zsh aliases installed to ~/.zshrc.d/workstation-aliases.zsh"
    fi

    # Konsole: white-on-black scheme, applied to every existing profile (or a new default one)
    if [[ "$DE" == "kde" ]] || command -v konsole &>/dev/null; then
      if as_user bash -s >>"$LOG_FILE" 2>&1 <<'EOF'; then
set -e
scheme_dir="$HOME/.local/share/konsole"
mkdir -p "$scheme_dir"
cat >"$scheme_dir/PureWhiteOnBlack.colorscheme" <<'SCHEME'
[General]
Description=Pure White on Black
Opacity=1
[Background]
Color=0,0,0
[Foreground]
Color=255,255,255
SCHEME

shopt -s nullglob
profiles=("$scheme_dir"/*.profile)
if [ ${#profiles[@]} -eq 0 ]; then
  printf '[General]\nName=Default\n\n[Appearance]\nColorScheme=PureWhiteOnBlack\n' >"$scheme_dir/Default.profile"
  kw=$(command -v kwriteconfig6 || command -v kwriteconfig5 || true)
  if [ -n "$kw" ]; then "$kw" --file konsolerc --group "Desktop Entry" --key DefaultProfile Default.profile; fi
else
  for p in "${profiles[@]}"; do
    if grep -q '^ColorScheme=' "$p"; then
      sed -i 's/^ColorScheme=.*/ColorScheme=PureWhiteOnBlack/' "$p"
    elif grep -q '^\[Appearance\]' "$p"; then
      sed -i '/^\[Appearance\]/a ColorScheme=PureWhiteOnBlack' "$p"
    else
      printf '\n[Appearance]\nColorScheme=PureWhiteOnBlack\n' >>"$p"
    fi
  done
fi
EOF
        ok "Konsole theme applied"
      else
        fail "Could not apply the Konsole theme"
      fi
    fi

    # JetBrainsMono Nerd Font: from the official Arch repo on pacman systems (signed,
    # updated with the system); elsewhere downloaded from the pinned Nerd Fonts release
    # with its checksum checked. Then the Alacritty config (existing one backed up).
    SKIP_FONT_DOWNLOAD=0
    if [[ "$PKG_MGR" == "pacman" ]]; then
      install_packages ttf-jetbrains-mono-nerd
      SKIP_FONT_DOWNLOAD=1
    elif nerd_font_present; then
      SKIP_FONT_DOWNLOAD=1
    fi
    if as_user env NF_VERSION="$NERD_FONTS_VERSION" SKIP_FONT_DOWNLOAD="$SKIP_FONT_DOWNLOAD" \
      bash -s >>"$LOG_FILE" 2>&1 <<'EOF'; then
set -e
font_dir="$HOME/.local/share/fonts/JetBrainsMono"
if [ "$SKIP_FONT_DOWNLOAD" != 1 ] && [ ! -d "$font_dir" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  base="https://github.com/ryanoasis/nerd-fonts/releases/download/$NF_VERSION"
  curl -fsSL -o "$tmp/JetBrainsMono.zip" "$base/JetBrainsMono.zip"
  curl -fsSL -o "$tmp/SHA-256.txt" "$base/SHA-256.txt"
  expected=$(awk '$2 == "JetBrainsMono.zip" { print $1 }' "$tmp/SHA-256.txt")
  actual=$(sha256sum "$tmp/JetBrainsMono.zip" | awk '{ print $1 }')
  if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
    echo "JetBrainsMono.zip checksum mismatch (expected '$expected', got '$actual')" >&2
    exit 1
  fi
  mkdir -p "$font_dir"
  unzip -q -o "$tmp/JetBrainsMono.zip" -d "$font_dir"
  fc-cache -f "$font_dir" || true
fi

cfg="$HOME/.config/alacritty/alacritty.toml"
mkdir -p "$(dirname "$cfg")"
[ -f "$cfg" ] && cp -a "$cfg" "$cfg.bak-$(date +%Y%m%d-%H%M%S)"
cat >"$cfg" <<'TOML'
[general]
live_config_reload = true

[window]
padding = { x = 12, y = 12 }
decorations = "Full"
opacity = 1.0
blur = true

[font.normal]
family = "JetBrainsMono Nerd Font"
style = "Regular"

[colors.primary]
background = "#121212"
foreground = "#e0e0e0"
TOML
EOF
      ok "Alacritty font and config applied"
    else
      fail "Could not set up Alacritty (see $LOG_FILE)"
    fi

    # COSMIC Terminal: same Nerd Font (if it was installed above) and always-dark theme
    if command -v cosmic-term &>/dev/null; then
      if nerd_font_present; then
        cosmic_set com.system76.CosmicTerm font_name '"JetBrainsMono Nerd Font"' ||
          fail "Could not set the COSMIC Terminal font"
      fi
      if cosmic_set com.system76.CosmicTerm app_theme 'Dark'; then
        ok "COSMIC Terminal set to JetBrainsMono Nerd Font and the dark theme"
      else
        fail "Could not set the COSMIC Terminal theme"
      fi
    fi
  fi
fi

# -----------------------------------------------------------------------------
# 7. Desktop: wallpaper (KDE Plasma or COSMIC) and COSMIC dark mode
# -----------------------------------------------------------------------------

# Escape a path for a RON string
ron_string() {
  local s="${1//\\/\\\\}"
  printf '"%s"' "${s//\"/\\\"}"
}

# Point COSMIC's background service at one image on every display. Newer COSMIC keeps
# separate Dark/Light background configs, older COSMIC one shared config, so all three
# are written. The entry leaves out newer optional fields so older versions accept it.
cosmic_apply_wallpaper() {
  local path="$1" entry id
  entry="(
    output: \"all\",
    source: Path($(ron_string "$path")),
    filter_by_theme: false,
    rotation_frequency: 3600,
    filter_method: Lanczos,
    scaling_mode: Zoom,
    sampling_method: Alphanumeric,
)"
  for id in com.system76.CosmicBackground com.system76.CosmicBackground.Dark com.system76.CosmicBackground.Light; do
    cosmic_set "$id" same-on-all 'true' || return 1
    cosmic_set "$id" all "$entry" || return 1
  done
}

if selected DESKTOP; then
  if [[ "$DE" != "kde" && "$DE" != "cosmic" ]]; then
    skip "Desktop step skipped: neither KDE Plasma nor COSMIC is running"
  else
    if [[ "$DE" == "cosmic" ]]; then
      if cosmic_set com.system76.CosmicTheme.Mode is_dark 'true'; then
        [[ $DRY_RUN -eq 1 ]] || ok "COSMIC dark mode on"
      else
        fail "Could not turn on COSMIC dark mode"
      fi
    fi

    if [[ $ASSUME_YES -eq 1 ]]; then
      skip "Wallpaper skipped: it needs you to pick one (run without --yes)"
    elif [[ "$DE" == "kde" ]] && ! command -v plasma-apply-wallpaperimage &>/dev/null; then
      fail "plasma-apply-wallpaperimage not found; skipped wallpaper"
    else
      info "Fetching wallpapers..."
      if require_cmd git && command -v git &>/dev/null && make_tmp_dir WALL_TMP &&
        git clone -q --depth 1 "$WALLPAPER_REPO_URL" "$WALL_TMP" >>"$LOG_FILE" 2>&1; then
        WALL_ITEMS=()
        while IFS= read -r f; do
          WALL_ITEMS+=("${f#"$WALL_TMP"/}" "")
        done < <(find "$WALL_TMP" -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) -not -path '*/.git/*' | sort)

        if [[ ${#WALL_ITEMS[@]} -gt 0 ]]; then
          SEL=$(whiptail --title "Wallpaper" --menu "Pick a wallpaper:" 20 80 10 \
            "${WALL_ITEMS[@]}" 3>&1 1>&2 2>&3) || SEL=""
          if [[ -n "$SEL" ]]; then
            DEST_DIR="$REAL_HOME/Pictures/Wallpapers"
            DEST="$DEST_DIR/$(basename "$SEL")"
            if [[ $DRY_RUN -eq 1 ]]; then
              would "save $(basename "$SEL") to $DEST_DIR and set it as the ${DE^^} wallpaper"
            else
              as_user mkdir -p "$DEST_DIR"
              install -m 644 -o "$REAL_USER" -g "$REAL_GROUP" "$WALL_TMP/$SEL" "$DEST"
              if [[ "$DE" == "cosmic" ]]; then
                if cosmic_apply_wallpaper "$DEST"; then
                  ok "COSMIC wallpaper applied on all displays: $(basename "$SEL")"
                else
                  fail "Could not apply the COSMIC wallpaper (it was saved to $DEST)"
                fi
              else
                USER_UID=$(id -u "$REAL_USER")
                if as_user env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$USER_UID/bus" \
                  plasma-apply-wallpaperimage "$DEST" >>"$LOG_FILE" 2>&1; then
                  ok "Wallpaper applied: $(basename "$SEL")"
                else
                  fail "Could not apply the wallpaper (it was saved to $DEST)"
                fi
              fi
            fi
          fi
        else
          skip "No images found in the wallpapers repo"
        fi
      else
        fail "Could not download the wallpapers repo (need git and network access)"
      fi
    fi
  fi
fi

# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------
chmod 644 "$LOG_FILE"
log ""
if [[ ${#FAILURES[@]} -eq 0 ]]; then
  if [[ $DRY_RUN -eq 1 ]]; then log "--- Dry run complete: nothing was changed ---"; else log "--- Setup complete, no errors ---"; fi
else
  log "--- Setup complete with ${#FAILURES[@]} problem(s): ---"
  for f in "${FAILURES[@]}"; do log "  - $f"; done
fi
log "Full log: $LOG_FILE"
if [[ $DRY_RUN -eq 0 ]] && selected TERM; then
  echo -e "\nOpen a new terminal (or run 'source ~/.bashrc') to use the new aliases."
fi
if [[ ${#FAILURES[@]} -eq 0 ]]; then exit 0; else exit 1; fi
