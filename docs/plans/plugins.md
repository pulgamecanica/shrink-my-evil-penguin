# Plan: themes, tools and plugins

Not built yet. The order is in [Phases](#phases).

## What the app is

**ShrinkMyEvilPenguin improves your media library**: it makes your files smaller, makes them better, and lets you
fix what's wrong with them, safely.

- **Smaller**: Shrink (re-encode, drop tracks nobody uses) and Replace (swap in a smaller copy you have). The core,
  and the reason the app exists; they stay core.
- **Better**: Subtitle Studio (watch, compare, retime and edit subtitles frame by frame), subtitles carried over on
  replace, clean names, language tags fixed; later, quality stats per title.
- **Helped**: the Assistant, a chat (on the phone too) that finds space to free, explains what's going on, and
  proposes subtitle fixes from what you tell it. It proposes; you apply.
- **Yours**: themes and widgets for everyone, chosen by the admin, adjustable per user.

The Library stays the starting point for all of it: select a title → Shrink, Replace, or open it in Subtitle Studio.

## Decisions

| Question | Decision |
|---|---|
| Who installs plugins | **Admin only.** Enabled plugins are available to every user. |
| Themes | **The admin sets the default for everyone; each user can pick another** (or follow the default). |
| Sources | **Zip and git**, git pinned to a tag + commit sha. |
| Official plugins | Developed in this repo under `plugins/`, released by CI. |
| Is Shrink a plugin? | **No.** Shrink and Replace stay core; everything presents the same way (Tools). |
| Phones | A plugin can declare it's desktop-only; the app then blocks it on small screens with a message. |

## Three layers

1. **Themes**: look only. Design variables + CSS for the universal UI blocks. They apply to the core and to every plugin.
2. **Tools**: features with their own pages, a menu entry, settings. Core tools: Library, Shrink, Replace, Health.
   Plugin tools: Subtitle Studio, the Assistant, a speed wall… Same shell, same menu, same look.
3. **Capabilities**: what a plugin may read or do (telemetry, play video from Jellyfin, read/write subtitles,
   frames). Requested in the manifest, granted by the admin, enforced by the server.

**Why Shrink/Replace stay core**: they're the only parts that delete torrents, untrack titles and rename library
files. As plugins, the plugin system would have to hand out exactly those powers. What becomes pluggable around them
is safe **data** (encoder profiles, preset packs) and **views**.

## Universal UI blocks

- A small, versioned set of building blocks, the contract between the app, themes and plugins:
  `shell` · `page` · `panel` · `toolbar` · `table` · `row` · `status` · `badge` · `field` · `modal` · `progress` ·
  `steps` · `empty` · `video-stage` · `timeline`.
- Marked in the HTML with `data-ui="panel"` (plus `data-ui-state="error"` …) next to today's daisyUI classes.
  **`data-ui` names are the stable API**; daisyUI class names are an implementation detail.
- **Design variables**: daisyUI's CSS custom properties plus ours (spacing, radius, motion speed, chart palette).
  A theme is mostly variable values plus optional CSS against `data-ui` hooks.
- **Plugin SDK stylesheet** `smep-ui.css`: the same blocks for plugin frames. The host sends the active theme's
  variables into every plugin frame (and again when the user switches theme), so plugins always match.
- Today's look becomes the **Default** theme: `data-ui` added to the existing partials, colours/radii moved into
  variables. No rewrite of the views.
- Tailwind compiles at image build, so themes don't add Tailwind classes: variables and plain CSS.

## Package format

```json
{
  "id": "subtitle-studio", "name": "Subtitle Studio", "version": "0.3.0", "requires": ">= 0.8",
  "kind": "tool",
  "platforms": ["desktop"],
  "tool": { "menu": "Subtitles", "entry": "index.html", "icon": "captions" },
  "widgets": [ { "slot": "corner", "entry": "dot.html" } ],
  "capabilities": [ "jellyfin.play", "subtitles.read", "subtitles.write", "media.frames", "media.waveform" ]
}
```

- `kind`: `theme` | `widget` | `tool` | `data`.
- Stored in `storage/plugins/<id>/<version>/`; every version is kept, so rollback switches the active version.
- Installing shows the requested capabilities; the admin grants them and can revoke them later.

## Running plugin code safely

- All plugin UI runs in `<iframe sandbox="allow-scripts">`, never `allow-same-origin`: no cookies, no direct calls
  to the app or Jellyfin.
- **The bridge**: a small core script talks to the frame with `postMessage`. A plugin asks
  `bridge.call("subtitles.read", …)`; the host forwards it with a plugin-scoped token; the server checks the grant.
- Writes go through core jobs with the pipeline's care: preview, backup, atomic rename, history, undo.
- A Content-Security-Policy is added first (there is none today). WebAssembly is allowed in plugin frames only.
- Slots: `corner` (a dot), `nav`, `panel`, `background` (full screen, behind the content, `pointer-events: none`),
  `page`. Widgets pause when the tab is hidden, cap their frame rate, honour reduced motion and an
  "animations off" switch per user.

## Capabilities (first set)

| Capability | Gives |
|---|---|
| `telemetry` | live transfer speed, network, workers, lanes, connections, free space (worker samples every ~2 s) |
| `jellyfin.browse` | search items, details, posters, through a curated proxy (the plugin never sees the API key) |
| `jellyfin.play` | short-lived stream URL for an item, subtitle streams, trickplay images |
| `media.frames` | frame thumbnails at given times (ffmpeg on the worker, cached) |
| `media.waveform` | audio peaks for a time range |
| `subtitles.read` | tracks (embedded + sidecar) and cues as JSON |
| `subtitles.write` | save a subtitle file as a sidecar, with history |

Jellyfin is a **core capability provider**, not a plugin passing its raw API through (that would give any plugin
admin over Jellyfin). Radarr/qBittorrent read-only providers can follow the same way.

## Subtitle Studio (official plugin, desktop only)

- **Left**: the video (from Jellyfin), play/pause, frame-by-frame steps, loop the current cue, 0.25–2× speed, a frame
  strip, the audio waveform with cue blocks you can drag.
- **Right**: every subtitle track side by side, one column per language; the current cue white and centred, earlier
  cues flowing up, later ones down, all in sync with the video.
- **Bottom**: a timeline with each track's cues as blocks: drag edges to retime, drag blocks to move.
- **Editing**: text, split/merge, shift one cue / a range / everything, two-point sync (fixes 23.976 ↔ 25 fps drift),
  trim, copy timings from another language. Live checks: overlaps, reading speed, line length, empty cues.
- **Preview** on the video plus a diff; **Apply** writes a sidecar next to the movie in Jellyfin's naming
  (`Movie (Year).en.srt`, `.en.forced.srt`), never rewriting the video; previous versions kept; Jellyfin refreshed.
- Text formats: SRT, WebVTT, ASS. Image subtitles (PGS/VobSub) shown, not edited.
- On replace, the old file's subtitles can be extracted as sidecars before the swap (same cut only).

## Assistant (official plugin, phone + desktop)

A chat with the AI models you choose that knows your library and uses the app's own tools.

- "I need 300 GB." → a plan card; **Review plan** opens the normal Plan shrink page.
- "Why is Dune stuck?" → reads status, timeline, health.
- "This line is late, it's said right after the explosion around 1:02." → looks at speech segments, proposes a new
  timing as a pending change in Subtitle Studio.
- "What can I improve?" → untagged audio, missing subtitle languages, drift between tracks, oversized files.

**It proposes, you apply**: its tools only read or create drafts (a draft shrink, a subtitle change set). No tool can
swap, untrack or delete; that's enforced by which tools exist, not by the prompt.

**Providers**: Anthropic, OpenAI, Gemini, OpenRouter and anything OpenAI-compatible (Ollama, LM Studio, vLLM…).
Keys made only for this app; limits live at the provider. Two adapters: Anthropic (official `anthropic` gem) and
OpenAI-compatible (official `openai` gem with a base URL). The tool registry is written once.

**Routes**: per action (`chat`, `space`, `status`, `subtitle_timing`, `opportunities`, `vision`) an ordered list of
models from any provider; the next is tried only when a call fails; the chat says which model answered. Images per
action, with "image fallback" to the next model that can take images.

**Agents**: name, system prompt, allowed tools, routes. Defaults shipped (Space helper, Status explainer, Subtitle
fixer, Opportunity finder, Assistant); all editable, versioned, "reset to default"; plugin updates never overwrite
your edits.

**MCP**: the same tool registry is also served as an MCP endpoint for MCP clients on your network.

**Privacy**: titles, sizes, tracks, status, subtitle text (and frames if enabled) are sent to the chosen provider,
never the video. A route can be local-only.

## Releases

- `plugins/<id>/` in this repo, each with its own version. The default theme is `plugins/default-theme`.
- Per plugin: a release `plugin-<id>-v<version>` with the zip and its sha256 when its version changes.
- With every app release: `official-plugins-<appver>.zip` and `plugins-index.json` (id, version, sha256, URL); the
  Plugins page installs and updates official plugins from that index.
- The default theme is also baked into the image (fresh installs, offline boxes, safe mode).

## Safety net

- **Safe mode**: `/?safe=1` or `SMEP_SAFE_MODE=1` renders the core UI with no plugin CSS/JS. The Plugins page always
  renders in safe mode.
- **Rollback** per plugin to any kept version; per user "back to the default theme"; admin "reset everyone".
- **Auto-fallback**: a newly activated theme or plugin must load cleanly within seconds, or it's switched back.
- `bin/rails plugins:disable_all` for the worst case. Updates are pulled by the app and applied by an admin; a plugin
  never updates its own code.

## Development

- Point a plugin at a local folder; it live-reloads.
- A playground page: every slot and block, fake telemetry (fast, slow, stalled, offline), a sample movie.
- `bin/rails plugins:new NAME --kind tool` scaffolds one.

## Phases

| Phase | What |
|---|---|
| 1 | Universal blocks and variables on today's views; themes (zip + git), admin default + user choice, versions, safe mode, CSP; Default theme as a plugin, baked in |
| 2 | Telemetry, the bridge, sandboxed widgets in slots; a speed dot / waves widget |
| 3 | Tools: menu, shell, `smep-ui.css`; Library, Shrink, Replace shown as core tools |
| 4 | Releases: per-plugin releases, app bundle + index, installs/updates from the index |
| 5 | Capabilities: Jellyfin browse/play, frames, waveform, subtitles read/write |
| 6 | Subtitle Studio |
| 7 | Tool registry, providers + routes + agents, the Assistant, the same tools as MCP |

## Open questions

1. Subtitle file names: `.en.srt` (2-letter) or `.eng.srt`? Jellyfin reads both.
2. Speech-to-text on the worker's CPU, or waveform only?
3. MCP: local network only, or also over Tailscale?
