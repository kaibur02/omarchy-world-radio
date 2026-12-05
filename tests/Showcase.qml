import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "radio/GlobeMath.js" as GlobeMath

Item {
  id: root

  required property var widget
  property var panel
  property var themes: []
  property int themeIndex: 0
  readonly property string output: Quickshell.env("WORLD_RADIO_SHOWCASE_OUTPUT")

  function start(fixture, popup) {
    panel = popup;
    const globe = panel.globeCard.globe;

    switch (fixture) {
    case "showcase-themes":
      const japan = [
        ["Kumo Drift Radio", "Tokyo", 35.68, 139.69],
        ["Evening Lantern FM", "Kyoto", 35.01, 135.77],
        ["Snowglass Sounds", "Sapporo", 43.06, 141.35],
        ["Harbor Sketch Radio", "Yokohama", 35.44, 139.64],
        ["Cedar & Static", "Sendai", 38.27, 140.87],
        ["Paper Moon Sessions", "Osaka", 34.69, 135.50]
      ];
      panel.stations = japan.map((row, i) => Object.assign(
        widget.station("j" + (i + 1), row[0], row[1], i % 2 ? "MP3" : "AAC",
          i % 2 ? 128 : 192, row[2], row[3]),
        { country: "Japan", countrycode: "JP", language: "japanese" }));
      panel.selectedIso = "JP";
      panel.selectedName = "Japan";
      panel.playingIso = "JP";
      panel.currentStation = panel.stations[0];
      panel.favoriteIds = { [panel.stations[1].uuid]: true };
      panel.nowTitle = "Lantern Weather - Slow Signals";
      frame(35, 139, 1.3);
      themes = JSON.parse(palettes.text());
      nextTheme();
      break;
    case "showcase-surf":
      frame(51.3, 10.2, 2.35);
      widget.children.find(item => "pendingSwitch" in item).arm();
      rest.start();
      break;
    case "showcase-night":
      panel.tabIndex = 1;
      frame(20, -40, 1);
      // Hold the production globe's solar vector at a fixed UTC instant.
      widget.settings = Object.assign({}, widget.settings, { showTerminator: true });
      const now = new Date("2026-03-21T20:45:00Z");
      const day = (now.getTime() - Date.UTC(now.getUTCFullYear(), 0, 0)) / 86400000;
      const utc = now.getUTCHours() + now.getUTCMinutes() / 60;
      globe.sun = GlobeMath.unitVector(23.44 * Math.sin(2 * Math.PI * (day - 81) / 365), 15 * (12 - utc));
      saveLater("night", 200);
      break;
    case "showcase-browse":
      panel.tabIndex = 2;
      frame(48, 10, 1.3);
      saveLater("browse", 200);
      break;
    }
  }

  function frame(lat, lon, zoom) {
    const globe = panel.globeCard.globe;
    globe.stopCamera();
    globe.centerLat = lat;
    globe.centerLon = lon;
    globe.zoom = zoom;
  }

  function saveLater(name, interval) {
    shot.name = name;
    shot.interval = interval;
    shot.start();
  }

  function nextTheme() {
    const theme = themes[themeIndex];
    // Apply the same theme payloads as the shell's runtime theme handler.
    Commons.Color.loadColors(theme.colors);
    Commons.Color.loadShell(theme.shell);
    Commons.Style.scheduleRefresh();
    console.info("SHOWCASE_PALETTE", theme.name, String(Commons.Color.background), String(Commons.Color.accent));
    saveLater(theme.name, 260);
  }

  FileView {
    id: palettes
    path: Quickshell.env("WORLD_RADIO_SHOWCASE_PALETTES")
    blockLoading: true
  }

  Timer {
    id: rest
    interval: 180
    onTriggered: {
      const globe = root.panel.globeCard.globe;
      const dot = globe.stationMarkers.find(marker => marker.point.uuid === root.widget.stations[2].uuid);
      if (!dot) {
        console.error("SMOKE_ERROR: no Surf station marker in the showcase camera");
        return;
      }
      globe.moveHover(globe.width / 2 + dot.x, globe.height / 2 + dot.y);
      if (root.panel.surfDwellKey !== "globe:station:" + dot.point.uuid)
        console.error("SMOKE_ERROR: showcase Surf dwell did not start");
      root.saveLater("surf", 245);
    }
  }

  Timer {
    id: shot
    property string name
    onTriggered: {
      if (name === "surf") {
        const progress = root.panel.globeCard.globe.dwellProgress;
        if (progress <= 0 || progress >= 1)
          console.error("SMOKE_ERROR: Surf capture missed the dwell ring");
      }
      screenshot.command = ["grim", "-g", root.widget.popupGeometry(root.panel), root.output + "/" + name + ".png"];
      screenshot.running = true;
    }
  }

  Process {
    id: screenshot
    onExited: function(code) {
      if (code !== 0) {
        console.error("SMOKE_ERROR: showcase screenshot failed: " + shot.name);
        return;
      }
      if (shot.name === "surf") root.widget.clearIntent();
      if (++root.themeIndex < root.themes.length) root.nextTheme();
      if (shot.name === "browse") {
        root.panel.helpOpen = true;
        root.saveLater("help", 200);
      }
    }
  }
}
