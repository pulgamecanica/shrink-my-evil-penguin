# Install

The app runs as two containers from one image:

- **web**: the interface. It never touches the media disk, so it keeps working when the media server goes away.
- **worker**: does all the work (ffmpeg, copies, the API calls). It mounts the media disk and a fast scratch disk.

They share one volume (`storage`) for the SQLite databases and uploads.

```mermaid
flowchart LR
    B["Browser"] --> W["web :3000"]
    subgraph host["Worker host (e.g. a mini PC running Coolify)"]
        W --- ST[("storage volume<br/>SQLite + uploads")]
        K["worker"] --- ST
        K --- SC[("/scratch (SSD)")]
    end
    K -- "NFSv4" --> M[("/data on the media server<br/>library + torrents")]
    K -- "HTTP" --> SV["Radarr · Sonarr · qBittorrent · Seerr · Jellyfin"]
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
# on the media server: export /srv/data/media to the worker host, NFSv4 only
sudo SERVER_LAN_IP=<media server> PROD_IP=<worker host> bash script/setup/nfs.sh server

# on the worker host: hard NFS automount at /mnt/yoga-media and /srv/smep/scratch (owned by 1000:1000)
sudo SERVER_LAN_IP=<media server> bash script/setup/nfs.sh prod
```

Or `make nfs-server` / `make nfs-prod`, which run the same over ssh (`YOGA=…`, `MINI=…` name the hosts).

`server` also creates `.smep/tmp` and the sentinel file `.smep-sentinel`, which exists only on the real disk, so a
missing mount is noticed instead of filling an empty folder.

## 2. Deploy with Coolify

1. **New resource → Docker Compose**, from this repository (public) or by pasting
   [`compose.yaml`](https://github.com/pulgamecanica/shrink-my-evil-penguin/blob/main/compose.yaml).
2. **No domain.** Keep it on your LAN or tailnet; the web service publishes port `3000` (`SMEP_PORT`).
3. **Environment variables** are all optional; see [Configuration](configuration.md). The useful ones at first:
   - `SMEP_MEDIA_HOST_DIR`: where the media disk is mounted on the host (default `/mnt/yoga-media`).
   - `SMEP_MEDIA_ROOT`: where the containers see it (default `/data`); match Radarr/Sonarr/qBittorrent's path.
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

Each release (`v*` tag) publishes `ghcr.io/pulgamecanica/shrink-my-evil-penguin:{x.y.z, x.y, latest}`.
In Coolify, **Redeploy** pulls the newest image (or set `SMEP_VERSION` to a specific one).

Redeploying restarts the worker: a running encode or copy starts that step again (copies resume where they were).
