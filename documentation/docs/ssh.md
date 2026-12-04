## SSH Config

```bash
Host home-server-local
    HostName svr1.local # mDNS, see network.md
    User root
    IdentityFile ~/.ssh/ssh_bl4ckspell@proton.me
    IdentitiesOnly yes
```

## Admin UIs

Dockge and the Pi-hole admin UI are published on svr1's loopback only: Dockge holds the Docker socket, so no LAN or VPS path may skip Authentik. Normal use goes through Caddy (`dockge.`, `pihole.`); when Caddy or Authentik is down, tunnel in:

```bash
ssh -N -L 5001:127.0.0.1:5001 -L 7443:127.0.0.1:7443 home-server-local
# off the LAN, through the VPS:
ssh -N -J ionos-vps -L 5001:127.0.0.1:5001 -L 7443:127.0.0.1:7443 root@10.10.0.2
```

Then open `http://localhost:5001` (Dockge) and `https://localhost:7443/admin/` (Pi-hole, self-signed cert: expect a browser warning).
