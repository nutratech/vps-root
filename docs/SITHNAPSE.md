# Sithnapse setup

This documents the one-time setup for the custom Synapse branch running as
`sithnapse` on the nightly VPS. The existing Sith Nginx configuration proxies to
`127.0.0.1:8009`; port 8008 is reserved for Dendrite (`den.nutra.tk`).

## Names and paths

```text
Matrix namespace: sith.nutra.tk
Service:         sithnapse.service
OS user:         sith
Source:          /opt/git-sithnapse
Virtualenv:      /opt/sithnapse
Config:          /etc/sithnapse/homeserver.yaml
State:           /var/lib/sithnapse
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

sudo useradd --system --create-home --home-dir /home/sith \
  --shell /usr/sbin/nologin sith
sudo install -d -o root -g sith -m 0770 /etc/sithnapse
sudo install -d -o sith -g sith -m 0700 /var/lib/sithnapse

sudo -u sith git clone <YOUR_SYNAPSE_REPO_URL> /opt/git-sithnapse
sudo -u sith git -C /opt/git-sithnapse checkout <YOUR_BRANCH>
sudo python3 -m venv /opt/sithnapse
cd /opt/git-sithnapse && make install/build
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

Generate a real config with the Makefile target:

```bash
cd /opt/git-sithnapse
sudo rm -f /etc/sithnapse/homeserver.yaml   # remove any Docker Jinja template
make install/gen-config
```

`docker/conf/homeserver.yaml` in the source tree is a Jinja template for the
Docker image and must not be installed directly; `install/gen-config` produces a
usable `homeserver.yaml`.

The generated `/etc/sithnapse/homeserver.yaml` must at minimum contain these
Sith-specific values:

```yaml
server_name: sith.nutra.tk
public_baseurl: https://sith.nutra.tk
pid_file: /var/lib/sithnapse/homeserver.pid
media_store_path: /var/lib/sithnapse/media_store
signing_key_path: /etc/sithnapse/sith.nutra.tk.signing.key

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

Generate the signing key once and keep it stable:

```bash
sudo -u sith /opt/sithnapse/bin/python \
  /opt/git-sithnapse/synapse/_scripts/generate_signing_key.py \
  -o /etc/sithnapse/sith.nutra.tk.signing.key
```

## systemd

The unit lives in the repository at
`etc/systemd/system/sithnapse.service`, with its `multi-user.target.wants`
symlink, and runs:

```text
/opt/sithnapse/bin/python -m synapse.app.homeserver \
  --config-path=/etc/sithnapse/homeserver.yaml
```

Install/enable it after the configuration and key exist:

```bash
sudo install -m 0644 etc/systemd/system/sithnapse.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now sithnapse
sudo journalctl -u sithnapse -f
```

Verify it is bound to 8009 and not colliding with Dendrite:

```bash
ss -ltnp | grep -E ':8008|:8009'
curl -s http://127.0.0.1:8009/_matrix/client/versions
```

## Updating the custom branch

```bash
sudo systemctl stop sithnapse
cd /opt/git-sithnapse && git pull --ff-only
make install/build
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
