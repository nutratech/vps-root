#!/bin/bash
set -e

echo "Setting up Dendrite..."

# Extract Pre-compiled Binary from Official Docker Image
echo "Extracting pre-compiled binary from official Docker image..."
sudo docker pull ghcr.io/element-hq/dendrite:latest
sudo docker create --name dendrite_temp ghcr.io/element-hq/dendrite:latest
sudo docker cp dendrite_temp:/usr/bin/dendrite /usr/local/bin/dendrite
sudo docker cp dendrite_temp:/usr/bin/create-account /usr/local/bin/dendrite-create-account
sudo docker rm dendrite_temp
sudo chmod +x /usr/local/bin/dendrite /usr/local/bin/dendrite-create-account

# Setup System User & Directories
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

if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='dendrite'" | grep -q 1; then
    echo "Creating PostgreSQL user and database..."
    sudo -u postgres psql -c "CREATE USER dendrite WITH PASSWORD 'ceb51a55627f053f21204392e265091deb07e90cbaea0698';"
    sudo -u postgres psql -c "CREATE DATABASE dendrite OWNER dendrite;"
else
    echo "PostgreSQL user dendrite already exists."
fi

# Generate keys if they don't exist
if [ ! -f /etc/dendrite/matrix_key.pem ]; then
    echo "Generating matrix federation key..."
    sudo /usr/local/bin/dendrite generate-keys --private-key /etc/dendrite/matrix_key.pem
    sudo chown dendrite:dendrite /etc/dendrite/matrix_key.pem
fi

# Start service
echo "Restarting service..."
sudo systemctl daemon-reload
sudo systemctl reset-failed dendrite || true
sudo systemctl enable --now dendrite

echo "Dendrite setup complete! Check status with: sudo systemctl status dendrite"
