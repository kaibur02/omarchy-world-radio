import QtQuick
import Quickshell
import Quickshell.Io
import "radio" as Radio

Radio.Widget {
  id: root

  // Exercise the rows and the globe without a live directory or station.
  countries: [
    { name: "Germany", iso: "DE", count: 137 },
    { name: "France", iso: "FR", count: 92 },
    { name: "United Kingdom", iso: "GB", count: 83 },
    { name: "Australia", iso: "AU", count: 64 },
    { name: "Brazil", iso: "BR", count: 52 },
    { name: "Japan", iso: "JP", count: 48 },
    { name: "Canada", iso: "CA", count: 41 },
    { name: "Italy", iso: "IT", count: 39 },
    { name: "Spain", iso: "ES", count: 35 },
    { name: "United States Of America", iso: "US", count: 480 }
  ]
  selectedIso: "DE"
  selectedName: "Germany"
  stations: [
    station("a1", "Example FM", "Berlin", "MP3", 128, 52.52, 13.40),
    station("a2", "Nordlicht Radio", "Hamburg", "AAC", 64, 53.55, 9.99),
    station("a3", "Rhein Jazz", "Cologne", "MP3", 192, 50.94, 6.96),
    station("a4", "Bayern Klassik with a very long station name that must elide", "Munich", "AAC", 128, 48.14, 11.58),
    station("a5", "Sachsen Pop", "Leipzig", "MP3", 128, 51.34, 12.37),
    station("a6", "Ostsee Welle", "Rostock", "MP3", 96, 54.09, 12.14),
    station("a7", "Schwarzwald Live", "Freiburg", "AAC", 128, 47.99, 7.85),
    station("a8", "Hessen Beats", "Frankfurt", "MP3", 256, 50.11, 8.68),
    station("a9", "Ruhr Rock", "Essen", "MP3", 128, 51.46, 7.01)
  ]
  hoverPlay: false

  // Which panel state to render: default, playing, favorites, countries,
  // error, zoomed.
  property string fixture: "default"
  property bool showPopup: false
  onShowPopupChanged: if (showPopup) open()

  function station(id, name, state, codec, bitrate, lat, lon) {
    return {
      uuid: "00000000-0000-4000-8000-0000000000" + id.replace(/\D/g, "").padStart(2, "0"),
      name: name, url: "https://example.invalid/" + id, state: state, codec: codec, bitrate: bitrate,
      country: "Germany", countrycode: "DE", language: "german", favicon: "",
      tags: ["pop", "news"], geo_lat: lat, geo_long: lon
    }
  }

  function applyFixture(panel) {
    const list = root.stations
    const playingStation = list[1]
    if (root.fixture === "default") return
    if (root.fixture === "countries") {
      panel.tabIndex = 1
      return
    }
    panel.currentStation = playingStation
    panel.playingIso = "DE"
    if (root.fixture === "playing" || root.fixture === "favorites" || root.fixture === "zoomed") {
      panel.playing = true
      panel.canStop = true
      panel.canNext = true
      panel.canPrevious = true
      panel.nowTitle = "Nordlicht Radio - Khruangbin - Time (You and I)"
      panel.favorites = [list[1], list[3], list[0]]
      const ids = {}
      for (const s of panel.favorites) ids[s.uuid] = true
      panel.favoriteIds = ids
      panel.recents = [list[1], list[2], list[0], list[4]]
    }
    if (root.fixture === "favorites") panel.tabIndex = 2
    if (root.fixture === "error") {
      panel.playing = false
      panel.canStop = false
      panel.canNext = true
      panel.canPrevious = true
      panel.playbackFailed = true
      panel.playbackError = "Stream unreachable."
    }
  }

  // The preview command quits about two seconds after it creates the widget,
  // so the popup is driven from the environment rather than from --set: open
  // it as soon as the widget is placed, poll until it maps, apply the fixture,
  // let it settle, then capture.
  readonly property string envFixture: Quickshell.env("WORLD_RADIO_FIXTURE") || ""
  Timer {
    interval: 150
    running: root.envFixture !== "" && !root.showPopup
    onTriggered: {
      root.fixture = root.envFixture
      root.showPopup = true
    }
  }

  Timer {
    id: poll
    property bool done: false
    interval: 100
    repeat: true
    running: root.showPopup && !done
    onTriggered: {
      // KeyboardPanel is a window in the Item's resources, not a visual child.
      const panel = Array.from(root.resources).find(item => "anchorItem" in item && "focusTarget" in item)
      if (!root.opened || !panel || !panel.backingWindowVisible) return
      done = true
      root.applyFixture(panel)
      settle.panel = panel
      // Optional key script: WORLD_RADIO_KEYS holds `wtype` arguments. A
      // headless compositor focuses nothing by itself, so click an empty
      // corner of the popup first (outside the globe, so it selects nothing).
      // It runs at once: the preview quits about two seconds after start.
      if (Quickshell.env("WORLD_RADIO_KEYS")) {
        const origin = panel.cardOrigin
        const x = Math.round(origin.x) + 24
        const y = Math.round(origin.y) + 24
        const sway = "swaymsg -s \"$WORLD_RADIO_SWAYSOCK\" "
        keys.command = ["bash", "-c", "set -f; " + sway + "seat - cursor set " + x + " " + y + " >/dev/null; "
          + sway + "seat - cursor press button1 >/dev/null; " + sway + "seat - cursor release button1 >/dev/null; "
         + "sleep 0.1; wtype -k Shift_L -s 60 $WORLD_RADIO_KEYS"]
        keys.running = true
        return
      }
      settle.start()
    }
  }

  // Let the fixture lay out and repaint before the capture. The zoomed shot
  // waits for the tune's own fly-to to finish, then frames the camera.
  Timer {
    id: settle
    property var panel: null
    interval: root.fixture === "zoomed" ? 350 : 150
    onTriggered: {
      if (root.fixture === "zoomed") {
        const globe = panel.globeCard.globe
        globe.zoom = 2.6
        globe.centerLat = 51.3
        globe.centerLon = 10.2
      }
      shoot.start()
    }
  }

  Process {
    id: keys
    stderr: StdioCollector { id: keyErrors }
    onExited: function(exitCode) {
      if (exitCode !== 0) console.error("SMOKE_ERROR: key script failed: " + keyErrors.text)
      settle.start()
    }
  }

  Timer {
    id: shoot
    interval: 100
    onTriggered: {
      const panel = settle.panel
      const origin = panel.cardOrigin
      const geometry = Math.round(origin.x) + "," + Math.round(origin.y) + " "
        + Math.round(panel.contentWidth) + "x" + Math.round(panel.contentHeight)
      capture.command = ["grim", "-g", geometry, Quickshell.env("WORLD_RADIO_POPUP_IMAGE")]
      capture.running = true
    }
  }

  Process {
    id: capture
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 || exitStatus !== 0)
        console.error("SMOKE_ERROR: popup screenshot failed")
    }
  }
}
