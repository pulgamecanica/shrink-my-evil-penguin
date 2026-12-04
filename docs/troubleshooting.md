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

## "This machine no longer holds the lock"

Each file is locked while it's being shrunk, so two shrinks never work on it at once. This message means the lock
now names someone else, usually the same shrink under an older host name after a redeploy. Your options:

- **Restart**: deletes the result so far and runs every step again. A stale lock (one held by this shrink or by a
  shrink that's no longer active) is taken back; a lock held by another active shrink is left alone.
- **Cancel**: drops it; the library is untouched and a stale lock is removed.
- Many at once: tick them under *Needs attention* (or **All**), pick *Cancel selected* or *Restart selected from
  scratch*, then **Apply**.

If the library file is gone, the restart ends as *file changed* and nothing is touched.

## "Last scan failed" / "scan skipped"

- *last scan failed*: the latest scan run failed; hover it for the reason. **Rescan** when the cause is fixed.
- *scan skipped: the media disk is offline*: see *Waiting for storage*.
- *Scan queued, waiting for the worker* for minutes: the worker container isn't running or is busy; see Health.

## The interface works but nothing happens

The worker isn't running. Health shows *No report since …*. In Coolify, check the worker container's log.
After a redeploy, the worker starts only once `web` is healthy.

## Deleting shrinks

**Cancel** stops a shrink and keeps its row in history. To remove rows for good, use the Rails console in the
**worker** container (it has the scratch and media mounts):

```sh
docker compose exec worker bin/rails console   # Coolify: worker → Terminal → bin/rails console
```

Only delete **finished** shrinks (done, kept original, file changed, cancelled): their cleanup has already run.
Cancel an active one first and wait until it shows *cancelled*. Never delete a shrink that is mid-swap
(recheck → audit): its row is the only record of what was changed in the library.

### Examples

See what's there first (`make shrinks` does the same outside the console):

```ruby
Shrink.group(:status).count
# => {"done"=>12, "cancelled"=>3, "needs_attention"=>1}
```

Delete one shrink by id (the number in its URL, `/shrinks/42`):

```ruby
s = Shrink.find(42)
s.status.in?(Shrink::FINISHED) or raise "cancel it first"
FileUtils.rm_f(s.log_path)
s.destroy
```

Delete every cancelled shrink:

```ruby
Shrink.where(status: "cancelled").find_each { FileUtils.rm_f(_1.log_path); _1.destroy }
```

Clear all finished history older than 30 days:

```ruby
Shrink.where(status: Shrink::FINISHED).where(finished_at: ...30.days.ago)
      .find_each { FileUtils.rm_f(_1.log_path); _1.destroy }
```

Delete a whole operation (the batch you confirmed) and its shrinks, once they've all finished:

```ruby
op = Operation.find(7)
op.shrinks.active.none? or raise "some shrinks are still active"
op.shrinks.each { FileUtils.rm_f(_1.log_path) }
op.destroy
```

A shrink in *needs attention* with a **Cancel** button: cancel it in the UI (or use **Restart** to try it again
from scratch), then delete it as above. No
**Cancel** button means it's already past recheck and the library may have changed: **Retry** it to the end instead
of deleting it.

Its events go with it. The library file is never touched by any of this.
