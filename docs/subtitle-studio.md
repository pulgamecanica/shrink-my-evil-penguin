# Subtitle Studio

Watch, compare, retime and edit subtitles next to the video, then save them as subtitle files Jellyfin picks up.
The video file is never modified.

## Overview

The Studio opens one movie or episode with its video and every subtitle track you choose, side by side. You fix
text and timings for one track at a time while the others stay visible as references, for example to copy timings
from a language that is already in sync.

Saving writes a separate subtitle file (a *sidecar*) next to the video, which Jellyfin lists as another subtitle
option. Every save is kept, so you can always go back.

The Studio needs a screen at least 1280 px wide. On phones and small windows it shows a message instead; the rest of
the app keeps working there.

## Opening the Studio

Click **Subtitles** in the top bar. The Studio's home lists your **Recent** titles and your **Projects**: every movie
or series you have opened or saved subtitles for, as folders (a series folder holds its episodes). Search a movie or
episode by name to open something new. You can also hover a file in the **Library** and click **subtitles…**.

The first time a file is opened, Jellyfin pulls every text subtitle track out of it (it reads the file on its own
disk, so a movie usually takes a minute or two); the page shows what it is waiting for. The editor opens as soon as
the subtitles are in; the audio waveform is drawn right after, also through Jellyfin. Everything is kept in the
app's storage, so later visits open instantly. If the file changes (a shrink, an upgrade), it is read again. Without
Jellyfin, the worker reads the whole file over the network itself, which is much slower.

The video comes from Jellyfin, which converts it on the fly so any browser can play it. Without Jellyfin, or for a
file Jellyfin doesn't know yet, subtitles can still be edited and saved, just without the picture.

## Tracks

The track tabs sit right above the subtitle columns and list every track: the ones inside the video file, the
subtitle files next to it (.srt, .vtt, .ass, .ssa, .smi, .sub, and .sup or .idx pictures) and the ones Jellyfin keeps in
its own folder, such as those its plugins download. Saving one of Jellyfin's, a .smi or a .sub creates a new .srt next to
the video. Each visible track gets its own column and its own row on the timeline; there is no limit.
With many tracks the tabs scroll sideways.

- **Click a track** (its tab or its column title) to make it the track you edit. Exactly one track is edited at a
  time; it is marked with a pencil and a coloured outline. Every other track is read-only. Switching keeps your unsaved
  changes on the previous track.
- **Eye button** hides or shows that track's column and timeline row. Hidden tracks stay loaded; they collapse to a
  thin tab at the right edge of the columns that you can click to bring back.
- **Tracks** (left of the tabs) folds the tab row away. Folded, you switch tracks by clicking a column title.
- **+ Track** opens a window to show a track from the video file that isn't shown yet, **import a file** from your
  computer (.srt, .vtt, .ass), or start a **new empty track** in a language you pick. Imported and new tracks only
  exist in the browser until you save them. Press Esc or click outside to close the window.
- **Resize columns** by dragging the grip between two columns. Columns are never narrower than 180 px.
- **Picture subtitles** (PGS, VobSub) are images, not text: they are listed but can't be shown or edited.

Which tracks are shown, their widths, the track you edit, the zoom and the step are remembered per title in this
browser.

The columns always end where the video and cue panel end: long tracks scroll inside their column, centred on the cue
at the playhead.

## Player

The subtitle drawn over the video is always the track you are editing, so you see changes immediately.

- **Play / pause** (Space). **L** plays, and pressed again speeds up; **K** pauses; **J** jumps back 5 seconds.
- **Step back / forward** (**,** and **.**) moves the playhead by the *Step* chosen on the timeline: one frame by
  default, for setting timings precisely.
- **Loop cue** replays the cue at the playhead over and over until you turn it off.
- **Speed** cycles 0.25×, 0.5×, 1×, 1.5× and 2×.
- **Playhead time** shows hours:minutes:seconds.milliseconds. Type a time and press Enter to jump there.

## Editing cues

A cue is one subtitle: a start time, an end time and one or two lines of text. The cue panel under the video edits the
cue at the playhead. Click a cue in a column (or a block on the timeline) to jump to it.

- **Start / End**: type a time, or press **[** and **]** to set the start or end to the playhead.
- **Text**: up to two lines. Line breaks and tags such as `<i>` are kept. **T** jumps into the text, **Esc** leaves
  it so shortcuts work again.
