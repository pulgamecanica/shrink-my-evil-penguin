# Shrink and Replace: how a file gets smaller

There are two ways to make a library file smaller. Both end in the **same apply phase**, so the result in Radarr, Sonarr,
qBittorrent and Jellyfin is the same either way.

| | **Shrink** | **Replace** |
|---|---|---|
| You have | a big file in the library | a big file in the library **and** a smaller copy on your computer |
| The new file comes from | the worker re-encoding the original | your browser uploading it |
| Start from | Library → select → **Plan shrink →** | Library → select **one** file → **Replace…** (or hover → *replace…*, or `r`) |
| Settings | a preset (languages, codec, CRF, minimum gain) | none: you bring the file |

Design background: [SPEC.md](https://github.com/pulgamecanica/shrink-my-evil-penguin/blob/main/SPEC.md), section 8.

## The big picture

```mermaid
flowchart LR
    subgraph shrink["Shrink: prepare"]
        direction LR
        P1["preflight"] --> F["fetch"] --> E["encode"] --> V["verify"] --> R1["return"]
    end
    subgraph replace["Replace: prepare"]
        direction LR
        U["upload<br/>(browser → app)"] --> P2["preflight"] --> I["import"] --> R2["return"]
    end
    R1 --> READY(["ready to swap<br/>(waits for you)"])
    R2 --> READY
    subgraph apply["Apply: shared, the point of no return"]
        direction LR
        RC["recheck"] --> UT["untrack"] --> SW["swap"] --> RL["release"] --> RF["refresh"] --> AU["audit"]
    end
    READY -- "Swap in" --> RC
    AU --> DONE(["sound ✓"])

    classDef shared fill:#2b4a6f,stroke:#7fb2ff,color:#fff
    class P1,P2,R1,R2,RC,UT,SW,RL,RF,AU shared
```

Stages in blue are **the same code** in both processes. Only the middle of the prepare phase differs:
a shrink makes its new file with **fetch → encode → verify**, and a replace brings one in with **upload → import**.

## Where the bytes travel

```mermaid
flowchart TB
    laptop["💻 Your computer<br/>(browser)"]
    subgraph forge["🔨 The Forge (runs Coolify)"]
        web["web container<br/>Puma: never mounts /data"]
        storage[("storage volume (SSD)<br/>SQLite + uploads/")]
        worker["worker container<br/>Solid Queue + ffmpeg"]
        scratch[("/scratch (SSD)")]
    end
    subgraph vault["🏛️ The Vault (media server)"]
        data[("/data over NFS<br/>library + .smep/tmp + torrents")]
        services["Radarr · Sonarr · qBittorrent · Jellyfin"]
    end

    laptop -- "Replace: 32 MB chunks" --> web
    web -- "writes the upload" --> storage
    storage -- "Replace: import reads it" --> worker
    data -- "Shrink: fetch (rsync)" --> scratch
    scratch -- "Shrink: encode / verify" --> worker
    worker -- "return (direct writes): result to .smep/tmp" --> data
    worker -- "swap: one atomic rename" --> data
    worker -- "untrack · release · refresh · audit" --> services
```

The web container never touches `/data`, so if the Vault goes away the UI keeps working.
The worker does everything on `/data`, through timeouts (a stuck NFS mount shows as *waiting for storage*, not a freeze).

## Shrink, step by step

```mermaid
sequenceDiagram
    actor You
    participant W as Worker
    participant S as /scratch
    participant D as /data
    You->>W: Plan shrink → Start shrinking
    W->>D: preflight: file unchanged since the scan? take the lock
    W->>S: fetch: rsync the original
    W->>S: encode: ffmpeg with the frozen plan
    W->>S: verify: duration ±1s, streams = plan, full decode, gain ≥ minimum
    W->>D: return: direct-write copy to .smep/tmp/shrink-ID.ext, spot-checked, scratch removed
    W-->>You: ready to swap
```

## Replace, step by step

```mermaid
sequenceDiagram
    actor You
    participant B as Browser
    participant A as Web (app)
    participant St as storage/uploads
    participant W as Worker
    participant D as /data
    You->>B: pick the file (any video container)
    B->>A: POST uploads (name, size, modified)
    A-->>B: token + bytes already received (0, or more when resuming)
    loop every 32 MB chunk
        B->>A: PATCH uploads/token?offset=N
        A->>St: append
        A-->>B: new size (409 + real size if the offset is off)
    end
    B->>A: submit: create the replace
    A->>St: token.part → token/name.ext
    A->>W: queue preflight
    W->>D: preflight: library file unchanged? take the lock, upload still there? new name free?
    W->>St: import: ffprobe, has video, full decode, record old vs new
    W->>D: return: direct-write copy to .smep/tmp/shrink-ID.ext, spot-checked, upload deleted
    W-->>You: ready to swap, with the old-vs-new table
```

- **Resumable upload:** the token comes from the file's name, size and date (and you), so picking the same file again,
  even after closing the tab, continues where it stopped. A Wi-Fi drop just pauses and retries.
- **Space:** an upload is refused if it would leave less than 5 GB free on the app's disk (the databases live there).
- **Leftovers:** uploads nobody turned into a replace are deleted after 2 days (the 5-minute sweep).

## Apply: the shared second half

Pressing **Swap in** (or *Swap all*) runs the same six stages for both:

```mermaid
flowchart LR
    RC["recheck<br/>library file = snapshot?<br/>result present? lock ours?"] --> UT["untrack<br/>Radarr: delete movie, keep files, exclusion<br/>Sonarr: unmonitor episodes"]
    UT --> SW["swap<br/>mv result → library path<br/>(atomic: Jellyfin keeps history)"]
    SW --> RL["release<br/>delete the old torrent + its files<br/>(never one inside the library)"]
    RL --> RF["refresh<br/>tell Jellyfin the file changed"]
    RF --> AU["audit<br/>new inode, 1 link, not in Radarr,<br/>torrent gone → sound ✓"]
```

Swap comes before release: if qBittorrent fails, the library is already right and only the torrent is left to delete.

## Replace with another container (Movie.mp4 → Movie.mkv)

Only a replace can change the container; a shrink always keeps it.

```mermaid
flowchart LR
    PF["preflight<br/>Movie.mkv must not exist yet"] --> SWR["swap<br/>mv result → Movie.mkv<br/>then rm Movie.mp4 (only if still the planned file)<br/>library row → Movie.mkv"]
    SWR --> RLR["release<br/>old torrent deleted, as usual"]
    RLR --> RFR["refresh<br/>Jellyfin: Movie.mp4 Deleted, Movie.mkv Created"]
    RFR --> AUR["audit<br/>also checks Movie.mp4 is gone"]
```

- **Jellyfin will probably treat it as a new item**: watched state and the item id may not carry over. The upload page,
  the old-vs-new table and the Swap in confirmation all say so.
- Radarr/Sonarr don't care: the title is untracked before the swap anyway.
- The new name is in place before the old one is removed, so the library is never missing the movie. The library row
  follows the file in the same step, so a scan in between doesn't lose it or count it twice.

## What's shared, what's not

| Part | Shrink | Replace |
|---|---|---|
| **preflight** (lock on the file's inode, snapshot) | ✓ + checks scratch space | ✓ + checks the upload is still there (and a new name is free) |
| Making the new file | fetch → encode (cpu lane, slow) | upload from the browser |
| Checking the new file | **verify**: duration ±1s, streams match the plan, full decode, *minimum gain or the original is kept* | **import**: readable, has video, full decode. Running time off by more than 2 min or not smaller → **warning** on the page; you decide |
| **return** (copy to `.smep/tmp`, then rename) | ✓ from scratch | ✓ from the upload, which is then deleted |
| Waits as *ready* | unless **auto-swap** is on | the same |
| **recheck → untrack → swap → release → refresh → audit** | ✓ | ✓ the same code |
| Same path | always (encode keeps the container) | yes for the same container; **another container renames** the file (see below) |
| Statuses, Retry, Cancel, timeline, log | ✓ | ✓ the same |
| One active job per file (database rule) | ✓ | ✓ a file can't be shrunk and replaced at once |

In code, a replace is a `Shrink` row with `replacement_path` set: `Shrink#stages` picks
`preflight import return` instead of `preflight fetch encode verify return`, and `output_path` points at the upload
instead of `scratch/out.ext`. Everything after that is shared.

## Statuses (both)

```mermaid
stateDiagram-v2
    [*] --> queued
    queued --> running
    running --> queued: stage done, next stage
    running --> waiting_storage: NFS not answering
    waiting_storage --> running: retried every minute
    running --> needs_attention: a problem to look at
    needs_attention --> queued: Retry
    running --> ready: prepare finished
    ready --> queued: Swap in
    running --> done: audit finished
    running --> stale: the library file changed
    running --> no_gain: shrink only, not small enough
    queued --> cancelled: Cancel (until recheck)
    ready --> cancelled: Cancel
    needs_attention --> cancelled: Cancel (until recheck)
    done --> [*]
    stale --> [*]
    no_gain --> [*]
    cancelled --> [*]
```

**Cancel**, **stale** and **no gain** clean up the same way for both: scratch, the result in `.smep/tmp`, the upload
and the lock are removed. The library file is never touched before **swap**.
