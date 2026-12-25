# VPS (front-door)

IONOS VPS as a WireGuard + Caddy front-door: public DNS points at the VPS, not the home IP. Caddy terminates TLS and reverse-proxies to the home box over WireGuard, falling back to a landing page when home is unreachable.

Managed by the `vps` inventory group via `vps.yml` (roles under `roles/vps/`):

- `apt-vps` — podman, wireguard, nftables (Debian repos, no docker repo)
- `wireguard-vps` — native `wg0` (`10.10.0.1/24`) + `ip_forward` + NAT masquerade
- `caddy-vps` — podman Quadlet front-door, on-demand TLS, landing fallback
- `flatpak-cache-vps` — nginx cache for Flathub and ladybird behind Caddy, see [Flatpak cache](#flatpak-cache)
- `minecraft-vps` — forwards `30299/tcp` to home's `25565` over `wg0` (nftables), see [Minecraft](./minecraft.md)
- `landing` — static "be right back" page → `/srv/landing`
- [`fail2ban-vps`](./fail2ban.md) — bans SSH brute-force and HTTP scanners at the edge
- reuses [`ssh`](../ssh.md) from `roles/server`

The A record is a static Terraform-managed record — see [DNS](../dns.md). There is
no DDNS client: the VPS IP does not change.

The **home peer** connects to the VPS without changing its default route. Home Caddy uses `tls internal`; the VPS uses `tls_insecure_skip_verify`. See [Network](../network.md).

## Remote LAN access

`wg-home` routes only home LAN traffic via the VPS and home gateway. Use SSH or TLS end to end: both tunnels terminate at the VPS.

- **Client:** `Address = <client_ip>/32` and `AllowedIPs = <home_lan>` from `vars/wireguard_routes.yml` (SOPS). MTU 1280, keepalive 25 s, autoconnect off.
- **Connect:** `nmcli con up wg-home`. Verify `ip route get <LAN-IP>` shows `wg-home`.
- **Disconnect:** `nmcli con down wg-home`.

## Deploy

```bash
ansible-playbook -i inventory.yml vps.yml
```

WireGuard and its UFW rule: `ansible-playbook -i inventory.yml server.yml vps.yml --tags wireguard`. Changes to `wg0` or its nftables rules restart the tunnel.

## Secrets

One keypair per host, one PSK per tunnel:

```bash
umask 077
wg genkey | tee vps.key | wg pubkey    # VPS  private -> public
wg genkey | tee home.key | wg pubkey   # home private -> public
wg genpsk                              # preshared key
```

Put the VPS private key, the home public key and the PSK into
`roles/vps/wireguard-vps/vars/secrets.yml`, then encrypt:

```yaml
wg_vps_private_key: <vps.key>
wg_home_public_key: <home pubkey>
wg_preshared_key: <psk>
wg_client_public_key: <client pubkey>
wg_client_preshared_key: <client PSK>
```

```bash
sops encrypt --in-place roles/vps/wireguard-vps/vars/secrets.yml
```

The home peer's `roles/server/wireguard/vars/secrets.yml` holds the mirror set (home private key, VPS public key, PSK, endpoint).

The flatpak-cache login lives in `vars/flatpak_cache_secrets.yml`, shared by `caddy-vps` (hash) and `roles/server/flatpak` (plaintext). linux-desktop-config's `roles/flatpak/files/secrets/flatpak-cache.enc.yaml` holds the same user and password:

```yaml
flatpak_cache_user: flatpak
flatpak_cache_password: <32 letters and digits>
flatpak_cache_password_hash: "<caddy hash-password --bcrypt-cost 4, reads stdin>"
```

Cost 4 on purpose: the random password needs no key stretching, and each wrong login costs Caddy one bcrypt run.

## Flatpak cache

Flatpak downloads break midway on long objects (curl 55/56), and ostree retries each object from byte 0; ladybird also cuts every response after ~2 MiB. The VPS fetches upstream in 1 MiB Range slices and caches them (nginx `slice` + `proxy_cache`), so a retry resumes from the cache and every device shares one copy.

```
device → https://flatpak.bl4ckspell.de/{flathub,ladybird}/repo/   Caddy: basic auth, own log
       → flatpak-cache:8080 over the frontdoor podman network      nginx
       → dl.flathub.org / flatpak.ladybird.org
```

- **Clients** set `contenturl=mirrorlist=file:///var/lib/flatpak/mirrors/<remote>.list` in the remote config: the cache URL, then upstream. Objects and deltas go through it; summary and signatures still come from upstream (`url`). The lists aren't under `/etc`: Bazaar pulls inside its own sandbox, which can't read the host's `/etc`. ostree checks each line's `config` at pull start and moves to the next line for an object on any HTTP error, so a dead cache (401, 502) falls back to upstream on its own; a reset is retried against the same line. Set up by `roles/server/flatpak` (svr1) and linux-desktop-config's `flatpak` role.
- **Cached:** `objects/` (except `.commitmeta`) and `deltas/`, content-addressed, until unused for 60 days, 30 GB cap, in `/var/cache/flatpak-cache`. Everything else passes through.
- **Auth:** the login sits in the mirror URL, so letters and digits only (ostree doesn't percent-decode it). The mirror lists are world-readable on clients because flatpak may pull as the user; the login only gates the cache.
- **Logs:** `/var/log/caddy/flatpak.log`, outside `caddy-rate` (one runtime pull is tens of thousands of requests); `caddy-auth` bans login floods.
- **Order:** deploy the VPS side before any client. Without the `flatpak.` site the name falls through to the wildcard and home, and ostree must never take that answer for a mirror.

```bash
curl -u flatpak -o /dev/null -D - https://flatpak.bl4ckspell.de/flathub/repo/config   # 200; X-Cache-Status on objects: MISS, then HIT
grep contenturl /var/lib/flatpak/repo/config                                          # on a client
systemctl stop flatpak-cache && rm -rf /var/cache/flatpak-cache/* && systemctl start flatpak-cache   # purge
```

## Notes

- Container runtime: podman; Quadlet units live in `/etc/containers/systemd/`. Caddy and flatpak-cache share the `frontdoor` network (`10.89.1.0/24`), which gives DNS by container name.
- No `ufw` — filtered at the IONOS firewall (`22`, `80`, `443`, `30299`, `51820/udp`).
- On-demand TLS issues certs per host once DNS points at the VPS; until then Caddy serves `landing`.
