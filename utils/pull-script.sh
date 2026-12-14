#!/usr/bin/env bash
# Description: Interactively pulls a script from the remote GitHub repository (folders and scripts are listed live from the repo), then makes it executable.

set -euo pipefail

# Configuration (override with environment variables)
REPO_OWNER="${REPO_OWNER:-77777kaz77777}"
REPO_NAME="${REPO_NAME:-linux-environment-automation}"
BRANCH="${BRANCH:-main}"
DEST_DIR="${DEST_DIR:-.}"

API_URL="https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}/git/trees/${BRANCH}?recursive=1"
RAW_BASE="https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/${BRANCH}"

usage() {
  echo "Usage: $(basename "$0") [folder/script.sh]"
  echo "  No argument: pick a folder and script from menus."
  echo "  With a path: download that file directly, e.g. utils/manage-vpn.sh"
  echo "  Env: REPO_OWNER, REPO_NAME, BRANCH, DEST_DIR (default: current dir)"
}

download() {
  local path="$1"
  local name
  name="$(basename "$path")"
  mkdir -p "$DEST_DIR"
  echo "Fetching ${path}..."
  if curl -fsSL "${RAW_BASE}/${path}" -o "${DEST_DIR}/${name}"; then
    chmod +x "${DEST_DIR}/${name}"
    echo "Saved ${DEST_DIR}/${name} and made it executable."
  else
    echo "Error: failed to download ${path}. Check the path and branch." >&2
    exit 1
  fi
}

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
  "") ;;
  *)
    download "$1"
    exit 0
    ;;
esac

command -v curl >/dev/null || {
  echo "Error: curl is required." >&2
  exit 1
}

# List every .sh/.py file in the repo, skipping hidden folders like .github
echo "Listing scripts in ${REPO_OWNER}/${REPO_NAME} (${BRANCH})..."
if ! tree_json="$(curl -fsSL "$API_URL")"; then
  echo "Error: could not reach the GitHub API (rate limit or network)." >&2
  echo "Tip: pass a path directly, e.g. $(basename "$0") utils/manage-vpn.sh" >&2
  exit 1
fi

mapfile -t SCRIPTS < <(
  grep -oE '"path": ?"[^"]+\.(sh|py)"' <<<"$tree_json" |
    sed -E 's/"path": ?"([^"]+)"/\1/' |
    grep -v '^\.' | grep '/' | sort
)

if [[ ${#SCRIPTS[@]} -eq 0 ]]; then
  echo "Error: no scripts found in the repository." >&2
  exit 1
fi

mapfile -t FOLDERS < <(printf '%s\n' "${SCRIPTS[@]}" | xargs -n1 dirname | sort -u)

PS3="Folder number: "
echo "Select a folder:"
select FOLDER in "${FOLDERS[@]}"; do
  [[ -n "${FOLDER:-}" ]] && break
  echo "Invalid selection. Please choose a valid number."
done

CHOICES=()
for s in "${SCRIPTS[@]}"; do
  [[ "$(dirname "$s")" == "$FOLDER" ]] && CHOICES+=("$(basename "$s")")
done

PS3="Script number: "
echo "Select a script from ${FOLDER}:"
select SCRIPT in "${CHOICES[@]}"; do
  [[ -n "${SCRIPT:-}" ]] && break
  echo "Invalid selection. Please choose a valid number."
done

download "${FOLDER}/${SCRIPT}"
