# Troubleshooting

Start with the **Health** page: every failing check says how to fix it. Then the shrink's own page: its timeline and
log say what each step did.

## A copy is slow

The copy to the media disk writes each block straight to the server, so the speed shown is what really arrives.
If it's slow, the network is:

- **The worker isn't on the media server's network** (e.g. a laptop away from home, over Tailscale): everything goes
  through the internet and the home connection's download.
- **qBittorrent is downloading at the same time** on the media server: it fills the line and the copy gets what's
  left, with long delays. Its alternative speed limit (the turtle) helps while copies run.
- **Wi-Fi on either end.** A wired worker host next to the media server is the comfortable setup.

A copy that loses the connection resumes its partial file on the next try.

## It says "no progress for …"

A running step normally reports every few seconds. When updates stop, the row stops showing its last speed and ETA
and says how long it's been quiet instead. Short quiet periods are normal (ffprobe on a big file, a slow API).
Longer than 10 minutes: the step is stopped as *waiting for storage* and retried every minute.

## Waiting for storage

The media server didn't answer (NFS). Check the mount on the worker host (`ls /mnt/yoga-media`), the server, and the
sentinel file. Nothing is lost; the step runs again when storage is back.

## A replace or shrink stops at "release"

Release deletes the torrent that holds the old file. It only deletes a torrent once it has proven (by inode) that the
torrent holds that file, and never one whose files are inside the library. A message like *Refusing to delete torrent …*
means it found such a torrent and stopped for you: check it in qBittorrent, then **Retry**.

Torrents without metadata (stopped before downloading anything) have no files and are ignored.

## "Last scan failed" / "scan skipped"

- *last scan failed*: the latest scan run failed; hover it for the reason. **Rescan** when the cause is fixed.
- *scan skipped: the media disk is offline*: see *Waiting for storage*.
- *Scan queued, waiting for the worker* for minutes: the worker container isn't running or is busy; see Health.

## The interface works but nothing happens

The worker isn't running. Health shows *No report since …*. In Coolify, check the worker container's log.
After a redeploy, the worker starts only once `web` is healthy.
