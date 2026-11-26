# ShrinkMyEvilPenguin: spec

A self-hosted Rails 8 service that shrinks a Jellyfin library: remove unwanted audio and subtitle tracks,
strip metadata, re-encode video, then take each finished title out of the torrent and *arr pipeline so the
disk space actually comes back.

Installed like any self-hosted app: deploy the compose file, open the page, **the first account becomes the admin**,
then an onboarding wizard sets up integrations and settings, with defaults already filled in.

Status: draft for review. Nothing here is built yet.

Image: `ghcr.io/pulgamecanica/shrink-my-evil-penguin` · env prefix: `SMEP_`

---

## 1. Goals and non-goals

**Goals**
- Browse movies and shows **ordered by size**, like ncdu, and select titles to process.
- Pick a **preset** (saved settings) for an operation, override per run if needed, review a **read-only preflight report**, confirm.
- Run jobs in the background. They survive restarts, network loss and either machine going down.
- Keep **your languages + the original language + forced subtitles**.
- After a verified encode: untrack in Radarr/Sonarr, swap the file in place, delete the torrent and its files,
  refresh Jellyfin, then audit that everything is consistent ("sound ✓").
- Integrations are configured **in the app or by env**. The app shows what is configured, grays out what isn't,
  and can **test each connection**.
- **Never crash on bad setup.** The app always boots, shows what is missing or broken, and disables only the actions
  that depend on the failing part.

**Non-goals (v1)**
- Music, ebooks, artwork. Downloading missing subtitles is Bazarr's job.
- More than one worker machine. Splitting one file into chunks across machines.
- A terminal UI.
- Changing file paths (see §7, "same path").

---

## 2. Topology

```
mini 192.168.1.104 (wired, Coolify)                     yoga 192.168.1.106 (WiFi)
┌───────────────────────────────────────────┐          ┌────────────────────────────────┐
│ compose: shrink-my-evil-penguin           │          │ Coolify media stack            │
│ ┌───────────┐   ┌───────────────────────┐ │          │  radarr :7878  sonarr :8989    │
│ │ web       │   │ worker                │─┼──HTTP───►│  qbit   :8090  seerr  :5055    │
│ │ Puma, UI  │   │ Solid Queue, ffmpeg   │ │          │  jellyfin :8096                │
│ │ small     │   │ capped CPU / RAM      │ │          │                                │
│ └─────┬─────┘   └──┬───────┬──────┬─────┘ │          │                                │
│       └─ storage ──┘   /scratch  /data ◄──┼──NFSv4───┤ /srv/data/media (USB HDD, LUKS)│
│          (SQLite, logs: SSD)   (SSD)      │          └────────────────────────────────┘
└───────────────────────────────────────────┘
```

**Why two services from one image (not one container):**
- **Only `worker` mounts `/data`.** The web UI never touches NFS, so it can't freeze when yoga disappears.
  It reads everything (scan results, health checks, progress) from the database.
- **Separate limits.** ffmpeg runs under the worker's CPU and RAM cap. If it hits the memory limit, the kernel kills
  the encode, not the UI, and the UI shows the failed job.
