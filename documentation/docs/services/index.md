# Services

## Setup new service

### Docker

- create compose, .env, secrets and ansible task
- encrypt secrets with sops: `sops encrypt --in-place secrets.yml`

### Network

- Join a zone network with the alias `service.lan`, and set `dns` to Pi-hole in that zone (see [Network → Docker networks](../network.md#docker-networks-zones))
- Homepage tile: add `import status service http://service.lan:PORT /health-path` (`status_tls` for an HTTPS backend) to Caddy's `:8081` site and `siteMonitor: http://caddy.lan:8081/status/service` to the tile

- Caddy: add a site on the internal `:8080` listener, so the request has passed Anubis (`proxy_auth` to gate it behind Authentik):
  ```
  http://service.{$BASE_DOMAIN}:8080 {
      import proxy service.lan:DOCKER_CONTAINER_PORT
  }
  ```
  The VPS front-door issues the certificate; home Caddy needs no change for TLS.

## Ports

Services behind Caddy use `expose` (no host port binding). Only services that need a host-side listener (host DNS, loopback break-glass, the WireGuard-only Minecraft port) keep host port mappings.

| **Service**       | **Host Port**   | **Container Port** |
| ----------------- | --------------- | ------------------ |
| **Pi-hole**       | 127.0.0.54:53   | 53                 |
| **Anubis**        | -               | 3000               |
| **Atuin**         | -               | 8888               |
| **Backrest**      | -               | 9898               |
| **Immich**        | -               | 2283               |
| **Photon**        | -               | 2322               |
| **Homepage**      | -               | 3000               |
| **Dawarich**      | -               | 3000               |
| **Docusaurus**    | -               | 8349               |
| **Dockhand**      | -               | 3000               |
| **Linkwarden**    | -               | 3000               |
| **Dockge**        | 127.0.0.1:5001  | 5001               |
| **Radicale**      | -               | 5232               |
| **Forgejo**       | -               | 3000               |
| **Vaultwarden**   | -               | 80                 |
| **Pi-hole**       | 127.0.0.1:7443  | 443                |
| **Paperless-ngx** | -               | 8000               |
| **Jellyfin**      | -               | 8096               |
| **Authentik**     | -               | 9443               |
| **llama.cpp**     | -               | 8080               |
| **Open WebUI**    | -               | 3000               |
| **SearXNG**       | -               | 8080               |
| **Minecraft**     | 10.10.0.2:25565 | 25565              |

## Service Users and Groups

System users and groups created by Ansible for running services:

| **Service**        | **User**       | **UID** | **Group**      | **GID** |
| ------------------ | -------------- | ------- | -------------- | ------- |
| **Jellyfin**       | jellyfin       | 900     | jellyfin       | 900     |
| **Immich**         | immich         | 901     | immich         | 901     |
| **Forgejo**        | forgejo        | 902     | forgejo        | 902     |
| **Radicale**       | radicale       | 903     | radicale       | 903     |
| **Forgejo Runner** | forgejo-runner | 904     | forgejo-runner | 904     |
| **Dockhand**       | dockhand       | 905     | dockhand       | 905     |
| **Authentik**      | authentik      | 906     | authentik      | 906     |
| **Photon**         | photon         | 907     | photon         | 907     |
| **Linkwarden**     | linkwarden     | 908     | linkwarden     | 908     |
| **Homepage**       | homepage       | 909     | homepage       | 909     |
| **Pi-hole**        | pi-hole        | 910     | pi-hole        | 910     |
| **Dawarich**       | dawarich       | 911     | dawarich       | 911     |
| **Paperless-ngx**  | paperless-ngx  | 912     | paperless-ngx  | 912     |
| **Open WebUI**     | openwebui      | 913     | openwebui      | 913     |
| **Minecraft**      | minecraft      | 914     | minecraft      | 914     |
