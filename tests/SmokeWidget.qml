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
    { name: "Brazil", iso: "BR", count: 52 }
  ]
  selectedIso: "DE"
  selectedName: "Germany"
  stations: [{ name: "Example FM", uuid: "smoke", countrycode: "DE", codec: "MP3", bitrate: 128 }]
  hoverPlay: false

  property bool showPopup: false
  onShowPopupChanged: if (showPopup) open()

  Timer {
    interval: 700
    running: root.showPopup
    onTriggered: {
      // KeyboardPanel is a window in the Item's resources, not a visual child.
      const panel = Array.from(root.resources).find(item => "anchorItem" in item && "focusTarget" in item)
      if (!root.opened || !panel || !panel.backingWindowVisible) {
        console.error("SMOKE_ERROR: World Radio popup did not map")
        return
      }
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
