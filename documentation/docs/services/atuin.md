# Atuin

Port: `:8888` (exposed, no host binding)

- https://atuin.sh
- https://github.com/atuinsh/atuin
- https://docs.atuin.sh/latest/self-hosting/server-setup/

Sync server for Atuin shell history. Every machine records its commands in its own SQLite database and searches it locally (Ctrl+R, Up arrow), so history keeps working while svr1 is off; the next sync catches up. The server only stores end-to-end encrypted records. It is not behind Authentik, because the client logs in with its own session token. Anubis lets it through, since its default policy only challenges browser user agents.

Registration is closed. The role creates the one account from `vars/atuin_secrets.yml` with `atuin-server admin user create`. No fail2ban jail watches its logins: the password is 64 random hex characters.

`roles/services/atuin/vars/secrets.yml`:

```yaml
atuin_db_password: "..." # hex only: it goes into a postgres:// URI unescaped
```

`vars/atuin_secrets.yml`, shared with the clients. linux-desktop-config keeps a copy in `roles/atuin/files/secrets/atuin.enc.yaml`; keep both equal:

```yaml
atuin_username: "..."
atuin_email: "..." # required by atuin, never mailed
atuin_password: "..."
atuin_key: "..." # 24-word encryption key, the same on every machine
```

## Clients

svr1 and the VPS (root) run `tasks/atuin_client.yml` from the `bash` role (`server.yml --tags bash`) and `shell-vps` (`vps.yml --tags shell`). It hooks atuin into `/etc/bash.bashrc`, writes `/root/.config/atuin/config.toml`, logs in, and imports `~/.bash_history` once. The desktops get the same from linux-desktop-config's `atuin` role.

atuin itself is installed by hand on every machine. Debian trixie ships 18.6, which lacks the bundled bash hook:

```bash
rustup default stable # once, if rustup has no toolchain yet
cargo install --locked atuin
```

Run the same command to update. Clients and server must share the major version.

New password: `docker exec -i atuin atuin-server admin user set-password <user>` (reads stdin), then update both sops files. Logged-in machines stay logged in.
