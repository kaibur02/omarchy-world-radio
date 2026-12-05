import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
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
    station("a1", "Lindenhof FM", "Berlin", "MP3", 128, 52.52, 13.40),
    station("a2", "Nordlicht Radio", "Hamburg", "AAC", 64, 53.55, 9.99),
    station("a3", "Rhein Jazz", "Cologne", "MP3", 192, 50.94, 6.96),
    station("a4", "Bayern Klassik with a very long station name that must elide", "Munich", "AAC", 128, 48.14, 11.58),
    station("a5", "Sachsen Pop", "Leipzig", "MP3", 128, 51.34, 12.37),
    station("a6", "Ostsee Welle", "Rostock", "MP3", 96, 54.09, 12.14),
    station("a7", "Schwarzwald Live", "Freiburg", "AAC", 128, 47.99, 7.85),
    station("a8", "Hessen Beats", "Frankfurt", "MP3", 256, 50.11, 8.68),
    station("a9", "Ruhr Rock", "Essen", "MP3", 128, 51.46, 7.01)
  ]

  // Which panel state to render: default, playing, favorites, countries,
  // error, zoomed.
  property string fixture: "default"
  property string barFixture: ""
  onBarFixtureChanged: {
    if (barFixture === "tuning") tuningPulse.start()
    if (barFixture === "playing") setBarPlayback(true)
  }

  function setBarPlayback(playing) {
    const bridge = root.children.find(item => "childAlive" in item && "active" in item)
    bridge.active = false
    const player = root.children.find(item => "reported" in item && "currentStation" in item)
    player.currentStation = root.stations[0]
    player.playing = playing
    player.buffering = !playing
  }

  Timer {
    id: tuningPulse
    // The bar preview grabs the strip 1400 ms after creating the widget.
    interval: 1050
    onTriggered: root.setBarPlayback(false)
  }

  Showcase { id: showcase; widget: root }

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

  readonly property bool releaseMedia: fixture === "release-preview" || fixture === "release-demo"
  property var demoPanel: null
  property int demoTunes: 0
  property bool demoSearched: false
  property bool demoStarred: false

  // Keep the real panel, intent handlers, Surf dwell and gain transitions.
  // Substitute only the directory response and stream state for the demo.
  function tuneStation(s, queue, continueHistory) {
    if (root.fixture !== "release-demo") {
      console.error("SMOKE_ERROR: unexpected stream request from a still fixture")
      return
    }
    const player = root.children.find(item => "reported" in item && "currentStation" in item)
    player.playing = false
    player.currentStation = s
    player.queue = queue
    demoPanel.nowTitle = s === root.stations[1] ? "Low Tide - Harbour Lights" : "Slate Echo - Riverside"
    player.playing = true
    if (++demoTunes === 1) demoZoom.start()
    if (demoTunes === 2 && s !== root.stations[2])
      console.error("SMOKE_ERROR: demo tuned the wrong Surf station")
  }

  function searchStations(query) {
    if (root.fixture !== "release-demo") return
    const term = query.toLowerCase()
    demoPanel.searchResults = term ? root.stations.filter(s => s.name.toLowerCase().includes(term)) : []
    if (term === "jazz" && demoPanel.searchResults.length === 1) demoSearched = true
    if (demoSearched && !term) {
      const globe = demoPanel.globeCard.globe
      globe.zoomTo(1.4)
      globe.centerLat = 48
      globe.centerLon = 10
    }
  }

  function toggleFavorite(station) {
    if (root.fixture !== "release-demo" || !demoPanel || !station) return
    const ids = Object.assign({}, demoPanel.favoriteIds)
    ids[station.uuid] = !ids[station.uuid]
    demoPanel.favoriteIds = ids
    if (station === root.stations[2] && ids[station.uuid]) demoStarred = true
  }

  function applyFixture(panel) {
    if (root.fixture.startsWith("showcase-")) {
      const names = ["Copper Kite FM", "Harbor Loom Radio", "Riverside Velvet Jazz",
        "Cloud Orchard Classics", "Amber Dial Pop", "Birchline Signal",
        "Fern Hour Radio", "Small Hours Beats", "Night Tram Rock"]
      root.stations = root.stations.map((s, i) => Object.assign({}, s, { name: names[i] }))
    }
    const list = root.stations
    const playingStation = list[1]
    if (root.fixture === "release-demo") {
      demoPanel = panel
      const globe = panel.globeCard.globe
      globe.centerLat = 48
      globe.centerLon = 10
      const bridge = root.children.find(item => "childAlive" in item && "active" in item)
      bridge.active = false
      panel.showSurfHint = Qt.binding(() => root.surfActive && demoTunes < 2)
      panel.favoriteIds = { [list[0].uuid]: true, [list[1].uuid]: true, [list[3].uuid]: true }
      const center = globe.mapToItem(null, globe.width / 2, globe.height / 2)
      demoCapture.command = ["bash", Quickshell.env("WORLD_RADIO_DEMO_SCRIPT"), popupGeometry(panel),
        String(Math.round(center.x)), String(Math.round(center.y))]
      demoCapture.running = true
      return
    }
    if (root.fixture === "default") return
    if (root.fixture === "surf-off") {
      root.settings = { hoverPlay: false }
      if (root.surfEnabled) console.error("SMOKE_ERROR: legacy Surf setting was ignored")
      return
    }
    if (root.fixture === "surf-live") {
      const surf = root.children.find(item => "pendingSwitch" in item)
      if (!surf || !root.surfEnabled || root.surfArmed || panel.surfActive) {
        console.error("SMOKE_ERROR: Surf did not start ready")
        return
      }
      root.preview("globe:DE", { iso: "DE", name: "Germany" })
      if (root.pendingPreview) console.error("SMOKE_ERROR: unarmed hover queued playback")
      surf.arm()
      if (!root.surfArmed || !panel.surfActive) console.error("SMOKE_ERROR: Surf did not arm")
      root.preview("globe:DE", { iso: "DE", name: "Germany" })
      if (panel.surfDwellKey !== "globe:DE") console.error("SMOKE_ERROR: dwell did not start")
      root.cancelHover("globe:DE")
      if (root.pendingPreview || panel.surfDwellKey) console.error("SMOKE_ERROR: dwell did not cancel")
      panel.showSurfHint = true
      checkSurfFade(surf)
      checkSurfStorage()
      return
    }
    if (root.fixture === "countries") {
      panel.tabIndex = 1
      return
    }
    panel.currentStation = playingStation
    panel.playingIso = "DE"
    if (root.fixture === "playing" || root.fixture === "favorites" || root.fixture === "zoomed" || root.fixture === "release-preview" || root.fixture.startsWith("showcase-")) {
      panel.playing = true
      panel.canStop = true
      panel.canNext = true
      panel.canPrevious = true
      panel.nowTitle = root.fixture.startsWith("showcase-")
        ? "Window Static - Blue Hour Sketch" : "Low Tide - Harbour Lights"
      panel.favorites = [list[1], list[3], list[0]]
      const ids = {}
      for (const s of panel.favorites) ids[s.uuid] = true
      panel.favoriteIds = ids
      panel.recents = [list[1], list[2], list[0], list[4]]
    }
    if (root.fixture === "release-preview") {
      armReleaseSurf(panel)
      panel.globeCard.globe.stopCamera()
      frameEurope(panel.globeCard.globe)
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

  function popupGeometry(panel) {
    const origin = panel.cardOrigin
    return Math.round(origin.x) + "," + Math.round(origin.y) + " "
      + Math.round(panel.contentWidth) + "x" + Math.round(panel.contentHeight)
  }

  Timer {
    id: demoZoom
    interval: 900
    onTriggered: {
      root.demoPanel.globeCard.globe.zoomTo(1.95)
      demoHover.start()
    }
  }

  Timer {
    id: demoHover
    interval: 430
    onTriggered: {
      const panel = root.demoPanel
      const globe = panel.globeCard.globe
      const dot = globe.stationMarkers.find(marker => marker.point.uuid === root.stations[2].uuid)
      if (!dot) {
        console.error("SMOKE_ERROR: demo station marker is outside the globe camera")
        return
      }
      // Hit the real projected station and run the globe's normal hover/dwell path.
      globe.moveHover(globe.width / 2 + dot.x, globe.height / 2 + dot.y)
      if (panel.surfDwellKey !== "globe:station:" + dot.point.uuid)
        console.error("SMOKE_ERROR: demo station did not start Surf dwell")
    }
  }

  Process {
    id: demoCapture
    stderr: StdioCollector { id: demoErrors }
    onExited: function(code) {
      if (code !== 0) console.error("SMOKE_ERROR: demo capture failed: " + demoErrors.text)
      if (root.demoTunes !== 2 || !root.demoSearched || !root.demoStarred)
        console.error("SMOKE_ERROR: demo actions did not finish (tunes " + root.demoTunes
          + ", search " + root.demoSearched + ", favorite " + root.demoStarred + ")")
    }
  }

  function frameEurope(globe) {
    globe.zoom = 1.4
    globe.centerLat = 48
    globe.centerLon = 10
  }

  function armReleaseSurf(panel) {
    const surf = root.children.find(item => "pendingSwitch" in item)
    surf.arm()
    panel.showSurfHint = true
  }

  function checkSurfFade(surf) {
    let cancelled = false
    surf.switchStation(() => { cancelled = true }, true)
    surf.cancelPendingSwitch()
    if (cancelled && Commons.Style.duration(80) > 0)
      console.error("SMOKE_ERROR: cancelled Surf fade committed")
    surf.resetFade()
    surf.switchStation(() => {
      if (surf.gain !== 0 || !surf.awaitingStream)
        console.error("SMOKE_ERROR: Surf stream started at nonzero gain")
      surf.streamPlaying()
      fadeCheck.surf = surf
      fadeCheck.start()
    }, true)
  }

  Timer {
    id: fadeCheck
    property var surf
    interval: 450
    onTriggered: {
      if (surf.awaitingStream || surf.gain !== 1)
        console.error("SMOKE_ERROR: Surf gain did not recover")
      root.stopPlayback()
      if (root.surfArmed) console.error("SMOKE_ERROR: stop left Surf armed")
      surf.arm()
      root.close()
      if (root.surfArmed) console.error("SMOKE_ERROR: close left Surf armed")
    }
  }

  Component {
    id: surfStore
    Radio.SurfLibrary { stateDir: Quickshell.env("WORLD_RADIO_SURF_STATE_DIR") }
  }

  function checkSurfStorage() {
    const store = surfStore.createObject(root)
    store.whenLoaded(() => {
      store.dismissSurfHint()
      const reader = surfStore.createObject(root)
      reader.whenLoaded(() => {
        hintCheck.reader = reader
        hintCheck.start()
      })
    })
  }

  Timer {
    id: hintCheck
    property var reader
    interval: 40
    onTriggered: {
      if (!reader.surfHintReady || !reader.surfHintDismissed)
        console.error("SMOKE_ERROR: Surf hint dismissal did not round-trip")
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
      if (root.releaseMedia) {
        // Keep the long-name test in the regular fixtures.
        root.stations = root.stations.map((s, i) => i === 3
          ? Object.assign({}, s, { name: "Bayern Klassik" }) : s)
      }
      root.applyFixture(panel)
      if (root.fixture === "release-demo") return
      if (root.fixture.startsWith("showcase-")) {
        showcase.start(root.fixture, panel)
        return
      }
      settle.panel = panel
      // Optional key script: WORLD_RADIO_KEYS holds `wtype` arguments. A
      // headless compositor focuses nothing by itself, so click an empty
      // corner of the popup first (outside the globe, so it selects nothing).
      // The preview quits about two seconds after start, so this stays quick.
      if (Quickshell.env("WORLD_RADIO_KEYS")) {
        const origin = panel.cardOrigin
        const x = Math.round(origin.x) + 24
        const y = Math.round(origin.y) + 24
        const sway = "swaymsg -s \"$WORLD_RADIO_SWAYSOCK\" "
        click.command = ["bash", "-c", "set -f; " + sway + "seat - cursor set " + x + " " + y + " >/dev/null; "
          + sway + "seat - cursor press button1 >/dev/null; " + sway + "seat - cursor release button1 >/dev/null"]
        click.running = true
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

  // The click is the synchronisation point: swaymsg returns once the seat
  // has acted, so the keys follow it directly instead of after a fixed sleep.
  // wtype's leading Shift_L primes the virtual keyboard.
  Process {
    id: click
    onExited: function(exitCode) {
      if (exitCode !== 0) console.error("SMOKE_ERROR: popup click failed")
      keys.command = ["bash", "-c", "set -f; wtype -k Shift_L -s 60 $WORLD_RADIO_KEYS"]
      keys.running = true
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
    property int surfWaits: 0
    onTriggered: {
      const panel = settle.panel
      // The toggle goes through the settings round trip: poll for it before
      // failing, but never skip the check.
      if (Quickshell.env("WORLD_RADIO_KEYS") === "s" && panel.surfEnabled) {
        if (++surfWaits < 12) { restart(); return }
        console.error("SMOKE_ERROR: S did not toggle Surf")
      }
      capture.command = ["grim", "-g", root.popupGeometry(panel), Quickshell.env("WORLD_RADIO_POPUP_IMAGE")]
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
