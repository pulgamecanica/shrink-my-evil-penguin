# ShrinkMyEvilPenguin: spec

A self-hosted Rails 8 service that shrinks a Jellyfin library: remove unwanted audio and subtitle tracks,
strip metadata, re-encode video, then take each finished title out of the torrent and *arr pipeline so the
disk space actually comes back.

Installed like any self-hosted app: deploy the compose file, open the page, **the first account becomes the admin**,
then an onboarding wizard sets up integrations and settings, with defaults already filled in.

Status: build steps 1–5 are built (see section 13). Day-to-day commands: `make` (see README).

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
- Changing file paths (see section 7, "same path"), except a replace that brings another container (section 8).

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

## 3. Host setup (once; the Health page checks every item)

`make nfs-server`, `make nfs-prod` and `make nfs-dev` run [`script/setup/nfs.sh`](script/setup/nfs.sh) on each machine;
every step is safe to re-run. What they do:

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
1. Deploy the compose file (section 12). With no env set, the app boots.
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
| Media root | `/data`, **env only** (`SMEP_MEDIA_ROOT`): where the containers see the media disk, the same path the *arrs and qBittorrent use; compose mounts the disk at a literal `/data` (Coolify rejects a variable container path), so a different root means editing that `target:` too; the paths below default inside it |
| Movie libraries | `/data/movies` |
| Show libraries | `/data/shows` |
| Torrent root | `/data/torrents` |
| Tmp dir (same filesystem) | `/data/.smep/tmp` |
| Scratch dir | `/scratch` |
| Sentinel | `/data/.smep-sentinel` |
| NFS host (health check) | empty → check skipped |
| Jellyfin path prefix | the media root |
| Encode slots | `1`, **env only** (`SMEP_ENCODE_SLOTS`): Solid Queue reads it at boot; the page shows it read-only |
| Encoder threads | `16` |
| Transfer bandwidth limit | `40 MB/s` |
| Max disk use on `/data` | `95 %` |
| Min free scratch | `100 GB` |
| Scan interval | `6 h` |
| Torrent categories | `radarr, sonarr`: only these qBittorrent categories are searched for torrents (music is never walked) |
| Auto-swap | off: verified results wait as **ready** until someone presses **Swap in** |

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
| One audio track per language | yes: the best one (most channels, then lossless, then bitrate) |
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
| worker alive | its row in `health_checks` is < 3 min old | everything (shown as "worker down") |
| NFS reachable | TCP connect `nfs_host:2049`, 3s | all `/data` work |
| storage mounted | `stat` sentinel (subprocess, 5s) | all `/data` work |
| mount is NFSv4 + hard | parse `/proc/mounts` | warn only |
| writable | create and delete a file in tmp dir | jobs |
| same filesystem | `st_dev` of tmp dir = each library | jobs (rename would not be atomic) |
| hardlinks visible | some library file has `nlink > 1` | warn only |
| disk space | `/data` use < max, scratch free > min | new jobs |
| ffmpeg | `ffmpeg -encoders` has `libx265`, `libsvtav1`, `libopus` | encode profiles |
| resources | cgroup `cpu.max` / `memory.max`; warn if unlimited | warn only |
| each integration | its test call (section 5.1) | its stages (skipped) |
| paths agree | one Radarr movie path exists under `/data` | untrack (wrong mount mapping) |

