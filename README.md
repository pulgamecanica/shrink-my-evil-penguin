# ShrinkMyEvilPenguin 🐧

Self-hosted Rails 8 service that shrinks a Jellyfin library: drops unwanted audio and subtitle tracks,
strips metadata, re-encodes video, then takes each finished title out of the torrent and Radarr/Sonarr pipeline
so the space actually comes back. Design: [SPEC.md](SPEC.md).

## Install (Coolify or plain Docker)

1. Prepare the worker host (SPEC §3): the media NFS automount (default `/mnt/yoga-media`) and a scratch folder
   on a fast disk (default `/srv/smep/scratch`, owned by `1000:1000`).
2. Deploy [`compose.yaml`](compose.yaml). Every variable is optional; see [`.env.example`](.env.example).
3. Open the web container's log and visit the printed `Setup: open /onboarding?token=…` link.
   The first account becomes the admin, then a short guided setup walks through integrations, storage and the default preset.
4. The Health page shows what's missing and how to fix it. The app never refuses to boot over setup problems.

## Development

```sh
bin/setup          # gems + databases
bin/dev            # web, Tailwind watcher and the Solid Queue worker
bin/rails test
```

Releases: push a `v*` tag; CI publishes `ghcr.io/pulgamecanica/shrink-my-evil-penguin`.
