# Appearance

Your own look: theme, background and a live picture of the network. Open it from the palette button in the top bar.

## Overview

Every choice is personal: only you see it, on any device you sign in on. Changes show on the page as you pick them;
**Save** keeps them. **Use the default** forgets your choices and follows the default for everyone, which an admin sets
with **Save as everyone's default** (people who picked their own look keep it).

## Network display

The worker, which sits next to the media disk, measures every 2 seconds:

- **Ping**: how long the media server takes to answer on its NFS port.
- **Down**: how fast files come *from* the media server (copies to the worker, reading subtitles).
- **Up**: how fast files go *to* the media server (finished shrinks, saved subtitles).

On a media disk mounted over NFS these are the exact transfers with the media server; otherwise the worker's whole
network traffic is used. The display shows them in one of these styles:

| Style | What you see |
|---|---|
| Off | Nothing. |
| Corner dot | A dot in the bottom-right corner: green when the media server answers fast (under 40 ms), yellow when slow, red when it doesn't answer, grey when the worker isn't sending data. |
| Navbar line | A small graph in the top bar of the last 80 seconds (green down, blue up) and the ping. |
| Side lines | Two thin lines along the right edge. The green one wobbles more as the ping gets worse and drifts up faster as downloads speed up; the blue one follows uploads. |
| Background waves | Waves behind every screen. Worse ping makes them choppier; faster downloads make the green wave higher and quicker; the blue wave follows uploads. |

- **Intensity** makes the display stronger or subtler.
- **Show numbers**: *always* writes the ping and speeds in the corner badge (or next to the navbar graph), *on hover*
  only when you point at it, *never* hides them.
- **Reduced motion**: when your system asks for less motion, the display draws a still picture that updates every 2
  seconds. Untick it to keep the movement.

Nothing moves or is fetched while the tab is in the background. Grey and flat means no data: the worker isn't running.

## Background

**Plain**, **Soft light** (a faint glow in two corners), **Texture** (fine diagonal lines) or **Calm waves** (slow
decorative waves that show nothing). Calm waves and Background waves share the same space; when both are picked, the
network wins.

## Theme

**Dim** (dark), **Light**, or **Follow my system**, which switches with your operating system's light / dark setting.
