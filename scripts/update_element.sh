#!/bin/bash
set -e

# Default fallback version if auto-detection fails
FALLBACK_VERSION="v1.12.9"
REPO_OWNER="element-hq"

# Try to get the latest version from GitHub API
echo "Fetching latest version tag from GitHub ($REPO_OWNER)..."
LATEST_TAG=$(curl -s "https://api.github.com/repos/$REPO_OWNER/element-web/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')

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

# Override if argument is provided explicitly (even if fetch succeeded, maybe user wants specific version)
if [ -n "$1" ]; then
    VERSION="$1"
fi

DEST="/var/www/element"

if [ -f "$DEST/.version" ]; then
    CURRENT_VERSION=$(cat "$DEST/.version")
    if [ "$CURRENT_VERSION" == "$VERSION" ]; then
        echo "Element Web is already up-to-date ($VERSION). Exiting."
        exit 0
    fi
fi

URL="https://github.com/$REPO_OWNER/element-web/releases/download/$VERSION/element-$VERSION.tar.gz"
TMP_DIR=$(mktemp -d)
BACKUP_DIR="/var/www/element_backups/$(date +%s)"

echo "Updating Element Web to $VERSION..."
echo "Download URL: $URL"

# Download
echo "Downloading..."
curl -L -o "$TMP_DIR/element.tar.gz" "$URL"

# Verify download
if [ ! -s "$TMP_DIR/element.tar.gz" ]; then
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
sudo tar -xzf "$TMP_DIR/element.tar.gz" --strip-components=1 -C "$STAGING_DIR"

# Copy all config files from current installation if it exists
if [ -d "$DEST" ]; then
    echo "Copying config files (config*.json) from current installation..."
    sudo find "$DEST" -maxdepth 1 -name "config*.json" -exec cp {} "$STAGING_DIR/" \;
fi

# Set permissions on staging
echo "Setting permissions..."
sudo chown -R www-data:www-data "$STAGING_DIR"
sudo chmod -R 755 "$STAGING_DIR"

# Atomically swap and backup
echo "Backing up existing installation and swapping in new version..."
sudo mkdir -p /var/www/element_backups
if [ -d "$DEST" ]; then
    sudo mv "$DEST" "$BACKUP_DIR"
fi
sudo mv "$STAGING_DIR" "$DEST"

# Keep only the 1 most recent backup
echo "Cleaning up old backups (keeping 1)..."
sudo bash -c "ls -1dt /var/www/element_backups/* 2>/dev/null | tail -n +2 | xargs -d '\n' rm -rf" || true

# Write version file
echo "$VERSION" | sudo tee "$DEST/.version" >/dev/null

# Cleanup
rm -rf "$TMP_DIR"

echo "Update complete! Element Web is now at $VERSION."
