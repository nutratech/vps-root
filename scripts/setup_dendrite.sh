#!/bin/bash
set -e

echo "Setting up Dendrite..."

# Binaries are already installed in /usr/local/bin

if ! id "dendrite" &>/dev/null; then
    echo "Creating dendrite user..."
    sudo useradd --system --user-group --home-dir /var/lib/dendrite --shell /usr/sbin/nologin dendrite
fi

sudo install -d -o dendrite -g dendrite -m 755 /var/lib/dendrite
sudo install -d -o dendrite -g dendrite -m 755 /var/lib/dendrite/jetstream
sudo install -d -o dendrite -g dendrite -m 755 /var/lib/dendrite/media
sudo install -d -o dendrite -g dendrite -m 755 /var/lib/dendrite/search

# Note: Ensure postgres is running and the user can sudo -u postgres psql
echo "Checking PostgreSQL..."
if ! id "postgres" &>/dev/null; then
    echo "PostgreSQL is not installed. Installing it now..."
    sudo apt-get update
    sudo apt-get install -y postgresql postgresql-contrib
    sudo systemctl enable --now postgresql
fi

if [ -z "$DENDRITE_DB_PASSWORD" ]; then
    echo "ERROR: DENDRITE_DB_PASSWORD environment variable is not set or empty!"
    echo "Please set it before running this script (e.g., export DENDRITE_DB_PASSWORD='...')"
    exit 1
fi

if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='dendrite'" | grep -q 1; then
    echo "Creating PostgreSQL user and database..."
    sudo -u postgres psql -c "CREATE USER dendrite WITH PASSWORD '$DENDRITE_DB_PASSWORD';"
    sudo -u postgres psql -c "CREATE DATABASE dendrite OWNER dendrite;"
else
    echo "PostgreSQL user dendrite already exists."
fi

# Generate keys if they don't exist
if [ ! -f /etc/dendrite/matrix_key.pem ]; then
    echo "Generating matrix federation key..."
    sudo /usr/local/bin/dendrite-generate-keys --private-key /etc/dendrite/matrix_key.pem
    sudo chown dendrite:dendrite /etc/dendrite/matrix_key.pem
fi

# Start service
echo "Restarting service..."
sudo systemctl daemon-reload
sudo systemctl reset-failed dendrite || true
sudo systemctl enable --now dendrite

echo "Dendrite setup complete! Check status with: sudo systemctl status dendrite"
