# Forgejo Runner

Ports: none (outbound only — the runner polls Forgejo, nothing connects to it)

- https://code.forgejo.org/forgejo/runner
- https://forgejo.org/docs/latest/admin/actions/

## Design

- Separate stack from forgejo itself (`/opt/stacks/forgejo-runner`).
- Registered instance-wide as `svr1-runner`; instance URL is `http://forgejo.lan:3000` (direct via `svr1-ci`, bypasses caddy/anubis).
- Job containers run inside a dedicated Docker-in-Docker daemon (`forgejo-runner-dind`), never on the host Docker socket. dind is privileged, which is root on svr1, so jobs must not reach its socket: `config.yml` sets `container.docker_host: "-"`. A URL there would mount the socket into every job. Workflows therefore can't run `docker` inside a job; `container:` and `services:` still work.
- dind's API is a unix socket on a volume shared with the runner (`--host=unix:///sock/docker.sock --group=904`) — no network listener at all, nothing for other containers to reach. dind still joins `svr1-ci`, but only so job containers can NAT out to `forgejo.lan`. Jobs resolve that name through dind's Docker DNS, which works on the per-job network the runner creates; on dind's default bridge it falls back to 8.8.8.8, so leave `container.network` unset. The compose command starts with `dockerd`: a leading flag makes the image's entrypoint add a TLS listener on `tcp://0.0.0.0:2376` and `/var/run/docker.sock`. Manual commands in dind therefore need `docker exec -e DOCKER_HOST=unix:///sock/docker.sock forgejo-runner-dind docker …`.
- One label `docker` → default job image `node` (needed for JS actions like `actions/checkout`). Labels in `config.yml` are the source of truth — they override the registered labels at every daemon start; registration passes none.
- No secrets: the registration token is minted at deploy time via `forgejo actions generate-runner-token` inside the forgejo container.
- Every pin bump in a workflow leaves the old image in dind (62 GB by Dec 2026). `forgejo-runner-dind-prune.timer` (Sundays, waits while a job runs) keeps only the most recently pulled image per repository and removes the rest, so a pin that is not the latest pull of its image (two pins such as `node` 24 and 26, a rollback, an open update PR) is pulled again after a cleanup. Check: `systemctl list-timers forgejo-runner-dind-prune.timer`, `journalctl -u forgejo-runner-dind-prune`.

## Registration

Automatic and idempotent on `/opt/stacks/forgejo-runner/data/.runner` (missing **or empty** → re-register). To force a re-registration:

```bash
rm /opt/stacks/forgejo-runner/data/.runner
```

then rerun the playbook (`--tags forgejo-runner`).

Registered runners: `https://forgejo.bl4ckspell.de/admin/actions/runners`

## Using Actions in a repository

The Actions unit is **disabled by default per repository**. Enable it under
`Settings → Units → Overview → Enable Repository Actions` for each repo that
should run workflows (`.forgejo/workflows/*.yml`, `runs-on: docker`).
