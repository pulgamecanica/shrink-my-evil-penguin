# Development

```sh
make ruby      # once: install the Ruby from .ruby-version
make setup     # gems + databases
make nfs-dev   # once: mount the media server at /data over Tailscale
make dev       # web + Tailwind + the job worker → http://localhost:3000
make docs      # this documentation, live, at http://localhost:8000
```

`make` lists every target:

| Area | Targets |
|---|---|
| Everyday | `dev`, `console`, `scan`, `health`, `shrinks` |
| Quality | `test`, `test-system` (headless Chrome), `lint`, `security`, `check` (all of it, like CI) |
| Docker | `image`, `up` / `down` / `logs` (the production image locally on :3999), `release VERSION=…` |
| Storage | `nfs-server`, `nfs-prod`, `nfs-dev` |
| Docs | `docs` |

## Things worth knowing

- **Restart `make dev` after adding a folder under `app/` or a recurring task.** Code in existing folders reloads by
  itself; new folders and schedules are only picked up at boot.
- **Two machines at once are safe**: a lock on the media disk (`/data/.smep/locks/<inode>`) stops two workers from
  touching the same file.
- **The pipeline tests run the real thing** (ffmpeg + rsync on a generated movie). Without ffmpeg they're skipped.
- **Code explains itself**: comments only for a *why* the code can't show.
- **Commits**: conventional commits, no secrets (`.env` is ignored; `.env.example` lists every variable).

## Layout

```
app/models/    config (env → db → defaults), plan (track plan, pure), ffmpeg_command, library_scan,
               library_match, torrents, arr_naming, probe (short commands), runner (long commands)
app/stages/    one class per pipeline step: preflight fetch import encode verify return
               recheck untrack swap release refresh audit
app/checks/    one class per health check
app/clients/   api_client (Net::HTTP, timeouts) + radarr sonarr qbittorrent seerr jellyfin
app/jobs/      advance_shrink cleanup_shrink sweep_shrinks scan_library match_operation run_health_checks
```

Design decisions and their reasons: [SPEC.md](https://github.com/pulgamecanica/shrink-my-evil-penguin/blob/main/SPEC.md).

## Releases

Every push to `main` publishes `ghcr.io/pulgamecanica/shrink-my-evil-penguin:latest` (and `:sha-<commit>`) and
deploys it on Coolify (see [Install → Updates](install.md#updates)).
`make release VERSION=x.y.z` tags and pushes; that also publishes `:x.y.z` and `:x.y`. The documentation is published to GitHub Pages from the
`gh-pages` branch on every push to `main` that touches `docs/` or `mkdocs.yml`.
