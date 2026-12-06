# Changelog

All notable changes to World Radio are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [2.0.2] - 2026-12-06

### Fixed
- Limit local directory cache and library reads before data reaches the shell.
- Keep unreadable or invalid favorites and history files intact. Radio playback
  continues without writing over the rejected library, and Favorites and Recent
  explain how to recover it.

## [2.0.1] - 2026-12-05

### Fixed
- The globe no longer flashes to a solid colour at certain angles. A country
  lying across the globe's edge could close its outline the long way round and
  fill the whole disc; limb clipping now keeps the edge crossings in order.

### Added
- README showcase: live theme matching across six Omarchy themes, Surf, search
  and favorites, keyboard shortcuts, and bar icon states.
- README "Update" section.

## [2.0.0] - 2026-12-05

### Added
- Redesigned popup with a full-height 3D globe, 4-tab rail (Stations, Countries, Favorites, Recent), and an 88 px player footer.
- Directory search across station name, tag, country, and state.
- Persistent Favorites (up to 200), Recent history (up to 30), and one-click/right-click resume of your last station.
- Surf mode: hover-to-tune armed by deliberate playback while the popup is open, 450 ms dwell, volume fades, and optional tuning dial sound (`surfSound`).
- Live ICY now-playing track titles and station favicons with monogram fallbacks.
- Media keys and `omarchy.media` integration via a built-in MPRIS bridge that runs only while playing or paused.
- Bar glyph states (idle, buffering pulse, playing/error dot), scroll-wheel volume control, and middle-click random station.
- Keyboard navigation across the rail, volume, tabs, and smooth `Shift+Arrows` globe rotation, plus an in-panel `?` shortcut overlay.
- Additional IPC commands: `play`, `playPause`, `next`, `previous`, `random`, and `surf`.
- Optional idle globe rotation (`autoSpin`) and day/night shading (`showTerminator`).
- Vertical bar geometry support and explicit `centerEnd` default bar placement.

### Changed
- Replaced `hoverPlay` setting and "Hover tune" toggle with `surfEnabled` and the Surf pill (`off` / `ready` / `live`); falls back to the legacy `hoverPlay` value.
- Middle-click on the bar icon now plays a random station instead of opening radio.garden.
- Bar tooltip now displays current station, track title, volume, or retry hint.

### Fixed
- Eliminated globe ocean dropouts during rotation and improved smooth keyboard rotation responsiveness.

## [1.1.0] - 2026-12-05

### Fixed
- The popup opens again on current Omarchy (4.6, Qt 6.12). Theme colors were
  resolving to nothing and left the globe and panel unstyled or broken.
- Streams that fail to start, stall for 12 seconds or end now say so in the
  panel instead of staying on "Tuning...".
- Hovering across the globe no longer starts stale or overlapping playback;
  only the latest country you pointed at plays.
- Station and country requests are bounded and validated before use.

### Added
- A rebuilt globe with real country shapes (Natural Earth), smooth rotation,
  zoom with the mouse wheel, and drag momentum that coasts to a stop.
- Hover and click on actual country outlines; station markers appear when you
  zoom in.
- Retry and Next buttons for a station that will not play.

### Changed
- The country list is cached in
  `~/.local/state/omarchy/world-radio/` so reopening the panel is fast.
- Nothing touches the network until you open the panel. An idle bar widget
  starts no timers, processes or requests.
- The popup code is split into smaller components, with an offscreen smoke test
  for the bar widget and popup.

## [1.0.1] - 2026-09-27
- Playback now follows the system default audio output.

## [1.0.0]
- First release: a spinning globe in the bar, a world globe popup, and live
  radio from any country, city or town via radio-browser.info.
