# Roadmap

## Next, for Replace

- **Keep subtitles from the old file**: the tracks your preset keeps, extracted as sidecar files (`Movie.en.srt`)
  before the swap, when the old and new files are the same cut (running times within ~2 s).
- **Fix audio language tags**: uploads with untagged audio ("und") get the old file's language.
- **Rename finished files** like Radarr would, for titles replaced before names followed the new quality.
- **ETA from recent speed** instead of the average since the copy started.

## Then: themes, tools and plugins

The full plan, with its decisions and phases: [Themes, tools and plugins](plans/plugins.md).

1. Universal UI blocks and themes (the current look becomes the Default theme).
2. Live telemetry and widgets (speed dot, background waves).
3. Tools: Library, Shrink, Replace and plugin tools in one menu.
4. Plugin releases from this repo.
5. Capabilities: Jellyfin playback, frames, waveform, subtitle files.
6. **Subtitle Studio**: frame-by-frame subtitle editing with every language side by side.
7. **Assistant**: a chat (phone too) using Claude, OpenAI, Gemini, OpenRouter or local models, with ordered fallback
   per action, editable agents, and the same tools as an MCP server. It proposes; you apply.