- **One Coolify "Docker Compose" resource** deploys both.
- SQLite is shared through the `storage` volume (mini's SSD, **never NFS**). Both containers run on the same host and
  kernel, so SQLite's WAL locking and its `-shm` file work. Three files: `primary`, `queue`, `cable`
  (separate files reduce writer contention). No Solid Cache: nothing needs it. `timeout: 5000` is set explicitly.
- **Live updates from the worker reach the browser through Solid Cable.** The worker's `broadcast_replace_to` writes a
  row to `solid_cable_messages`, Puma in `web` polls that table and pushes it over the websocket. (The `async` adapter
  would silently not work across containers.)
- **Boot order:** only `web` runs `db:prepare` (the default entrypoint does it for `rails server`). `worker` has
  `depends_on: web: condition: service_healthy` with a healthcheck on `/up`.

**Caveat:** redeploying restarts the worker, and a running encode starts over from zero. The UI warns
"N encodes running" before you redeploy, and the worker gets a long graceful-shutdown timeout so other stages finish first.

- Inside the worker, `/data` is the same path qBittorrent and the *arrs use, so **no path translation is needed**.
  Jellyfin's path prefix is a setting, because its read-only mount may differ.
- Only LAN IPs are used. Containers on mini can't resolve Tailscale names.

---

## 3. Host setup (done by hand once; the Health page checks every item)

### yoga
```sh
sudo apt install nfs-kernel-server
sudo mkdir -p /etc/nfs.conf.d /etc/exports.d
printf '[nfsd]\nvers3=n\n' | sudo tee /etc/nfs.conf.d/smep.conf   # NFSv4 only → one port
sudo tee /etc/exports.d/smep.exports <<'EOT'
/srv/data/media 192.168.1.104(rw,sync,root_squash,no_subtree_check,mp=/srv/data)
/srv/data/media 100.80.103.78(rw,sync,all_squash,anonuid=1000,anongid=1000,no_subtree_check,mp=/srv/data)
EOT
sudo mkdir -p /etc/systemd/system/nfs-server.service.d
printf '[Unit]\nRequiresMountsFor=/srv/data\n' | sudo tee /etc/systemd/system/nfs-server.service.d/smep.conf
sudo systemctl daemon-reload && sudo systemctl restart nfs-server && sudo exportfs -ra
sudo ufw allow from 192.168.1.104 to any port 2049 proto tcp    # mini (LAN): production worker
sudo ufw allow from 100.80.103.78 to any port 2049 proto tcp    # dev laptop (Tailscale): writes mapped to uid 1000
touch /srv/data/media/.smep-sentinel           # exists only on the real disk
mkdir -p /srv/data/media/.smep/tmp
```
- The export uses `mp=/srv/data` (the **mountpoint**), not a bare `mp`. The exported path is a subdirectory,
  so a bare `mp` would check the wrong path and the export would never come up.

### mini
```sh
sudo apt install nfs-common
sudo mkdir -p /mnt/yoga-media /srv/smep/scratch && sudo chown 1000:1000 /srv/smep/scratch
# /etc/fstab
192.168.1.106:/srv/data/media /mnt/yoga-media nfs4 nfsvers=4.2,hard,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=30s,timeo=600 0 0
sudo systemctl daemon-reload && sudo systemctl restart remote-fs.target
```

### Dev laptop (a second worker, over Tailscale)
`sudo bash script/setup/nfs.sh dev`: mounts yoga's Tailscale IP read-write at `/mnt/yoga-media` (`hard`, automount,
10 min idle timeout, because the laptop roams) and links `/data` to it, so paths match the *arrs and prod.
The laptop's user is not uid 1000, so the export squashes all its writes to 1000.
**Run jobs from one machine at a time** until shrinks take a cross-machine lock (planned for build step 4:
an atomic `mkdir /data/.smep/locks/<inode>` before fetch, released after audit).
The same script does `server` (yoga) and `prod` (mini); every step is safe to re-run.
In dev the "Tmp dir writable" check fails (read-only) and "Mount type" warns about `soft`: both expected.

---

## 4. Install and onboarding

### First run
1. Deploy the compose file (§12). With no env set, the app boots.
2. **Zero users → the app is in setup mode.** Every page redirects to `/onboarding`.
3. **Setup token:** on boot in setup mode, `web` prints
   `Setup: http://<host>:3000/onboarding?token=<24 chars>` to the container log (visible in Coolify).
   The token is derived from the secret key (`key_generator.generate_key("setup")`), so it needs no storage,
   or set `SMEP_SETUP_TOKEN` yourself. Compared with `secure_compare`, and the endpoint is `rate_limit`ed.
   This stops anyone else on the LAN from claiming admin before you do.
4. **The first account becomes the admin.** Later accounts are created by the admin from Users.

### Onboarding (every step prefilled with defaults, every step skippable except the account)
The steps **are the normal settings pages**, shown in order with a step bar and Next/Skip. No separate wizard forms
to maintain.
1. **Admin account**
2. **Integrations:** Radarr, Sonarr, qBittorrent, Seerr, Jellyfin. URL + key, a **Test** button per service, or "skip / not used".
3. **Storage:** library paths, torrent root, tmp dir, scratch dir, sentinel. Live check results next to each field.
4. **Default preset:** languages, original language, forced subtitles, profile. Prefilled.
5. **Done** → Browse. A banner stays until the Health page has no failing check.

