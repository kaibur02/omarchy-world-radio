# World Radio

Spin a 3D globe, tune into live radio around the world, and watch the popup match your Omarchy theme.

![World Radio popup with an interactive globe, station list, and playback controls](preview.png)

## Install

```sh
omarchy plugin add https://github.com/kaibur02/omarchy-world-radio.git --enable
```

## Update

```sh
omarchy plugin update io.github.kaibur02.omarchy-world-radio
```

If the popup looks unchanged after updating, run `omarchy-restart-shell`.

## Live demo

![A short demo of spinning the globe, tuning a station with Surf, and searching the station list](docs/demo.gif)

## Features

### Matches your Omarchy theme live

Switch Omarchy themes while the popup is open. The globe, station list, and playback controls pick up the new colors without a restart.

![The same World Radio popup in Tokyo Night, Catppuccin Latte, Gruvbox, Flexoki Light, Hackerman, and Retro 82](docs/themes-grid.png)

![An open World Radio popup cycling through six Omarchy themes](docs/themes-cycle.gif)

### Spin, zoom, and Surf

Drag the globe to spin it, then zoom in to reveal individual station dots. After you start playback, hover over a country or station until the ring fills. Surf fades out the current stream, tunes the next one, then fades it in.

![Gruvbox globe zoomed over Central Europe with a Surf dwell ring around a station dot](docs/surf-zoom.png)

### Find stations and make them yours

Search by station name, tag, country, or state. Save up to 200 favorites, revisit up to 30 recent stations, or press `?` to see the keyboard shortcuts.

![Favorites and the keyboard shortcut overlay in Catppuccin Latte](docs/browse-help.png)

### Tune from the bar

Scroll the icon for volume, middle-click for a random station, or right-click to stop, retry, or resume. The icon pulses while tuning and adds a dot when playing.

![Tokyo Night bar icon in its idle, tuning, and playing states](docs/bar-states.png)

World Radio waits until you use it to start timers, helper processes, or network requests. The media-key helper runs while a station is playing or paused.

## Usage

### Mouse

| Where | Action | Result |
|---|---|---|
| Bar icon | Left-click | Open or close the globe popup |
| Bar icon | Right-click | Stop playback, retry a failed stream, or resume last station |
| Bar icon | Middle-click | Play a random station |
| Bar icon | Scroll wheel | Adjust volume in 5% steps (scroll up unmutes) |
| Globe | Drag / Scroll | Spin with momentum / zoom in and out |
| Globe | Hover | Highlight a country or station marker and tune after a short dwell when Surf is live |
| Globe | Click | Select a country |
| Rail | Click / Star | Play station or toggle favorite |
| Surf pill | Left-click / Right-click | Toggle Surf mode / toggle tuning dial sound |

### Keyboard (popup open)

| Key | Action |
|---|---|
| `/` | Focus search |
| `Esc` | Leave search focus, close help, clear search, or close the popup |
| `↑` `↓` / `j` `k` | Move selection cursor |
| `Enter` | Play station or open selected country |
| `Space` | Play or stop |
| `F` | Toggle favorite on cursor or current station |
| `r` | Tune a random station |
| `Shift+R` | Reload country directory |
| `S` | Toggle Surf mode |
| `M` | Mute or unmute |
| `+` / `-` | Volume ±5% |
| `[` `]` / `Ctrl+←` `Ctrl+→` | Switch rail tab |
| `Shift+Arrows` | Rotate globe smoothly |
| `Tab` / `Shift+Tab` | Switch to the next or previous bar panel |
| `?` | Toggle keyboard shortcut overlay |

## Settings

```sh
omarchy bar move io.github.kaibur02.omarchy-world-radio --after omarchy.weather
omarchy bar set io.github.kaibur02.omarchy-world-radio surfEnabled true
omarchy bar set io.github.kaibur02.omarchy-world-radio surfSound false
omarchy bar set io.github.kaibur02.omarchy-world-radio volume 0.8
omarchy bar set io.github.kaibur02.omarchy-world-radio autoSpin true
omarchy bar set io.github.kaibur02.omarchy-world-radio showTerminator true
```

- `surfEnabled` (default `true`): lets deliberate playback arm Surf while the popup is open (falls back to the legacy `hoverPlay` setting). Closing the popup, pausing, or stopping playback disarms Surf.
- `surfSound` (default `false`): plays a subtle dial-tuning sound when switching stations in Surf mode.
- `volume` (`0` to `1`, default `0.8`): synced with the panel slider and bar wheel.
- `autoSpin` (default `false`): slowly rotates the open globe when playback and globe interaction are idle, for up to 20 seconds after interaction. It respects the system animation setting.
- `showTerminator` (default `false`): shades the night side of the globe in the open popup.

## Keybindings

Drive playback or the popup from any keybinding via `omarchy-shell`:

```sh
omarchy-shell io.github.kaibur02.omarchy-world-radio toggle
omarchy-shell io.github.kaibur02.omarchy-world-radio play
omarchy-shell io.github.kaibur02.omarchy-world-radio playPause
omarchy-shell io.github.kaibur02.omarchy-world-radio stop
omarchy-shell io.github.kaibur02.omarchy-world-radio next
omarchy-shell io.github.kaibur02.omarchy-world-radio previous
omarchy-shell io.github.kaibur02.omarchy-world-radio random
omarchy-shell io.github.kaibur02.omarchy-world-radio surf
omarchy-shell io.github.kaibur02.omarchy-world-radio status
```

Example Hyprland bindings (`~/.config/hypr/bindings.conf`):

```ini
bind = SUPER SHIFT, R, exec, omarchy-shell io.github.kaibur02.omarchy-world-radio toggle
bind = SUPER ALT, R, exec, omarchy-shell io.github.kaibur02.omarchy-world-radio random
```

## Media keys

Hardware media keys and `omarchy.media` work automatically while a station is playing or paused. Stopping playback shuts down the built-in MPRIS helper.

## Privacy

Idle widgets make zero network requests. World Radio uses [radio-browser.info](https://www.radio-browser.info) for directory lookup and reports successful plays to the directory for its station click counts. Stations provide their own stream and favicon URLs. No account or API key is required.

## Requirements

Stock Omarchy 4.5 or newer. Nothing extra to install (`python3` and `python-gobject` for MPRIS ship with Omarchy).

## Recover a library that could not be read

If Favorites or Recents reports a library read error, radio playback still works.
World Radio will not overwrite the rejected file. To recover, keep a backup of
`~/.local/state/omarchy/world-radio/library.json` and replace it with a known-good
copy. To start fresh instead, move the original aside so you can inspect it
later. Restart the shell after either explicit choice.

## Remove

```sh
omarchy plugin remove io.github.kaibur02.omarchy-world-radio
```

Optionally remove cached directory data, favorites, and recents:

```sh
rm -rf ~/.local/state/omarchy/world-radio
```

## Credits

- Station directory: [Radio Browser](https://www.radio-browser.info).
- Country shapes: [Natural Earth](https://www.naturalearthdata.com), public domain (see `NOTICE.md`).

## License

MIT
