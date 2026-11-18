# Sithnapse setup

This documents the one-time setup for the custom Synapse branch running as
`sithnapse` on the nightly VPS. The existing Sith Nginx configuration proxies to
`127.0.0.1:8009`; port 8008 is reserved for Dendrite (`den.nutra.tk`).

## Names and paths

```text
Matrix namespace: sith.nutra.tk
Service:         sithnapse.service
OS user:         sithnapse
Source:          /opt/sithnapse/src
Virtualenv:      /opt/sithnapse/env
Config:          /etc/matrix-synapse/sithnapse/homeserver.yaml
State:           /var/lib/matrix-synapse/sithnapse
Database/user:   sithnapse
```

Do not reuse the existing `dev.nutra.tk` Synapse database, media store, or
signing key. `server_name` is a permanent Matrix identity.

## One-time host setup

Run these commands on the nightly VPS as an administrator. Replace the Git URL,
branch, and database password with the actual values; do not commit the password
or signing key.

```bash
sudo apt update
sudo apt install -y build-essential git python3-dev python3-venv \
  libffi-dev libssl-dev libjpeg-dev libxslt1-dev libpq-dev \
  libicu-dev pkg-config rustc cargo postgresql

sudo useradd --system --home /opt/sithnapse --shell /usr/sbin/nologin sithnapse
sudo install -d -o sithnapse -g sithnapse /opt/sithnapse
sudo install -d -o sithnapse -g sithnapse /var/lib/matrix-synapse/sithnapse

sudo -u sithnapse git clone <YOUR_SYNAPSE_REPO_URL> /opt/sithnapse/src
sudo -u sithnapse git -C /opt/sithnapse/src checkout <YOUR_BRANCH>
sudo -u sithnapse python3 -m venv /opt/sithnapse/env
sudo -u sithnapse /opt/sithnapse/env/bin/pip install --upgrade pip setuptools wheel
sudo -u sithnapse /opt/sithnapse/env/bin/pip install -e '/opt/sithnapse/src[all]'
```

Create the database using a local PostgreSQL administrator account:

```bash
sudo -u postgres psql
```

```sql
CREATE USER sithnapse WITH PASSWORD 'REPLACE_WITH_A_SECRET';
CREATE DATABASE sithnapse OWNER sithnapse TEMPLATE template0 ENCODING 'UTF8';
\q
```

## Synapse configuration

Install the instance configuration at:

```text
/etc/matrix-synapse/sithnapse/homeserver.yaml
```

It must at minimum contain these Sith-specific values:

```yaml
server_name: sith.nutra.tk
public_baseurl: https://sith.nutra.tk
pid_file: /var/lib/matrix-synapse/sithnapse/homeserver.pid
media_store_path: /var/lib/matrix-synapse/sithnapse/media_store
signing_key_path: /etc/matrix-synapse/sithnapse/sith.nutra.tk.signing.key

listeners:
    - port: 8009
      type: http
      x_forwarded: true
      bind_addresses: ['127.0.0.1']
      resources:
          - names: [client, federation]
            compress: false

database:
    name: psycopg2
    args:
        user: sithnapse
        database: sithnapse
        host: 127.0.0.1
        password: REPLACE_WITH_A_SECRET
```

Use the current upstream `docker/conf/homeserver.yaml` from the custom branch as
the baseline, then add the instance-specific values above. Generate the signing
key once and keep it stable:

```bash
sudo install -d -o sithnapse -g sithnapse /etc/matrix-synapse/sithnapse
sudo -u sithnapse /opt/sithnapse/env/bin/python \
  /opt/sithnapse/src/synapse/_scripts/generate_signing_key.py \
  -o /etc/matrix-synapse/sithnapse/sith.nutra.tk.signing.key
```

## systemd

Create `/etc/systemd/system/sithnapse.service`:

```ini
[Unit]
Description=Sithnapse Matrix homeserver
After=network.target postgresql.service

[Service]
Type=notify
NotifyAccess=main
User=sithnapse
Group=sithnapse
WorkingDirectory=/opt/sithnapse/src
ExecStart=/opt/sithnapse/env/bin/python -m synapse.app.homeserver --config-path=/etc/matrix-synapse/sithnapse/homeserver.yaml
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
```

Start it after the configuration and key exist:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now sithnapse
sudo journalctl -u sithnapse -f
```

## Updating the custom branch

```bash
sudo systemctl stop sithnapse
sudo -u sithnapse git -C /opt/sithnapse/src fetch origin
sudo -u sithnapse git -C /opt/sithnapse/src checkout <YOUR_BRANCH>
sudo -u sithnapse git -C /opt/sithnapse/src pull --ff-only
sudo -u sithnapse /opt/sithnapse/env/bin/pip install -e '/opt/sithnapse/src[all]'
sudo systemctl start sithnapse
sudo systemctl status sithnapse
```

The repository's Nginx-only deployment is:

```bash
make deploy/nginx ENV=nightly
```

The full staged deployment is:

```bash
make deploy/vps ENV=nightly
```

The first-time source install above is intentionally manual; it requires the
private repository URL, branch, database password, and signing key.
