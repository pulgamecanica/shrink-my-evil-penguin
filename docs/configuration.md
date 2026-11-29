# Configuration

Everything can be set in the browser. Any value can also come from the environment: it then wins, and the page
shows it as *set by environment*. Lookup order: `SMEP_<KEY>` environment variable → the app's settings → default.

## Integrations

`SMEP_<SERVICE>_<FIELD>`, e.g. `SMEP_RADARR_URL`, `SMEP_RADARR_API_KEY`. Each has a **Test** button in
Settings → Integrations. A service that isn't configured just skips its steps.

| Service | Fields | Used for |
|---|---|---|
| Radarr | `URL`, `API_KEY` | original language of movies; removing a movie after its swap; replace names |
| Sonarr | `URL`, `API_KEY` | original language of shows; unmonitoring swapped episodes; replace names |
| qBittorrent | `URL`, `USERNAME`, `PASSWORD` | finding the torrent behind a file and deleting it (what frees the space) |
| Seerr | `URL`, `API_KEY` | showing who requested a title (read-only) |
| Jellyfin | `URL`, `API_KEY` | refreshing the library right after a swap |

## System settings

| Setting (`SMEP_…`) | Default | What it is |
|---|---|---|
| `MEDIA_ROOT` | `/data` | where the worker sees the media disk (Radarr/Sonarr/qBittorrent's path); **environment only**. The paths below default to folders inside it |
| `MOVIE_LIBRARIES` | `<media root>/movies` | comma-separated folders, as the worker sees them |
| `SHOW_LIBRARIES` | `<media root>/shows` | same, for shows |
| `TORRENT_ROOT` | `<media root>/torrents` | where qBittorrent saves downloads |
| `TORRENT_CATEGORIES` | `radarr,sonarr` | only these qBittorrent categories are searched (empty = all) |
| `TMP_DIR` | `<media root>/.smep/tmp` | results wait here before the swap; must be on the library's filesystem |
| `SCRATCH_DIR` | `/scratch` | fast local disk for fetch and encode |
| `SENTINEL` | `<media root>/.smep-sentinel` | exists only on the real media disk; missing = storage offline |
| `NFS_HOST` | empty | the NFS server, for the reachability check (empty = skip) |
| `JELLYFIN_PATH_PREFIX` | media root | how Jellyfin sees the media root |
| `ENCODE_SLOTS` | `1` | encodes at once; **environment only**, restart the worker to apply |
| `ENCODER_THREADS` | `16` | threads per encode |
| `TRANSFER_BWLIMIT_MBPS` | `40` | limit for copies *from* the media server; copies *to* it run at the network's speed |
| `DATA_MAX_USE_PCT` | `95` | never fill the media disk past this |
| `SCRATCH_MIN_FREE_GB` | `100` | free space required on scratch before fetching |
| `SCAN_INTERVAL_HOURS` | `6` | how often the library is rescanned |
| `AUTO_SWAP` | `false` | swap verified results (shrinks and replaces) without pressing **Swap in** |

## Deployment (`compose.yaml` only)

| Variable | Default | What it is |
|---|---|---|
| `SMEP_VERSION` | `latest` | image tag |
| `SMEP_PORT` | `3000` | port of the web interface |
| `SMEP_MEDIA_HOST_DIR` | `/mnt/yoga-media` | the media disk on the host, mounted at `/data` (change that `target:` with `SMEP_MEDIA_ROOT`) |
| `SMEP_SCRATCH_HOST_DIR` | `/srv/smep/scratch` | scratch dir on the host, mounted at `/scratch` |
| `SMEP_WORKER_CPUS` | `24` | CPU limit of the worker |
| `SMEP_WORKER_MEMORY` | `4g` | memory limit of the worker (an encode over it is killed, not the UI) |
| `SECRET_KEY_BASE` | generated | generated once into the storage volume when empty |
| `SMEP_SETUP_TOKEN` | derived | the first-run setup token (otherwise printed in the web log) |

## Presets

Presets (any user, **Presets** page) are named settings for a shrink: languages to keep, original language and forced
subtitles, image subtitles, commentary, one audio track per language, the encoding profile (`hevc`, `av1`,
`av1-grain`, `tracks-only`), CRF and encoder preset, Opus bitrates, and the minimum gain to swap. One is the default;
each run can override any field, and the run keeps a frozen copy.
