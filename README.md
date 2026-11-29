# ShrinkMyEvilPenguin 🐧

A self-hosted Rails 8 service that shrinks a Jellyfin library, safely:

- **Pick what to shrink** in an ncdu-style browser of your movies and shows, sorted by size.
- **Drop what nobody listens to**: audio and subtitles outside your languages, keeping the film's **original language**
  (from Radarr/Sonarr) and **forced subtitles**; strip metadata; re-encode video to HEVC or AV1.
- **Get the space back for real**: once a result is verified, remove the title from Radarr (or unmonitor the episodes
  in Sonarr), swap the file in place, and delete its torrent. Files hardlinked to a seeding torrent otherwise free nothing.
- **Never break the library**: everything is prepared on a scratch disk and verified first; the swap is a single atomic
  rename on the **same path**, so Jellyfin keeps watch history; anything unexpected stops and waits for you.

Documentation: **https://pulgamecanica.github.io/shrink-my-evil-penguin/** (source in [docs/](docs/)). Design and decisions: [SPEC.md](SPEC.md).

## How a shrink works

```
Library → select → Plan shrink (read-only preflight) → Start
  prepare:  preflight → fetch → encode → verify → return       nothing in the library changes
  ready:    the verified result waits on the media disk
  Swap in:  recheck → untrack → swap → release → refresh → audit   → sound ✓
```

**Replace** (have a smaller copy on your computer?): select one file in the Library → **Replace…** next to
*Plan shrink* (or hover → *replace…*, or `r`), pick the file. Another container (`.mp4` → `.mkv`) is fine: the file is
renamed, and Jellyfin will probably see it as a new item. It uploads in resumable chunks, the
worker checks it and shows old vs new, and **Swap in** runs the same apply phase as a shrink.
Both processes, with diagrams: [docs/pipeline.md](docs/pipeline.md).

| You see | Meaning |
|---|---|
| **Ready to swap** | Verified result waiting. **Swap in** (or "Swap all") applies it; turn on *auto-swap* in Settings to skip this. |
| **Needs attention** | Something must be looked at; the message says what. **Retry** re-runs that stage. |
| **Waiting for storage** | The media server isn't answering; it retries every minute. |
| **File changed** | Radarr/Sonarr replaced the file meanwhile; nothing was touched. Rescan and plan again. |
| **Kept original** | The result wasn't smaller enough (preset minimum); nothing was touched. |
| **sound ✓** | Swapped, untracked, torrent gone, audit clean. |

## Install (Coolify or plain Docker)

1. **Storage** (SPEC section 3): the media server exports the media folder over NFSv4; the worker host mounts it.
   `make nfs-server` and `make nfs-prod` do it over ssh (`VAULT=…`, `FORGE=…` to change the hosts).
2. **Deploy** [`compose.yaml`](compose.yaml) as one Coolify *Docker Compose* resource (or `docker compose up -d`).
   Every variable is optional; see [`.env.example`](.env.example). Give it no public domain: LAN or Tailscale only.
3. **First run**: open the *web* container's log and visit the printed `Setup: open /onboarding?token=…` link.
   The first account becomes the admin; a short guided setup walks through integrations, storage and the default preset.
4. **Health** shows what's missing and the exact command to fix it. The app always boots, whatever is misconfigured.

Releases: `make release VERSION=x.y.z` tags and pushes; CI publishes `ghcr.io/pulgamecanica/shrink-my-evil-penguin`.

## Development

```sh
make ruby      # once: install the Ruby from .ruby-version
make setup     # gems + databases
make nfs-dev   # once: mount the media server at /data over Tailscale
make dev       # web + Tailwind + the job worker → http://localhost:3000
```

`make` lists every target:

| Area | Targets |
|---|---|
| Everyday | `dev`, `console`, `scan` (rescan + re-match now), `health` (run and print all checks), `shrinks` (list them) |
| Quality | `test`, `test-system` (headless Chrome), `lint`, `security`, `check` (all of it, like CI) |
| Docker | `image`, `up` / `down` / `logs` (the production image locally on :3999), `release VERSION=…` |
| Storage | `nfs-server`, `nfs-prod`, `nfs-dev` |

Configuration in development comes from `.env` (gitignored; loaded by `dotenv`). In production, set the same
`SMEP_*` variables in Coolify; anything not set is configured in the app.

### Things worth knowing

- **Restart `make dev` after adding a folder under `app/` or a recurring task** (`config/recurring.yml`).
  Code inside existing folders reloads by itself; new folders and schedules are only picked up at boot.
  A worker that didn't restart fails with `NameError: uninitialized constant …`.
- **One machine at a time is fine, two are safe**: the laptop and the production worker can both run shrinks; a lock on
  the media disk (`/data/.smep/locks/<inode>`) stops both from working on the same file.
- **The pipeline tests run the real thing** (ffmpeg + rsync on a generated movie). Without ffmpeg they are skipped.
- **Commits**: conventional commits, no secrets (`.env` is gitignored; `.env.example` documents every variable).
