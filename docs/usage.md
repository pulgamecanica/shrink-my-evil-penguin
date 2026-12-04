# Using it

## Library

The home page lists your libraries like `ncdu`: folders and files **sorted by size**, with codec and resolution,
audio languages (green kept, amber removed by your default preset, **bold** the original language), subtitles, and
which services know the file (Radarr/Sonarr, a seeding torrent in qBittorrent, who requested it in Seerr).

| Key | Does |
|---|---|
| `↑` `↓` / `j` `k` | move |
| `space` | select (the selection survives moving between folders) |
| `enter` / `→` | open a folder |
| `backspace` / `←` | up |
| `esc` | clear the selection |
| `p` | plan a shrink of the selection |
| `r` | replace the file under the cursor |

The scan status next to **Rescan** shows what the worker is really doing: *queued*, *scanning*, *linking to
Radarr, Sonarr, qBittorrent and Seerr*, or when it last finished.

## Shrink

1. Select files → **Plan shrink →**.
2. Pick a preset and override anything for this run. The plan shows, per file, every track kept or dropped and why,
   the estimated size, and what will happen in Radarr/Sonarr/qBittorrent/Seerr. Nothing has changed yet.
3. **Start shrinking**. Each file is copied to scratch, encoded, verified (duration, streams, a full decode, minimum
   gain) and copied back next to the library. The library itself is untouched.
4. It waits as **ready to swap**, unless *auto-swap* is on (Settings → System).

## Replace

For when you already have a smaller copy of a title on your computer.

1. Select **one** file → **Replace…** (or hover a file → *replace…*, or `r`).
2. Pick the file from your computer. It uploads in 32 MB chunks; if the connection drops or you close the tab, pick
   the same file again and it continues where it stopped.
3. *Rename like Radarr/Sonarr would* (on by default): the quality part of the name follows the new file,
   e.g. `Dune (1984) Remux-1080p` → `Dune (1984) Bluray-1080p`.
4. The worker checks it (readable, has video, decodes all the way through) and copies it next to the library.
5. The shrink page shows **old vs new**: size, video, running time, audio, subtitles and the file name, with
   warnings when the running times differ by more than 2 minutes or the new file isn't smaller.

Any video container is accepted. Another container (`.mp4` instead of `.mkv`) or another name means a new path:
Jellyfin will probably show it as a new item (watched state may not carry over); the page warns you before you swap.

!!! note
    The new file is used exactly as uploaded. If it has no subtitles inside (many small releases don't),
    the replaced title has none either.

## Subtitles

Hover a file → *subtitles…* to open it in the [Subtitle Studio](subtitle-studio.md): watch the video with every
subtitle track side by side, fix text and timings, and save the result as a subtitle file next to the video. The video
itself is never changed.

## Swap in

**Swap in** (or **Swap all**) is the point of no return, the same for shrinks and replaces:

1. **recheck**: the library file is still exactly the one that was planned.
2. **untrack**: Radarr removes the movie (files kept, import exclusion added); Sonarr unmonitors the episodes.
3. **swap**: one atomic rename onto the library path.
4. **release**: the torrent holding the old file is deleted with its files: that's what frees the space.
5. **refresh**: Jellyfin is told about the change.
6. **audit**: everything is checked once more → **sound ✓**.

## Statuses

| You see | Meaning |
|---|---|
| **queued** | waiting for a free slot in its lane; the row says how many are ahead |
| **running** | live progress, speed and ETA; if updates stop, it says *no progress for …* instead |
| **ready to swap** | verified result waiting for **Swap in** |
| **needs attention** | something must be looked at; the message says what. **Retry** re-runs that step |
| **waiting for storage** | the media server isn't answering; it retries every minute |
| **file changed** | Radarr/Sonarr replaced the file meanwhile; nothing was touched |
| **kept original** | the result wasn't smaller enough (preset minimum); nothing was touched |
| **sound ✓** | swapped, untracked, torrent gone, audit clean |

Connection errors with Radarr, Sonarr, qBittorrent or Jellyfin are retried automatically (5 times, waiting longer
each time); the row says *retrying automatically* meanwhile.
