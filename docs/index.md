# ShrinkMyEvilPenguin 🐧

A self-hosted app that **improves your media library**: it makes your files smaller, without ever breaking what
Jellyfin, Radarr, Sonarr and qBittorrent expect.

- **Shrink**: drop audio and subtitle tracks nobody uses (keeping your languages, the film's original language and
  forced subtitles), strip metadata, re-encode video to HEVC or AV1.
- **Replace**: you already have a smaller copy on your computer? Upload it; it's checked, compared side by side with
  the current file, and swapped in.
- **Get the space back for real**: after a verified swap the title leaves Radarr (or its episodes are unmonitored in
  Sonarr) and the old torrent is deleted with its files. A file hardlinked to a seeding torrent otherwise frees nothing.
- **Never break the library**: everything is prepared and verified before anything changes; the swap is one atomic
  rename; anything unexpected stops and waits for you.

```mermaid
flowchart LR
    L["Library<br/>(sorted by size)"] -->|select| S["Shrink"]
    L -->|select one| R["Replace"]
    S --> READY(["ready to swap"])
    R --> READY
    READY -->|"Swap in (or auto-swap)"| A["untrack · swap · delete torrent · refresh · audit"]
    A --> OK(["sound ✓"])
```

## Where to go next

| I want to… | Read |
|---|---|
| Install it on my homelab (Coolify or plain Docker) | [Install](install.md) |
| Shrink or replace files day to day | [Using it](usage.md) |
| Understand exactly what happens to a file | [How a file changes](pipeline.md) |
| Change settings or set them by environment | [Configuration](configuration.md) |
| Fix something that looks stuck or slow | [Troubleshooting](troubleshooting.md) |
| Work on the code | [Development](development.md) |
| See what's planned | [Roadmap](roadmap.md) |
