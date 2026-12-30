#!/bin/bash
set -euo pipefail

# Installs a Cinny release from our own fork. Usage: update_cinny.sh [TAG]
FORGE="https://git.nutra.tk"
REPO="wombat-foundation/cinny"

DEST="/var/www/cinny"
STAGING_DIR="${DEST}_staging"
BACKUP_ROOT="/var/www/cinny_backups"
BACKUP_DIR="$BACKUP_ROOT/$(date +%s)"
TMP_DIR=""

# Only one update at a time. The lock is on this script, so it leaves no file.
exec 9<"${BASH_SOURCE[0]}"
if ! flock -n 9; then
    echo "Another Cinny update is running. Exiting."
    exit 1
fi

cleanup() {
    [ -z "$TMP_DIR" ] || rm -rf "$TMP_DIR"
    # Put the previous version back if we stopped halfway through the swap.
    if [ ! -e "$DEST" ] && [ -d "$BACKUP_DIR" ]; then
        echo "Update failed. Restoring the previous version..."
        sudo mv "$BACKUP_DIR" "$DEST"
    fi
}
trap cleanup EXIT

# Newest published release, or the version given as an argument.
VERSION="${1:-}"
if [ -z "$VERSION" ]; then
    echo "Looking up the latest release of $FORGE/$REPO..."
    if ! VERSION=$(curl -fsS "$FORGE/api/v1/repos/$REPO/releases/latest" | jq -er '.tag_name'); then
        echo "No release found. Leaving Cinny as it is."
        exit 1
    fi
fi
if [[ ! "$VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?$ ]]; then
    echo "Unexpected version: '$VERSION'. Leaving Cinny as it is."
    exit 1
fi

if [ -f "$DEST/.version" ] && [ "$(cat "$DEST/.version")" == "$VERSION" ]; then
    echo "Cinny is already up-to-date ($VERSION). Exiting."
    exit 0
fi

URL="$FORGE/$REPO/releases/download/$VERSION/cinny-$VERSION.tar.gz"
echo "Updating Cinny to $VERSION from $URL..."
TMP_DIR=$(mktemp -d)
curl -fsSL -o "$TMP_DIR/cinny.tar.gz" "$URL"

# Prepare the new version next to the current one
sudo rm -rf "$STAGING_DIR"
sudo mkdir -p "$STAGING_DIR"
sudo tar -xzf "$TMP_DIR/cinny.tar.gz" --strip-components=1 -C "$STAGING_DIR"
if [ ! -s "$STAGING_DIR/index.html" ]; then
    echo "The release has no index.html. Leaving Cinny as it is."
    exit 1
fi
if [ -f "$DEST/config.json" ]; then
    sudo cp "$DEST/config.json" "$STAGING_DIR/config.json"
fi
echo "$VERSION" | sudo tee "$STAGING_DIR/.version" >/dev/null
sudo chown -R www-data:www-data "$STAGING_DIR"
sudo chmod -R 755 "$STAGING_DIR"

# Swap it in, and keep the previous version as a backup
sudo mkdir -p "$BACKUP_ROOT"
if [ -d "$DEST" ]; then
    sudo mv "$DEST" "$BACKUP_DIR"
fi
sudo mv "$STAGING_DIR" "$DEST"
echo "Update complete! Cinny is now at $VERSION."

# Keep only the newest backup, now that the update has worked
mapfile -t backups < <(sudo find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -n)
while ((${#backups[@]} > 1)); do
    sudo rm -rf -- "${BACKUP_ROOT:?}/${backups[0]}"
    backups=("${backups[@]:1}")
done