- **Split** (Enter) cuts the cue in two at the playhead. If you are typing, the text is split at the cursor; otherwise
  at the line break, or in the middle.
- **Merge next** (M) joins the cue with the following one: start of this one, end of the next, both texts.
- **New cue** (N) adds an empty two-second cue at the playhead, shorter if the next cue is close.
- **Delete** (Delete key) removes the cue at the playhead.
- **Shift…** moves this cue, this cue and every later one, or the whole track by an amount of seconds (negative =
  earlier). **Two-point sync** fixes a track that drifts (for example 23.976 vs 25 fps): give the numbers of two cues
  far apart and the time each should really start; everything is stretched to fit.
- **Copy timing from…** takes start and end times from another loaded track: for this cue (from the cue that overlaps
  it most) or for every cue, matched by order.
- **Undo / redo** (Ctrl+Z, Ctrl+Shift+Z) cover every change since the page was opened.

## Checks and problems

Every cue of the track you edit is checked as you type. The header counts the cues with problems; click the count to
step through them. Problem cues are marked in the column (a red or yellow edge) and on the timeline.

| Check | Fine | Warning | Error |
|---|---|---|---|
| Reading speed (characters per second) | up to 17 | 17 to 21 | over 21 |
| Longest line | up to 42 characters | | over 42 |
| Gap to the next cue | 2 frames or more | under 2 frames | overlapping |
| Text | | | empty |

## Timeline

The timeline shows the audio waveform (speech shows as tall bars, which makes it easy to see where lines start) and
one row of cue blocks per visible track.

- **Playhead**: the black triangle on the coloured line. Grab it and drag to scrub; the video and the subtitle follow.
  Focus it with Tab and use the arrow keys to move it by the chosen Step (Shift moves 10 steps).
- **Ruler**: click to jump the playhead there, or press and drag along it to scrub. Clicking the waveform does the same.
- **Zoom** sets how much of the movie is visible: 2 s, 5 s, 10 s, 20 s, 1 min, 5 min or 15 min. Use − and +, the menu,
  or Ctrl + mouse wheel. Zooming keeps the playhead at the same place on screen. Shift + wheel scrolls sideways.
- **Step** sets how far one press moves the playhead: 1 frame, 0.1 s, 1 s, 5 s, or 1 cue (jumps to the start of the
  previous / next cue).
- **Blocks**: on the track you edit, drag a block to move the cue, or drag its left or right edge to change its start
  or end. Read-only tracks can't be dragged; clicking a block jumps to it. Red blocks have an error, yellow ones a
  warning, the outlined block is the cue at the playhead.

## Saving and versions

The header counts unsaved changes. Nothing is written until you press **Save** (Ctrl+S).

- Save writes the edited track as a sidecar next to the video, named the way Jellyfin expects:
  `Movie (Year).en.srt`, or `Movie (Year).en.forced.srt` for forced subtitles. Editing a track that is inside the
  video saves it as a new sidecar (the track inside the video stays as it was); if that name is taken, a number is
  added (`Movie (Year).en.2.srt`). Editing an existing sidecar overwrites that file.
- The worker writes the file in one step (a temporary file, then a rename), so Jellyfin never sees half a file. Then
  Jellyfin is asked to refresh the title.
- **Versions** lists every save of the track, with when and who saved it. Before the first save over an existing
  file, the file as it was is kept as a version too. **Load** puts a version in the editor; Save writes it back.
- Leaving the page with unsaved changes asks first.

## Keyboard shortcuts

Shortcuts work whenever you are not typing in a field (Esc leaves a field). Press **?** to open these docs.

| Key | Action |
|---|---|
| Space | play / pause |
| J / K / L | back 5 s / pause / play (again: faster) |
| , and . | step back / forward |
| ← and → | previous / next cue |
| [ and ] | set start / end at the playhead |
| Enter | split at the playhead |
| M | merge with the next cue |
| N | new cue at the playhead |
| Delete | delete the cue at the playhead |
| T | edit the cue's text |
| Ctrl+Z / Ctrl+Shift+Z | undo / redo |
| Ctrl+S | save |
| Esc | leave a field, close a window or tooltip |

## Tooltips and help

Rest the pointer on any button, field or badge without moving it for two seconds (or move to it with the keyboard) to see what it
does, what it changes on disk, and its shortcut. Every tooltip ends with **More in the docs**, which opens this page at
the matching section. From that window, **Open full page** shows the docs on their own page.