While **storage offline**: a red banner, I/O and encode jobs pause (they don't fail), and a retry every minute.

---

## 7. Processing rules

### Track plan (pure function: `Plan.build(probe, original_lang, settings)`; unit-tested)
- **Video:** the first real video stream. Cover-art streams (`attached_pic`) are dropped.
- **Video already in the target codec** (HEVC for `hevc`, AV1 for `av1-grain`) is copied, not re-encoded.
- **Audio:** keep tracks in `keep_langs ∪ {original}`, and drop commentary tracks (title matches `/commentary/i`).
  With "one audio track per language", only the best track of each language is kept (Blu-rays often carry
  DTS-HD MA, a DTS core and a DD 2.0 of the same English mix).
  If nothing matches (for example every track is `und`), **keep the first audio track**. Never output zero audio.
- **Subtitles:** text tracks in `keep_langs`. Forced tracks in `keep_langs ∪ {original}`. Image subtitles only if enabled.
  A track flagged forced, titled "forced", **or smaller than 10% of the biggest track of its codec** counts as forced
  (forced subtitles are often not flagged, but they're tiny).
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
- For Opus 5.1/7.1, force the layout (`aformat=channel_layouts=5.1|7.1`) to avoid libopus's `5.1(side)` error.
- **Size estimates:** per-track sizes from MKV statistics tags, else bitrate × duration; a video track with no size
  (m2ts) gets what the other tracks don't account for. Encoded video uses an average bitrate per resolution class,
  classified by width **or** height (cropped widescreen 1920×1036 is 1080p).

---

## 8. Shrinks (the per-file pipeline)

One file being processed is a **Shrink** (model `Shrink`, table `shrinks`). Not `Job`: that would sit next to
Active Job, `solid_queue_jobs`, `bin/jobs` and Mission Control and confuse everyone.

### Stages
```
prepare (never touches the library)               apply (the point of no return)
preflight → fetch → encode → verify → return  →  [ ready ]  →  recheck → untrack → swap → release → refresh → audit
```
A shrink waits as **ready** after `return` until someone presses **Swap in** (per file or "Swap all"),
unless the **auto-swap** setting is on.

**Replace** (a smaller copy from your own computer): `upload → preflight → import → return → [ ready ] → recheck → … → audit`.
The browser uploads to `web` in 32 MB chunks (`POST /replacements/uploads` → token + bytes received, `PATCH …/:token?offset=`),
into `storage/uploads/` (the shared volume, never `/data`); picking the same file again resumes. Refused when it would
leave under 5 GB free there. Any video container: a different one **renames** the library file (`Movie.mp4` → `Movie.mkv`):
swap moves the result to the new name, removes the old name (only if it is still the planned file) and updates the library row;
refresh tells Jellyfin old = Deleted, new = Created, so it will probably see a new item (the UI warns). Preflight refuses if the new name exists. `import` (cpu)
ffprobes it and decodes it fully; `return` copies it to the tmp dir like a shrink result, then deletes the upload.
Like a shrink, a replace waits as ready unless auto-swap is on. Unclaimed uploads are swept after 2 days.
Diagrams: [docs/pipeline.md](docs/pipeline.md).

| Stage | Lane | Does | Repeatable because |
|---|---|---|---|
| preflight | default | source unchanged since the scan (else **stale**), take the lock, scratch space | read-only; re-taking our own lock is fine |
| fetch | io | `rsync --partial --inplace --bwlimit` source → `scratch/shrink-<id>/in.<ext>`, size check | rsync resumes |
| encode | cpu | `nice -n 10 ffmpeg … -progress pipe:1` from the frozen plan → `out.<ext>` | starts clean (encoders can't resume) |
| verify | cpu | duration ±1s, streams = plan, full decode (`-xerror -f null`), gain ≥ minimum (else **no_gain**) | read-only |
| return | io | `dd oflag=direct` → `tmp/shrink-<id>.<ext>.part` (direct I/O: progress = bytes on the server, no silent drain at the end), size check, 8 sampled 4 MB slices compared, `mv` to `shrink-<id>.<ext>`, scratch (and a replace's upload) removed | resumes the `.part` at a block boundary |
| recheck | default | library file = snapshot (else **stale**), result present, lock still ours | read-only |
| untrack | default | Radarr `DELETE /api/v3/movie/{id}?deleteFiles=false&addImportExclusion=true`; Sonarr `PUT /api/v3/episode/monitor {episodeIds, monitored:false}` | 404 = done |
| swap | default | snapshot check again, then `mv -f` result → library path (same filesystem = atomic rename) | result gone + new file in place = done |
| release | default | the linked torrent only if `find -inum` proves it holds the old inode, else the torrent that does (looked up by inode); torrents without files are never candidates; then `POST /api/v2/torrents/delete hashes=…&deleteFiles=true` | deleted hash recorded; gone = done |
| refresh | default | Jellyfin `POST /Library/Media/Updated` with the path as Jellyfin sees it | harmless to repeat |
| audit | default | new size and inode, 1 link, not in Radarr / episodes unmonitored, torrent gone; updates the library row; releases the lock | read-only → **sound ✓** or "done, see audit" |

- **The lock:** `mkdir /data/.smep/locks/<inode>` with an `owner` file (`<host> shrink-<id>`). `mkdir` is atomic
  over NFS too, so the laptop and mini can never shrink the same file. Released by audit or cleanup.
- **Swap comes before release.** If release fails, the library is already correct and only the torrent is left.
- **Cancel** is possible until `recheck`; it removes scratch, the result and the lock. From `untrack` on, only Retry.
- **Safety rail:** `release` refuses any torrent whose content path is inside (or contains) a library root.
- **Replace names:** with "Rename like Radarr would" (default on), the quality part of the name follows the new file,
  using Radarr/Sonarr's naming settings and their `/api/v3/parse` on both names (`Dune (1984) Remux-1080p` → `Dune (1984) Bluray-1080p`);
  the title part is kept as Radarr wrote it. Subtitle files named after the old file are renamed with it.
- **Service errors** go to `retry_on` (5 attempts, backoff); meanwhile the shrink is queued with "retrying automatically".
- **Status shown is the real one:** queued rows say how many are ahead in their lane; a running step whose updates stop shows
  "no progress for …" instead of its last speed/ETA; a requested scan or health run shows as waiting for the worker.
- **Season packs:** deleting the torrent stops seeding the other episodes in it; their library copies stay.
- **Missing links** (no torrent, not in Radarr, integration off) are shown in preflight; those stages are skipped
  with a note in the timeline instead of failing.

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
  - Service errors (Radarr, qBittorrent, …): `retry_on ApiClient::Error, wait: :polynomially_longer, attempts: 5`,
    then `needs_attention`.
  - Storage not answering (`Probe::Timeout`): status `waiting_storage`, re-enqueued every minute, no limit.
  - `Stage::Failure` / a failed command: `needs_attention` with the message; **Retry** re-runs that stage.
  - `Stage::Stale` / `Stage::NoGain`: the shrink ends (`stale` / `no_gain`) and is cleaned up.
  - **Anything unexpected** (a bug): `needs_attention` with the exception, never left stuck as `running`.
  - Shrink deleted: `discard_on ActiveJob::DeserializationError`.
- **Long commands** (`Runner.stream`) report progress every 2s, are killed when silent for 10–15 min (hung NFS),
  and stop within seconds of a cancel.
- **One active shrink per file:** a partial unique index on `shrinks(media_file_id)` where the status is active.
  A database constraint, not `limits_concurrency` (its 3-minute default would expire mid-encode).
- **Dead-run sweep:** a recurring task (every 5 min) re-queues any `running` shrink that hasn't reported progress for
  15 minutes (its worker died, for example a container restart mid-encode).

---

## 9. Data model (SQLite)

```
users          email_address password_digest admin(bool)            # Rails 8 auth generator + admin flag
sessions       (Rails 8 auth generator)
integrations   kind(uniq) url credentials(encrypted json) enabled
settings       key(uniq) value(json)                                 # system settings; defaults in Config::DEFAULTS
presets        name(uniq) default(bool) values(json)
health_checks  key(uniq) status message fix details(json) checked_at # written by the worker; includes integration tests
media_files    path(uniq) library(movie|show) size inode nlink mtime container scanned_at
               probe(json) probe_error video_codec height duration audio(json) subtitle_count
               arr_id episode_ids(json) monitored tmdb_id tvdb_id original_lang       # Radarr/Sonarr
               torrent_hash torrent_name requested_by requested_at matched_at          # qBittorrent/Seerr
operations     user_id preset_id settings(json) media_file_ids(json) status(draft|confirmed) match_result(json)
shrinks        operation_id media_file_id tracks(json, frozen plan) estimate_bytes output_bytes
               stage status progress eta_seconds detail error worker_host snapshot(json) replacement_path
               started_at finished_at
               UNIQUE(media_file_id) WHERE status IN (queued,running,waiting_storage,needs_attention,ready)
shrink_events  shrink_id stage level message created_at             # timeline
```
Statuses: `queued running waiting_storage needs_attention ready` (active) → `done no_gain stale cancelled`.
ffmpeg output goes to `storage/logs/shrinks/<id>.log`, readable from the UI.

### Code layout
```
app/models/    config.rb (ENV → DB → DEFAULTS)  plan.rb (track plan, pure)  ffmpeg_command.rb (plan → ffmpeg args)
               library_scan.rb  library_match.rb  library_tree.rb  probe.rb (short commands)  runner.rb (long commands)
               + the ActiveRecord models from section 9, language.rb, profile.rb, setup_token.rb
app/stages/    stage.rb + preflight fetch encode verify return recheck untrack swap release refresh audit
app/checks/    check.rb + one small class per health check
app/clients/   api_client.rb (Net::HTTP, timeouts, one retry on reads) arr radarr sonarr qbittorrent seerr jellyfin
app/jobs/      advance_shrink cleanup_shrink sweep_shrinks scan_library match_operation run_health_checks
script/setup/  nfs.sh (server | prod | dev)
```
No `app/services`, no API client gems.

### Tests (Minitest + fixtures; WebMock; Capybara + headless Chrome)
- `Plan.build`, table-driven: own + original language, best track per language, `und`-only audio, `ger`/`deu`,
  commentary, flagged and tiny forced subtitles, MP4 limits, fonts, m2ts sizes, cropped widescreen.
- `Config` precedence, integration secrets (encrypted, env-locked, undecryptable), clients against stubbed APIs.
- Health checks on a temp "media disk"; `Probe`/`Runner` timeouts and cancellation.
- Scanner and matcher on generated files (real ffprobe, hardlinks, inode matching).
- **The real pipeline** (rsync + ffmpeg on a generated movie): prepare to `ready`, stale source, foreign lock,
  unexpected error, and the full swap with stubbed services, a torrent inside the library, auto-swap.
- Browser tests: keyboard and mouse selection in Browse.

---

## 10. Scanning
- A recurring Solid Queue task (interval from settings) plus a "Rescan" button.
- Walks the libraries. Runs `ffprobe` only when `inode,size,mtime` changed; ffprobe reads headers only, so it's cheap over NFS.
- Files that disappear are deleted from `media_files`. Radarr/Sonarr can rename or replace files at any time;
  jobs guard against that themselves (recheck).
- One `find -printf` per library lists inode, links, size and mtime; ffprobe runs 6 at a time.
- **Matching** (`LibraryMatch`) runs after every scan with a few bulk calls per service: Radarr `/movie` (by file path),
  Sonarr `/series` + per-series episodes and files, qBittorrent `/torrents/info` + one `find` over the video torrents'
  content (matched **by inode**), Seerr `/request` pages (by TMDB id). A failing service is reported, never fatal.
  Preflight re-runs it for the selected files, so anything the scan missed is retried.

---

## 11. UI (Hotwire + daisyUI)

**daisyUI 5 on Tailwind 4** (`tailwindcss-rails ~> 4`): plain CSS classes on ERB, no component framework, no JS of
its own, so Turbo Streams can replace anything. No Node: `daisyui.mjs` is committed and pinned to a release tag.
Theme `dim` (dark) by default. Forms never overflow their column (`.fieldset { min-width: 0 }`, wrapping labels).
Custom view code is a handful of partials and helpers (`status_helper.rb`, `browse_helper.rb`, `operations/_plan`,
`shrinks/_shrink`, `settings/integrations/_integration_card`, `presets/_fields`) and two Stimulus controllers:
`browse_controller.js` (keyboard, selection in `localStorage`) and `autosubmit_controller.js`.

- **Library** `/`: ncdu-style tree, libraries → folders → files, **sorted by size**. Columns: size bar, codec/resolution,
  audio languages (green kept / amber removed / **bold** original), subtitles, links (Radarr/Sonarr, qBittorrent,
  Seerr requester), shrink status. Keys: ↑/↓ or j/k, `space` select, `enter` open, `backspace` up, `esc` clear, `p` plan.
- **Plan shrink** `/operations/:id`: preset picker, per-run overrides, totals, and per file the tracks kept/dropped
  with sizes and reasons, what happens in Radarr/Sonarr/qBittorrent/Seerr, season-pack warnings → **Start shrinking**.
- **Shrinks** `/shrinks`: Needs attention / Working / Ready to swap / Finished, with stage steps, live progress, speed
  and ETA (Turbo refresh broadcasts), Swap in / Swap all, Retry, Cancel. `/shrinks/:id`: timeline and log tail.
- **Settings:** Integrations (cards, Test buttons), Storage & system, Users (admin only). **Presets** for everyone.
- **Health** `/health`: the checks from section 6. A dot in the nav shows the worst status.
- **Mission Control Jobs** at `/admin/jobs` for the raw queue: `base_controller_class` set to the admin-only
  controller, its own HTTP basic auth disabled.
- Icons: [Lucide](https://lucide.dev) inline SVG for UI, dashboard-icons for service logos.

---

## 12. Build, release, deploy
- **Image:** `ruby:3.3.14-slim-trixie` (matches `.ruby-version`), so `apt install ffmpeg` gives 7.1.5 with SVT-AV1 2.3 and x265.
  (Rails' default bookworm base would give much older encoders.) Runs as UID/GID 1000.
  One image; the command picks the role (`./bin/thrust ./bin/rails server` or `./bin/jobs`). The real file is `compose.yaml` in the repo.
- **CI** (`.github/workflows`): on PRs and `main`, Brakeman, bundler-audit, importmap audit, RuboCop, and the tests
  (with ffmpeg + rsync installed, plus the browser tests). On tag `v*` (`make release VERSION=x.y.z`), build and push
  `ghcr.io/pulgamecanica/shrink-my-evil-penguin:{x.y.z,x.y,latest}`.
- **Coolify on mini:** one Docker Compose resource with [`compose.yaml`](compose.yaml): `web` (Puma, 1 CPU, 512 MB,
  never mounts `/data`) and `worker` (Solid Queue + ffmpeg, CPU/RAM capped, `/data` via the NFS automount with
  `rslave` propagation, `/scratch` on the SSD). No public domain: LAN/Tailscale only. Variables: [`.env.example`](.env.example).
- Commits: conventional commits, no attribution lines, never secrets.

---

## 13. Build order
1. ✅ **Skeleton:** Rails 8 + daisyUI, SQLite primary/queue/cable, auth + first-user-is-admin + setup token,
   onboarding over the settings pages, `Config`, integrations with Test buttons, presets, Health page,
   Dockerfile, compose, CI → ghcr.
2. ✅ **Scanner + Library browser**, then matching to Radarr/Sonarr/qBittorrent/Seerr.
3. ✅ **Plan shrink** with the per-file preflight report.
4. ✅ **Prepare pipeline** up to `ready` (all profiles; nothing in the library changes).
5. ✅ **Swap in:** recheck → untrack → swap → release → refresh → audit.
6. **First real swap** on one throwaway title (*Pom Poko*), then check: the Seerr request survives Seerr's availability
   sync, Jellyfin keeps the item id and watched state, the space comes back.
7. **First deploy** on mini (Coolify), then tune `SMEP_ENCODE_SLOTS` / `mem_limit` after watching a real encode.

## 14. Open items
- mini's RAM headroom: start with 1 encode slot and `mem_limit: 4g`; raise after watching a real encode.
- Scratch is per machine: a shrink is always cleaned up by the machine (database) that ran it.
- Real swap not yet confirmed against the live Radarr/Sonarr/qBittorrent/Jellyfin (step 6).
