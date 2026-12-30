#!/bin/bash
set -euo pipefail

# Installs a Cinny release from our own fork. Usage: update_cinny.sh [TAG]
if [ "$EUID" -ne 0 ]; then
    exec sudo bash "${BASH_SOURCE[0]}" "$@"
fi

FORGE="https://git.nutra.tk"
REPO="wombat-foundation/cinny"

DEST="/var/www/cinny"
STAGING_DIR="${DEST}_staging"
OLD_DIR="${DEST}_old"
LOCK_FILE="/run/cinny-update.lock"
TMP_DIR=""

# Only one update at a time
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    echo "Another Cinny update is running. Exiting."
    exit 1
fi

# Put the current version back if an update stopped halfway through the swap
restore() {
    if [ ! -e "$DEST" ] && [ -d "$OLD_DIR" ]; then
        echo "$DEST is missing. Restoring it..."
        mv "$OLD_DIR" "$DEST"
    fi
}

cleanup() {
    [ -z "$TMP_DIR" ] || rm -rf "$TMP_DIR"
    restore
}
trap cleanup EXIT

# The trap doesn't run after a power cut or SIGKILL, so check here as well
restore

# Newest published release, or the version given as an argument
VERSION="${1:-}"
if [ -z "$VERSION" ]; then
    echo "Looking up the latest release of $FORGE/$REPO..."
    if ! VERSION=$(curl -fsS --connect-timeout 10 --max-time 30 \
        "$FORGE/api/v1/repos/$REPO/releases/latest" | jq -er '.tag_name'); then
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
curl -fsSL --connect-timeout 10 --max-time 300 -o "$TMP_DIR/cinny.tar.gz" "$URL"

# Prepare the new version next to the current one
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"
tar -xzf "$TMP_DIR/cinny.tar.gz" --strip-components=1 -C "$STAGING_DIR"
if [ ! -s "$STAGING_DIR/index.html" ]; then
    echo "The release has no index.html. Leaving Cinny as it is."
    exit 1
fi
if [ -f "$DEST/config.json" ]; then
    cp "$DEST/config.json" "$STAGING_DIR/config.json"
fi
echo "$VERSION" >"$STAGING_DIR/.version"
# The web server only needs to read these files
chown -R root:www-data "$STAGING_DIR"
chmod -R a-x,u=rwX,go=rX "$STAGING_DIR"

# Swap it in
rm -rf "$OLD_DIR"
if [ -d "$DEST" ]; then
    mv "$DEST" "$OLD_DIR"
fi
mv "$STAGING_DIR" "$DEST"
rm -rf "$OLD_DIR"
echo "Update complete! Cinny is now at $VERSION."