### Secrets without manual key management
- `SECRET_KEY_BASE`: taken from env if set (recommended: let Coolify generate it). Otherwise **only `web`** generates it
  on first boot into `storage/secret_key_base` (mode 600, created with `File::EXCL`, so no race). `worker` starts after
  `web` is healthy and reads the same file. This happens before Rails reads `secret_key_base`.
- API keys and passwords are stored with **Active Record encryption**. `primary_key` and `key_derivation_salt` are
  derived from `SECRET_KEY_BASE` with `key_generator` in an initializer.
- **A lost or changed secret never crashes boot.** Decryption errors are rescued, and the integration card shows
  "key unreadable, re-enter it".
- **No password reset by email** (there's no SMTP). The admin resets passwords from Users.

---

## 5. Settings model

Three layers, each with defaults in code:

### 5.1 Integrations (admin only)
One row per service: `kind, url, credentials (encrypted), enabled`. Test results (ok, message, version, time)
are stored as that service's row in `health_checks`, so the card and the Health page show the same thing.

| Service | Used for | Test |
|---|---|---|
| Radarr | original language, untrack movies | `GET /api/v3/system/status` |
| Sonarr | original language, unmonitor episodes | `GET /api/v3/system/status` |
| qBittorrent | find torrent by inode, release | `POST /api/v2/auth/login` + `GET /api/v2/app/version` |
| Seerr | show who requested it (read-only) | `GET /api/v1/status` |
| Jellyfin | refresh after swap, audit | `GET /System/Info` |

**Env vs app:** one lookup, `Config.get(key)`: `ENV["SMEP_#{KEY}"]`, else the database row, else `Config::DEFAULTS`.
`Config.locked?(key)` is true when env sets it, and the field then shows **"set by environment"** (read-only).
`Integration.for(:radarr)` is a thin wrapper over it. Nothing else in the code knows where a value came from.

**UI (`/settings/integrations`):** a card per service with its logo (vendored from
[dashboard-icons](https://github.com/homarr-labs/dashboard-icons), Apache-2.0).
- **Configured + test ok:** full colour, green dot, version, "tested 2m ago".
- **Configured + failing:** red dot and the error ("401 Unauthorized", "connection refused").
- **Not configured / disabled:** grayed out, with the features it would unlock listed
  ("without qBittorrent: torrents are not deleted; space is freed only after you remove them yourself").

**Dependent features degrade.** A job whose integration is off records those stages as **skipped** instead of failing.

### 5.2 System settings (admin only; `/settings/system`)
| Setting | Default |
|---|---|
| Movie libraries | `/data/movies` |
| Show libraries | `/data/shows` |
| Torrent root | `/data/torrents` |
| Tmp dir (same filesystem) | `/data/.smep/tmp` |
| Scratch dir | `/scratch` |
| Sentinel | `/data/.smep-sentinel` |
| NFS host (health check) | empty → check skipped |
| Jellyfin path prefix | `/data` |
| Encode slots | `1`, **env only** (`SMEP_ENCODE_SLOTS`): Solid Queue reads it at boot; the page shows it read-only |
| Encoder threads | `16` |
| Transfer bandwidth limit | `40 MB/s` |
| Max disk use on `/data` | `95 %` |
| Min free scratch | `100 GB` |
| Scan interval | `6 h` |

Every other row can also be set by env (`SMEP_TRANSFER_BWLIMIT_MBPS`, …) and then shows "set by environment".

### 5.3 Presets (any user; `/presets`)
Named, reusable settings for an operation. Exactly one is the default.

| Field | Default ("Balanced") |
|---|---|
| Keep languages | `eng` (set in onboarding) |
| Keep original language | yes |
| Keep forced subtitles | yes |
| Keep image subtitles (PGS) | no |
| Drop commentary tracks | yes |
| Profile | `hevc` |
| Video CRF / encoder preset | from the profile (overridable) |
| Opus bitrates 2.0 / 5.1 / 7.1 | 128k / 256k / 384k |
| Minimum gain to swap | 10 % |

Seeded presets: **Balanced** (`hevc`), **Quick cleanup** (`tracks-only`), **Smallest grainy** (`av1-grain`).

**When launching an operation** you pick a preset and may override fields for that run.
The **operation** stores a **frozen copy** of the resolved settings (once, not per file), so editing a preset later
never changes a queued or running shrink.

---

## 6. Health page (`/health`): checks, never crashes

The checks run **in the worker** (the only container that sees `/data`) every minute and on demand.
The results go to the database, and the web UI only reads them. Every check returns `ok | warn | fail | skipped`,
a one-line reason and **the exact fix command**. Any check that touches `/data` runs in a **child process with a timeout**,
because a `hard` NFS mount blocks forever when yoga is gone.

| Check | How | Blocks |
|---|---|---|
| worker alive | heartbeat in DB < 2 min old | everything (shown as "worker down") |
| NFS reachable | TCP connect `nfs_host:2049`, 3s | all `/data` work |
| storage mounted | `stat` sentinel (subprocess, 5s) | all `/data` work |
| mount is NFSv4 + hard | parse `/proc/mounts` | warn only |
| writable | create and delete a file in tmp dir | jobs |
| same filesystem | `st_dev` of tmp dir = each library | jobs (rename would not be atomic) |
| hardlinks visible | some library file has `nlink > 1` | warn only |
| disk space | `/data` use < max, scratch free > min | new jobs |
| ffmpeg | `ffmpeg -encoders` has `libx265`, `libsvtav1`, `libopus` | encode profiles |
| resources | cgroup `cpu.max` / `memory.max`; warn if unlimited | warn only |
| each integration | its test call (§5.1) | its stages (skipped) |
| paths agree | one Radarr movie path exists under `/data` | untrack (wrong mount mapping) |

While **storage offline**: a red banner, I/O and encode jobs pause (they don't fail), and a retry every minute.

---

## 7. Processing rules

### Track plan (pure function: `Plan.build(probe, original_lang, settings)`; unit-tested)
- **Video:** the first real video stream. Cover-art streams (`attached_pic`) are dropped.
- **Audio:** keep tracks in `keep_langs ∪ {original}`, and drop commentary tracks (title matches `/commentary/i`).
  If nothing matches (for example every track is `und`), **keep the first audio track**. Never output zero audio.
- **Subtitles:** text tracks in `keep_langs`. Forced tracks in `keep_langs ∪ {original}`. Image subtitles only if enabled.
- **Attachments:** keep font attachments if any ASS/SSA track is kept.
- **Metadata:** `-map_metadata -1`, `-map_chapters 0`. Re-set each stream's `language` and `title` explicitly,
  and keep the `default`/`forced` flags.
- **Language codes:** normalise ISO 639-2/B to /T (`ger→deu`, `fre→fra`, `chi→zho`, …) before comparing.
- **Original language:** Radarr `movie.originalLanguage` / Sonarr `series.originalLanguage` (a name, mapped to ISO 639-2).
  With no match, fall back to the language of the first audio track.

### Same path
The output **keeps the exact path and container**: `.mkv → .mkv`, `.mp4 → .mp4`. Jellyfin identifies items by path,
so watched state, favourites and resume positions are kept. Nothing needs migrating.
- In MP4: text subtitles become `mov_text`; image subtitles are dropped (shown in preflight); Opus goes in MP4.

### Profiles (code constants; CRF/preset overridable by presets)
| Profile | Video | Audio |
|---|---|---|
| `tracks-only` | copy | copy |
| `hevc` | `libx265 -preset slow -crf 21 -pix_fmt yuv420p10le` | Opus |
| `av1-grain` | `libsvtav1 -preset 4 -crf 30 -svtav1-params film-grain=8` | Opus |

- Lossy audio already at or below the target bitrate (AAC, AC3, E-AC3, Opus) is **copied**, not re-encoded.
- For Opus 5.1, force the layout (`aformat=channel_layouts=5.1`) to avoid libopus's `5.1(side)` error.

---

## 8. Shrinks (the per-file pipeline)

One file being processed is a **Shrink** (model `Shrink`, table `shrinks`). Not `Job`: that would sit next to
Active Job, `solid_queue_jobs`, `bin/jobs` and Mission Control and confuse everyone.

### Stages
```
preflight → fetch → encode → verify → return → [ ready ] → recheck → untrack → swap → release → refresh → audit
```
Built so far (step 4): up to `return`; the shrink then waits as `ready` with its result in the tmp dir and the
file locked (`/data/.smep/locks/<inode>`, an atomic `mkdir` that both machines see). Steps after `ready` are step 5.

| Stage | Lane | Does | Repeatable because |
|---|---|---|---|
| preflight | – | probe, build plan, match Radarr/Sonarr/qbit (by **inode**)/Seerr, record `inode,size,mtime` | read-only |
| fetch | io | `rsync --bwlimit` source → `scratch/<job>/in` | rsync resumes |
| encode | cpu | `nice -n 10 ffmpeg … -progress pipe:1` → `scratch/<job>/out` | restarts from zero (encoders can't resume) |
| verify | cpu | duration ±1s, streams = plan, full decode `-v error -f null -`, gain ≥ preset minimum | read-only |
| return | io | copy → `tmp/<job>.<ext>.part`, fsync, rename to `<job>.<ext>`, compare size + checksum | overwrites its own temp file |
| recheck | – | source `inode,size,mtime` unchanged? otherwise → **stale** | read-only |
| untrack | – | movie: Radarr `DELETE /api/v3/movie/{id}?deleteFiles=false&addImportExclusion=true`; episode: Sonarr `PUT /api/v3/episode/monitor {episodeIds, monitored:false}` | 404 / already unmonitored = done |
| swap | – | recheck again, then `rename(tmp → library path)` | target inode already = new file → done |
| release | – | qbit `POST /api/v2/torrents/delete hashes=…&deleteFiles=true` | hash missing = done |
| refresh | – | Jellyfin `POST /Library/Media/Updated` with the path | harmless to repeat |
| audit | – | library `nlink == 1`, torrent path gone, hash not in qbit, not tracked/monitored, Jellyfin item has the new codec | read-only → `sound ✓` or a list of what's left |

- **Swap comes before release.** If release fails, the library is already correct and only the torrent is left to delete.
- **Before the point of no return**, any failure leaves the library untouched. Retry or cancel freely.
- **After it**, a failure → **needs attention**. The UI shows the failed stage and a Retry button.
- **No gain:** if verify finds the gain is below the preset's minimum, the job ends as `no_gain` and nothing is untracked.
- **Safety rail:** `release` refuses any torrent whose content path lies inside a library root.
- **Season packs:** preflight lists every other episode in the same torrent. Deleting the torrent stops their seeding,
  but their library copies stay; they just become single-link.
- **Missing matches** (no torrent, not in Radarr, no request, integration disabled) show as ⚠ in preflight.
  You may still confirm. The stages concerned are recorded as **skipped**.

### Lanes (Solid Queue, in the `worker` container)
- `io` queue: 1 thread (WiFi + USB disk, strictly one at a time).
- `cpu` queue: `SMEP_ENCODE_SLOTS` threads (default **1**; mini's RAM is limited).
- `default` queue: integrations, scans, health checks, quick stages.

### How stages run
- **One Active Job class**, `AdvanceShrinkJob`. Each stage is a plain Ruby object in `app/stages/` with `call(shrink)`
  and a `lane`, listed in order in `Shrink::STAGES`. After a stage finishes, the job enqueues itself again on the next
  stage's lane: `AdvanceShrinkJob.set(queue: next_stage.lane).perform_later(shrink)`.
- **Duplicate delivery is harmless.** The job first checks `shrink.stage == expected` and that the status is active;
  otherwise it does nothing.
- **Errors:**
  - Network blips (timeouts, connection refused): `retry_on … wait: :polynomially_longer, attempts: 5`.
  - Storage offline: re-enqueue with `set(wait: 1.minute)` with no attempt limit (status `waiting_storage`).
  - Domain failures (verify failed, stale, API said no): rescued inside the stage, set `needs_attention` / `stale` /
    `no_gain`, never raised.
  - Shrink deleted: `discard_on ActiveJob::DeserializationError`.
- **One active shrink per file:** a partial unique index on `shrinks(media_file_id)` where the status is active.
  A database constraint, not `limits_concurrency` (its 3-minute default would expire mid-encode).
- **Dead-run sweep:** a recurring task (every 5 min) re-enqueues any `running` shrink whose Solid Queue job no longer
  exists, for example after the worker container was killed during an encode.

---

## 9. Data model (SQLite)

```
users          email password_digest admin(bool)                    # Rails 8 auth generator + admin flag
sessions       (Rails 8 auth generator)
integrations   kind(uniq) url credentials(encrypted json) enabled
settings       key(uniq) value(json)                                 # system settings; defaults in Config::DEFAULTS
presets        name(uniq) default(bool) values(json)
health_checks  key(uniq) status message fix details(json) checked_at # written by the worker; includes integration tests
media_files    path(uniq) library(movie|show) size inode nlink mtime container
               probe(json) video_codec height duration est_savings
               arr_id tmdb_id/tvdb_id original_lang scanned_at
operations     user_id preset_id settings(json, frozen) created_at   # one confirmed launch
shrinks        operation_id media_file_id plan(json) snapshot(json: inode,size,mtime)
               stage status(queued|running|waiting_storage|needs_attention|stale|no_gain|done|cancelled)
               progress eta error requester(json) torrent_hash attempts started_at finished_at
               UNIQUE(media_file_id) WHERE status IN (queued,running,waiting_storage,needs_attention)
shrink_events  shrink_id stage level message created_at             # timeline
```
ffmpeg output goes to `storage/logs/shrinks/<id>.log`, readable from the UI.

### Code layout
```
app/models/    user session integration setting preset operation shrink shrink_event media_file health_check
               config.rb (ENV → DB → DEFAULTS)   plan.rb (track plan, pure)
app/stages/    preflight fetch encode verify return recheck untrack swap release refresh audit
app/checks/    one small class per health check
app/clients/   client.rb (~30 lines of Net::HTTP with explicit timeouts) radarr sonarr qbittorrent seerr jellyfin
app/jobs/      advance_shrink_job scan_library_job run_health_checks_job sweep_dead_shrinks_job
```
No `app/services`, no API client gems.

### Tests (Minitest + fixtures; WebMock in test only)
1. `Plan.build`, table-driven with ffprobe JSON fixtures: `und`-only audio, `ger`/`deu`, forced subs, MP4 output.
2. `Config` precedence (env → DB → default, `locked?`).
3. Each stage run twice gives the same result (repeatability).
4. Health checks with a fake child-process timeout.
5. One end-to-end `tracks-only` shrink on a tiny ffmpeg-generated MKV in a tmpdir (skipped when ffmpeg is missing).

---

## 10. Scanning
- A recurring Solid Queue task (interval from settings) plus a "Rescan" button.
- Walks the libraries. Runs `ffprobe` only when `inode,size,mtime` changed; ffprobe reads headers only, so it's cheap over NFS.
- Files that disappear are deleted from `media_files`. Radarr/Sonarr can rename or replace files at any time;
  jobs guard against that themselves (recheck).
- **Estimated savings:** `tracks-only` uses each track's own size from MKV statistics tags (`NUMBER_OF_BYTES`).
  Encode profiles use a target bitrate per resolution (rough estimate).

---

## 11. UI (Hotwire + daisyUI)

**daisyUI 5 on Tailwind 4** (`tailwindcss-rails ~> 4`): plain CSS classes on ERB, no component framework, no JS of
its own, so Turbo Streams can replace anything. No Node: `daisyui.mjs` is committed and pinned to a release tag.
Theme `dim` (dark) by default. Custom view code is limited to:
```
app/views/shared/_status_dot.html.erb            # ok|warn|fail|skipped → daisyUI status colours (cards, Health, nav)
app/views/media_files/_media_row.html.erb        # Browse row, re-rendered by Turbo Streams
app/views/shrinks/_shrink.html.erb               # progress row, re-rendered by broadcasts
app/views/integrations/_integration_card.html.erb  # Settings + onboarding
app/helpers/status_helper.rb
app/javascript/controllers/tree_nav_controller.js  # keyboard navigation in Browse
```
Everything else is daisyUI as-is: `table`, `badge`, `steps`, `card`, `progress`, `timeline`, `list`, `alert`,
`toast`, `<dialog class="modal">`. A partial becomes a ViewComponent only if it grows real logic.

- **Browse** `/`: ncdu-style tree, libraries → folders → files, **sorted by size**. Columns: size, resolution/codec,
  audio languages, subtitle count, a 🔗 badge for still-seeding files, est. savings, job status.
  Keys (Stimulus): ↑/↓ or j/k, `space` select, `enter` open, `backspace` up, `p` plan the selection.
- **Launch** `/operations/new`: pick a preset, override fields, see totals for the selection.
- **Preflight** `/operations/:id/preflight`: per file, the tracks kept and dropped (with sizes), the Radarr/Sonarr/qbit/Seerr match ✓/⚠,
  requester, season-pack siblings, estimated savings. → **Confirm** queues the jobs.
- **Shrinks** `/shrinks`: grouped by lane, live progress and ETA (Turbo Streams, throttled to 1/s), timeline, log tail, Retry/Cancel.
- **Settings:** Integrations (cards, Test buttons), System, Presets, Users (admin only).
- **Health** `/health`: the checks from §6. A badge in the nav shows the worst status.
- **Mission Control Jobs** at `/admin/jobs` for the raw queue: `base_controller_class` set to the admin-only
  controller, its own HTTP basic auth disabled.
- Icons: [Lucide](https://lucide.dev) inline SVG for UI, dashboard-icons for service logos.

---

## 12. Build, release, deploy
- **Image:** `ruby:3.3.14-slim-trixie` (matches `.ruby-version`), so `apt install ffmpeg` gives 7.1.5 with SVT-AV1 2.3 and x265.
  (Rails' default bookworm base would give much older encoders.) Runs as UID/GID 1000.
  One image; the command picks the role (`./bin/thrust ./bin/rails server` or `./bin/jobs`). The real file is `compose.yaml` in the repo.
- **CI** (`.github/workflows`): on PR, run tests and RuboCop. On tag `v*`, build and push
  `ghcr.io/pulgamecanica/shrink-my-evil-penguin:{tag,latest}`.
- **Coolify on mini:** one Docker Compose resource with this file (no domain, LAN/Tailscale only):

```yaml
x-app: &app
  image: ghcr.io/pulgamecanica/shrink-my-evil-penguin:latest
  user: "1000:1000"
  environment:
    SECRET_KEY_BASE: ${SERVICE_BASE64_64_SECRET:-}   # Coolify-generated; optional
    SMEP_SETUP_TOKEN: ${SMEP_SETUP_TOKEN:-}
    SMEP_ENCODE_SLOTS: ${SMEP_ENCODE_SLOTS:-1}
  volumes:
    - storage:/rails/storage
  restart: unless-stopped

services:
  web:
    <<: *app
    command: ["./bin/thrust", "./bin/rails", "server"]
    ports: ["3000:80"]
    cpus: 1
    mem_limit: 512m
    healthcheck:
      test: ["CMD", "curl", "-fs", "http://localhost:3000/up"]
      interval: 10s
      retries: 30
  worker:
    <<: *app
    command: ["bin/jobs"]
    depends_on:
      web: { condition: service_healthy }
    cpus: 24
    mem_limit: 4g
    stop_grace_period: 2m
    volumes:
      - storage:/rails/storage
      - /srv/smep/scratch:/scratch
      - type: bind
        source: /mnt/yoga-media
        target: /data
        bind: { propagation: rslave }

volumes:
  storage:
```
- Commits: conventional commits, no attribution lines, never secrets.

---

## 13. Build order
1. **Skeleton:** Rails 8 + daisyUI, SQLite primary/queue/cable, auth + first-user-is-admin + setup token,
   onboarding over the settings pages, `Config`, integrations with Test buttons, presets, Health page,
   Dockerfile, compose, CI → ghcr, first Coolify deploy.
2. **Scanner + Browse** (read-only, safe to run against the real library).
3. **Launch + Preflight** (read-only integration lookups). `Plan.build` gets unit tests.
4. **Pipeline up to `return`** with `tracks-only`. Still changes nothing in the library.
5. **The point of no return:** untrack → swap → release → refresh → audit. First real run on **one throwaway movie**.
   In that run, check: the Seerr request survives, Seerr's availability sync leaves the item alone, Jellyfin keeps the watched state.
6. **Encode profiles** (`hevc`, `av1-grain`), live progress, logs.

## 14. Open items
- mini's RAM headroom: start with 1 encode slot and `mem_limit: 4g`; raise after watching a real encode.
- Confirm the exact Sonarr `episode/monitor` body and the qbit v5 delete parameters against your instances' docs (step 3).
