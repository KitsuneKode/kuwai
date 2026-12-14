# The media still: one picture per video, shared

A browser tab (YouTube in Zen or Chrome) or mpv often sends no cover. Every
media surface then shows the same small still of the video, taken once:

- the collapsed split's music pill (`IslandSplit`),
- the island at rest, the unified notch (`IslandRest`; a still is wide, so the
  pill widens to its 16∶9 slot like a video cover),
- the glance and hover cards (`IslandGlance`, `IslandHover`, `IslandSplit`),
- Now Playing (`MediaPanel`).

`shell/services/MediaFrame.qml` owns it; the rules are in
`shell/services/mediaFrame.mjs` (tested in `tests/shell/media-frame.test.mjs`);
`shell/components/ArtImage.qml` shows it.

## The rules

1. **The player's art comes first.** A player that sends art never has a
   still taken (`wantsCapture` is false with art), and art that loads always
   covers a still.
2. **One still per track.** The track is the player, its title, URL and MPRIS track ID
   (`trackKey`). A new title (the next episode, the next video on autoplay),
   another page, the player stopping or going away drops the still. There is
   no refresh: the 1.5 s timer the old `ArtImage` ran on every surface is gone.
3. **Match the player.** After the initial delay the service requests a
   single toplevel refresh. One window must match the player's app and
   track title (`sourceWindow`); ambiguous matches show the note.
   The track and window address must still match when the picture arrives
   (`stillFits`). Losing that match or closing a privacy gate discards the
   still, not just the visible thumbnail. The same track and window stay
   on the note after discard. A new track or source can get a new still.
4. **Small, then nothing live.** The first surface that shows the track and
   has no still claims the capture; the others wait for it. It makes one
   `ScreencopyView` (`live: false`, assigning the source requests the first
   frame on Quickshell 0.3.2), grabs the central 80% of each axis down to at
   most 320×180 (`stillSize`, never enlarged), hands the grab to `MediaFrame`
   and destroys the view, so no full-size buffer and no capture outlives it.
   Every surface shows that one grab, cropped to its slot.
5. **Once, then give up.** A capture that brings nothing in 4 s, or that the
   compositor stops, marks the track failed: the note stays until the track
   changes. The capture waits 1.5 s after a track starts, so a video that is
   still loading is not what's kept.
6. **Private.** Nothing is captured or shown while the session is locked, the
   screens are off, the saver is up, the screen is shared (or its sharing state
   isn't known yet: `Notifs.sharing`) or recorded (`Clipboard.recSince`). A
   window that reads as private (Private Browsing, Incognito, InPrivate) is
   never captured. The lock screen never passes `player` or `frame`. The
   rehearsal's staged player never captures a real window.

In a sandbox, `ipc ID test mediaStats` reports capture requests, whether a
capture is pending, whether a still is stored and the position observer count.
Opening the panel on another output must leave the request count unchanged.
HTTPS artwork uses the same local download as the colour sampler.

## Limits

- A center crop reduces browser chrome but cannot guarantee that only video
  is in the picture. Use theatre mode for the cleanest result. A tab that
  is not showing when the title is matched may have no picture.
- Protected streams (DRM) can capture black; that black is the still until the
  track changes.
- A video whose title, URL and track ID all stay the same across an ad or
  episode boundary keeps the first picture.
- The still lives in memory only; a shell restart takes it again.
