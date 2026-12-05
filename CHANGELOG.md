# Changelog

All notable changes to World Radio are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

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
