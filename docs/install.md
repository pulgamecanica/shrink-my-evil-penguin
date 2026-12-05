# Install

Two machines, named for what they do:

- **🔨 The Forge**: the worker host. It runs Coolify and this app, and does the heavy work (encodes, copies).
  A wired mini PC with a fast SSD is ideal.
- **🏛️ The Vault**: the media server. It keeps the library and runs Radarr, Sonarr, qBittorrent and Jellyfin.

They can be the same machine. The app runs on the Forge as two containers from one image:

- **web**: the interface. It never touches the media disk, so it keeps working when the media server goes away.
- **worker**: does all the work (ffmpeg, copies, the API calls). It mounts the media disk and a fast scratch disk.

They share one volume (`storage`) for the SQLite databases and uploads.

```mermaid
flowchart LR
    B["Browser"] --> W["web :3000"]
    subgraph forge["🔨 The Forge: worker host, runs Coolify"]
        W --- ST[("storage volume<br/>SQLite + uploads")]
        K["worker"] --- ST
        K --- SC[("/scratch (SSD)")]
    end
    subgraph vault["🏛️ The Vault: media server"]
        M[("media disk<br/>library + torrents")]
        SV["Radarr · Sonarr · qBittorrent · Seerr · Jellyfin"]
    end
    K -- "NFSv4" --> M
    K -- "HTTP" --> SV
```

## 1. Storage

The worker sees the media disk at **`SMEP_MEDIA_ROOT`** (default `/data`). Use the same path Radarr, Sonarr and
qBittorrent use for those files, so paths need no translation. Every other path (libraries, torrents, tmp dir,
sentinel) defaults to a folder inside it. The tmp dir must be on the same filesystem as the library, so a swap is an
atomic rename.

The usual setup is an NFSv4 export from the media server, mounted on the worker host.
[`script/setup/nfs.sh`](https://github.com/pulgamecanica/shrink-my-evil-penguin/blob/main/script/setup/nfs.sh)
does both ends and is safe to re-run. Its addresses are variables (`SERVER_LAN_IP`, `PROD_IP`, …):

```sh
# on the Vault: export /srv/data/media to the Forge, NFSv4 only
sudo SERVER_LAN_IP=<vault> PROD_IP=<forge> bash script/setup/nfs.sh server

# on the Forge: hard NFS automount at /mnt/yoga-media and /srv/smep/scratch (owned by 1000:1000)
sudo SERVER_LAN_IP=<vault> bash script/setup/nfs.sh prod
```

Or `make nfs-server` / `make nfs-prod`, which run the same over ssh (`VAULT=…`, `FORGE=…` are their ssh names).

`server` also creates `.smep/tmp` and the sentinel file `.smep-sentinel`, which exists only on the real disk, so a
missing mount is noticed instead of filling an empty folder.

## 2. Deploy with Coolify

1. **New resource → Docker Compose**, from this repository (public) or by pasting
   [`compose.yaml`](https://github.com/pulgamecanica/shrink-my-evil-penguin/blob/main/compose.yaml).
2. **No domain.** Keep it on your LAN or tailnet; the web service publishes port `3000` (`SMEP_PORT`).
3. **Environment variables** are all optional; see [Configuration](configuration.md). The useful ones at first:
   - `SMEP_MEDIA_HOST_DIR`: where the media disk is mounted on the host (default `/mnt/yoga-media`).
   - `SMEP_MEDIA_ROOT`: where the containers see it (default `/data`); match Radarr/Sonarr/qBittorrent's path.
     To use another path, also change the worker's `target: /data` in the compose file (Coolify lets you edit it):
     Coolify needs the container path written out, not as a variable.
     Set it before the first run: onboarding saves the paths it shows, and saved paths don't follow a later change.
   - `SMEP_SCRATCH_HOST_DIR`: the scratch dir on the host (default `/srv/smep/scratch`).
   - `SMEP_ENCODE_SLOTS`, `SMEP_WORKER_CPUS`, `SMEP_WORKER_MEMORY`: how much of the host the worker may use.
   - `SMEP_VERSION`: pin an image version (default `latest`).
4. **Deploy.** `web` starts first; `worker` waits until `web` is healthy.

Plain Docker works the same way: `docker compose up -d` next to a `.env` file.

## 3. First run

1. Open the **web** container's log and visit the printed `Setup: http://<host>:3000/onboarding?token=…` link
   (or set `SMEP_SETUP_TOKEN` yourself). This stops anyone else on the network from claiming admin first.
2. **The first account becomes the admin.** Then a short guided setup: integrations (each with a **Test** button),
   storage paths, the default preset. Every step has defaults and can be skipped except the account.
3. The **Health** page lists anything missing and the exact command to fix it. The app always boots, whatever is
   misconfigured; only the features that depend on a broken part are disabled.

## Updates

Every merge to `main` publishes `ghcr.io/pulgamecanica/shrink-my-evil-penguin:latest` (and `:sha-<commit>`);
each `v*` tag also publishes `:x.y.z` and `:x.y`.
The Release workflow then calls Coolify's deploy webhook, so the new image goes live by itself. It needs two repository
secrets (GitHub → Settings → Secrets and variables → Actions):

- `COOLIFY_DEPLOY_URL`: the resource's **Deploy Webhook** URL (Coolify → the resource → Webhooks).
- `COOLIFY_TOKEN`: an API token with deploy permission (Coolify → Keys & Tokens → API tokens).

**Redeploy** in Coolify does the same by hand; set `SMEP_VERSION` to pin one image instead of `latest`.

Redeploying restarts the worker: a running encode or copy starts that step again (copies resume where they were).
