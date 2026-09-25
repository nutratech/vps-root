#!/bin/bash
set -e

# Default fallback version if auto-detection fails
FALLBACK_VERSION="v4.10.2"
REPO="cinnyapp/cinny"

# Try to get the latest version from GitHub API
echo "Fetching latest version tag from GitHub ($REPO)..."
LATEST_TAG=$(curl -s "https://api.github.com/repos/$REPO/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')

if [ -n "$LATEST_TAG" ]; then
    VERSION="$LATEST_TAG"
    echo "Detected latest version: $VERSION"
else
    echo "Failed to fetch latest version (likely API rate limit or network issue)."
    # If user provided an argument, use it; otherwise use fallback
    if [ -n "$1" ]; then
        VERSION="$1"
        echo "Using provided version: $VERSION"
    else
        VERSION="$FALLBACK_VERSION"
        echo "Using fallback default version: $VERSION"
    fi
fi

# Override if argument is provided explicitly
if [ -n "$1" ]; then
    VERSION="$1"
fi

DEST="/var/www/cinny"
BACKUP_ROOT="/var/www/cinny_backups"

# Always prune old backups, even when no update is needed.
prune_backups() {
    sudo mkdir -p "$BACKUP_ROOT"
    mapfile -t backups < <(sudo find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -n)
    if ((${#backups[@]} > 1)); then
        for backup in "${backups[@]:0:${#backups[@]}-1}"; do
            sudo rm -rf -- "${BACKUP_ROOT:?}/$backup"
        done
    fi
}

prune_backups

if [ -f "$DEST/.version" ]; then
    CURRENT_VERSION=$(cat "$DEST/.version")
    if [ "$CURRENT_VERSION" == "$VERSION" ]; then
        echo "Cinny is already up-to-date ($VERSION). Exiting."
        exit 0
    fi
fi

URL="https://github.com/$REPO/releases/download/$VERSION/cinny-$VERSION.tar.gz"
TMP_DIR=$(mktemp -d)
BACKUP_DIR="/var/www/cinny_backups/$(date +%s)"

echo "Updating Cinny to $VERSION..."
echo "Download URL: $URL"

# Download
echo "Downloading..."
curl -L -o "$TMP_DIR/cinny.tar.gz" "$URL"

# Verify download
if [ ! -s "$TMP_DIR/cinny.tar.gz" ]; then
    echo "Download failed or file is empty."
    echo "URL tried: $URL"
    rm -rf "$TMP_DIR"
    exit 1
fi

# Extract to a staging directory
STAGING_DIR="${DEST}_staging"
echo "Extracting to staging directory ($STAGING_DIR)..."
sudo rm -rf "$STAGING_DIR"
sudo mkdir -p "$STAGING_DIR"
sudo tar -xzf "$TMP_DIR/cinny.tar.gz" --strip-components=1 -C "$STAGING_DIR"

# Copy config from current installation if it exists
if [ -d "$DEST" ] && [ -f "$DEST/config.json" ]; then
    echo "Copying config.json from current installation..."
    sudo cp "$DEST/config.json" "$STAGING_DIR/config.json"
fi

# Set permissions on staging
echo "Setting permissions..."
sudo chown -R www-data:www-data "$STAGING_DIR"
sudo chmod -R 755 "$STAGING_DIR"

# Atomically swap and backup
echo "Backing up existing installation and swapping in new version..."
sudo mkdir -p /var/www/cinny_backups
if [ -d "$DEST" ]; then
    sudo mv "$DEST" "$BACKUP_DIR"
fi
sudo mv "$STAGING_DIR" "$DEST"

# Write version file
echo "$VERSION" | sudo tee "$DEST/.version" >/dev/null

# Cleanup
rm -rf "$TMP_DIR"

echo "Update complete! Cinny is now at $VERSION."
