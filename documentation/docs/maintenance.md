---
sidebar_position: 6
---

# Maintenance

## Initial setup (one-time)

Renovate runs as a GitHub Action authenticated with a fine-grained PAT stored as the `RENOVATE_TOKEN` secret. The auto-provided `GITHUB_TOKEN` cannot be used: GitHub refuses pushes that modify `.github/workflows/*` from it (no `workflows` permission), so updates to Actions and the Renovate image would never get branches. PRs opened with `GITHUB_TOKEN` would also not trigger `compose-validate` / `ansible-validate`.

### 1. Create the fine-grained PAT

GitHub → **Settings** → **Developer settings** → **Personal access tokens** → **Fine-grained tokens** → **Generate new token**:

- Resource owner: `Bl4ckspell7`; Repository access: **Only select repositories** → `home-server`
- Expiration: at most 1 year
- Repository permissions, **Read and write**: Contents, Pull requests, Issues, Workflows, Commit statuses
- Repository permissions, **Read-only**: Dependabot alerts (Metadata read is added automatically)

### 2. Store it as a secret

Repo → **Settings** → **Secrets and variables** → **Actions** → **New repository secret** → name `RENOVATE_TOKEN`.

The workflow's own `GITHUB_TOKEN` only checks out the repo (`contents: read`), so **Allow GitHub Actions to create and approve pull requests** under **Settings** → **Actions** → **General** can stay disabled.

### 3. Verify

Repo → **Actions** → **renovate** workflow → **Run workflow** → set `dryRun: full`, `logLevel: debug`. Inspect logs; expect no `401 Unauthorized` or `Bad credentials` errors, no `refusing to allow a GitHub App to create or update workflow`, and a "Found N dependencies" summary.

### Token rotation

When the PAT expires, Renovate runs fail with `401 Unauthorized` / `Bad credentials`. Regenerate the token (same permissions) and update the `RENOVATE_TOKEN` secret.

## Host OS updates (unattended-upgrades)

Both hosts patch themselves. `roles/server/unattended-upgrades` installs
`unattended-upgrades` + `needrestart` and is wired into `server.yml` and
`vps.yml` with different reboot policies.

Two update tracks, opposite priorities: Renovate patches **containers** with a
2-day soak, unattended-upgrades patches the **host OS** with no soak.

### What installs automatically

Set per host with `uu_origins_patterns`:

- **svr1:** every apt source (`origin=*`): Debian incl. point releases and
  stable-updates, Docker, Proton, Mozilla, Steam. Docker's `live-restore`
  (docker role) keeps containers running when docker-ce or containerd upgrade.
  At shutdown `docker-shutdown-stop.service` stops them instead, each with its
  own stop signal and grace period.
- **VPS:** Debian security only (the role default).

`needrestart` runs in automatic mode (`$nrconf{restart} = 'a'`), so daemons
linking against a patched library are restarted in place. Container runtimes are
excluded from that (`docker`/`containerd` on svr1, `caddy` on the VPS):
container processes use libraries from their image, not from the host, so
restarting them patches nothing.

### Reboot policy

| Host | Upgrade window                   | Reboot                                                                                                                                                                                                                                                      |
| ---- | -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| svr1 | 04:00, with catch-up after boot | No scheduled reboot. The nightly power-off applies the new kernel. `unattended-reboot.timer` fires at 05:00 **only if the host is still running** (`Persistent=false`, no catch-up) — the vacation case. 5-minute wall warning, `sudo shutdown -c` cancels. |
| VPS  | 02:30                            | `Automatic-Reboot` at 03:00, users or not.                                                                                                                                                                                                                  |

The upgrade job refreshes the package lists itself first unless that already
happened today (drop-in on `apt-daily-upgrade.service`). After a missed window
both timers catch up at boot in random order, and the upgrade would otherwise
install from the lists of the last boot.

Only kernel upgrades request a reboot: the marker `/run/reboot-required` is
written by `/etc/kernel/postinst.d/unattended-upgrades`. Everything else is
covered by the needrestart daemon restart.

### Checking

```bash
systemctl list-timers apt-daily.timer apt-daily-upgrade.timer unattended-reboot.timer
sudo unattended-upgrade --dry-run --debug | tail -30
journalctl -u apt-daily-upgrade.service --since -7d
cat /run/reboot-required.pkgs 2>/dev/null   # why a reboot is pending
sudo needrestart -b -r l                    # what still needs a restart
```

The Ansible role runs the dry-run and the needrestart parse check itself, so a
config that fails to parse fails the play rather than silently skipping the next
upgrade run.

## Disk trash (svr1)

Files trashed in Nautilus on an sshfs mount of the data disk land in
`/mnt/wd_red_pro_20tb/.Trash-1000`. sshfs logs in as root, so the dir is named
after the client's uid (1000), not a svr1 user. Nobody logs into GNOME on svr1,
so its own trash purge never runs.

`roles/server/trash` installs `trash-cli` and a daily `trash-empty.timer`
(`Persistent=true`, catches up after boot) that deletes items whose
`.trashinfo` `DeletionDate` is older than 30 days (`trash_max_age_days`).
Files in `files/` without a `.trashinfo` are deleted on the next run. The
client's GNOME auto-purge also covers this trash while the disk is mounted, so
a shorter setting there wins.

### Checking

```bash
systemctl list-timers trash-empty.timer
journalctl -u trash-empty.service --since -7d
sudo trash-empty -f --dry-run --trash-dir=/mnt/wd_red_pro_20tb/.Trash-1000 30   # what the next run deletes
```

## Updates (Renovate)

Renovate runs twice a day (00:07 and 12:07 UTC; GitHub starts it hours late).
Digest, llama.cpp and SearXNG updates only open on Mondays, Renovate's own
updates on the 1st of the month.
Every update sits 5 days before a PR appears (`minimumReleaseAge`).

- **Digest / patch**: review CI, merge.
- **Minor**: review CI + skim upstream release notes, merge.
- **Major**: the PR opens directly, no dashboard approval
  (`dependencyDashboardApproval: false`). Use the checklist below.
- **DB majors** (postgres, postgis): disabled. Bump manually with a real upgrade plan.
- **PostGIS** (dawarich): new minors (3.7 → 3.8) arrive as patch PRs, bugfix
  releases as digest PRs. Either way the deploy updates the extension in the
  database (`update-postgis.sh`), which is one-way: reverting the image
  afterwards needs a DB restore.
- **Private registry** (`forgejo.bl4ckspell.de`): disabled. Bump tag manually after pushing a new image.

## Major PR checklist

Before merging a major version PR:

- [ ] Read upstream release notes (Renovate links them in PR body)
- [ ] Diff our `docker-compose.yml` against upstream's reference compose
- [ ] Check for new required env vars → update `vars/secrets.yml` + `.env.j2`
- [ ] Check for new/removed services in the stack
- [ ] Check for volume path or schema changes (data migration?)
- [ ] Run `ansible-playbook services.yml --tags <service> --check` first
- [ ] Have a rollback plan: previous tag + volume backup

## Update intervals

| Type          | Cooldown | Auto-PR  | Merge              |
| ------------- | -------- | -------- | ------------------ |
| Digest re-tag | 5 days   | yes      | manual             |
| Patch         | 5 days   | yes      | manual             |
| Minor         | 5 days   | yes      | manual             |
| Major         | 5 days   | yes      | manual + checklist |
| DB major      | —        | disabled | manual             |
| CVE fix       | none     | yes      | manual (priority)  |
