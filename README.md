# World Radio

A world globe for the Omarchy bar. Open it, spin and zoom to any country, and
play live internet radio from there.

![World Radio globe popup](preview.png)

## Install

```sh
omarchy plugin add https://github.com/kaibur02/omarchy-world-radio.git --enable
```

## Usage

Click the globe icon in the bar to open the panel. Escape closes it.

- **Hover** a country on the globe, or a country or station row in the lists,
  to tune in. Turn this off with the `hover ▶` button and playback becomes
  click-only.
- **Drag** the globe to spin it; it coasts when you let go.
- **Scroll** to zoom. Station markers appear when you zoom in.
- **Retry** and **Next** appear when a stream will not play.
- `/` focuses the country search, `Space` plays or stops, `Tab` switches panel.
- On the bar icon: right-click toggles playback, middle-click opens
  radio.garden in your browser.

## Settings

```sh
omarchy bar move io.github.kaibur02.omarchy-world-radio --after omarchy.weather
omarchy bar set io.github.kaibur02.omarchy-world-radio hoverPlay false
omarchy bar set io.github.kaibur02.omarchy-world-radio volume 0.6
```

`hoverPlay` (default `true`) and `volume` (0 to 1, default `0.8`). The volume
slider in the panel saves the same value.

You can also drive it from a keybinding:

```sh
omarchy-shell io.github.kaibur02.omarchy-world-radio toggle   # open/close the panel
omarchy-shell io.github.kaibur02.omarchy-world-radio stop     # stop playback
omarchy-shell io.github.kaibur02.omarchy-world-radio status   # JSON state
```

## Requirements

Stock Omarchy 4.5 or newer. No extra packages. `python3` and `python-gobject`
are only needed for upcoming media-key support, and both ship with Omarchy.

## Remove

```sh
omarchy plugin remove io.github.kaibur02.omarchy-world-radio
```

Playback runs inside the shell, so there is no player process to stop. To also
delete the cached country and station lists:

```sh
rm -rf ~/.local/state/omarchy/world-radio
```

## Privacy

Nothing is requested until you open the panel. After that, World Radio talks
only to the [radio-browser.info](https://www.radio-browser.info) mirrors and to
the stations you play (playing a station also sends radio-browser.info its
anonymous click count). No accounts, no API keys, no telemetry. It runs as a
plain QML plugin with no install hooks, no sudo and no background services.

## Credits

- Station directory: [Radio Browser](https://www.radio-browser.info).
- Country shapes: [Natural Earth](https://www.naturalearthdata.com), public
  domain. See `NOTICE.md`.

## License

MIT
