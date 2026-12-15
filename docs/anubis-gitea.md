# Anubis for Gitea

The production `git.nutra.tk` Nginx config sends the browser UI through
Anubis on `127.0.0.1:8923`. Git smart HTTP transport remains routed directly
to Gitea, so command-line clone, fetch, and push requests do not get a browser
challenge.

Install the Anubis native package for the VPS architecture from the
[official releases](https://github.com/TecharoHQ/anubis/releases) before the
first production deployment. The package provides `/usr/bin/anubis` and the
`anubis@.service` systemd template. The deploy script installs
`/etc/anubis/gitea.env`, enables and starts `anubis@gitea.service`, then
deploys/reloads Nginx. If the package is missing, the deployment stops before
changing the active Nginx configuration.

Deploy with:

```sh
make deploy/nginx ENV=prod
```

The native package uses Anubis's built-in bot policy by default. Review
challenge traffic and adjust the policy if legitimate browser clients or
automation are affected. Anubis uses proof-of-work challenges, so users may
see a brief check before the Gitea UI loads.
