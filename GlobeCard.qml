import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "PanelGlyphs.js" as Glyph

// The left column: the globe, full height, with corner-pinned overlays (title
// and place badge top-left, hint bottom-left, zoom and recenter bottom-right).
Item {
  id: root

  property var points: []
  property var stationDots: []
  property string selectedIso: ""
  property string playingIso: ""
  property bool popupOpen: false
  property bool surfActive: false
  property string surfDwellKey: ""
  property string tuningText: ""
  readonly property string tuningName: surfDwellKey !== "" && surfDwellKey === globeView.hoveredKey
    ? globeView.hoveredPoint.name : ""
  property bool autoSpin: false
  property bool showTerminator: false
  property string title: ""
  property string subtitle: ""
  property string hint: ""
  property var tips: ({})

  signal countryHovered(string key, string iso, string name)
  signal stationHovered(string key, string uuid)
  signal countrySelected(string iso, string name)
  signal hoverExited(string key)
  signal interacted()

  readonly property alias globe: globeView
  readonly property string hoveredIso: globeView.hoveredIso
  readonly property color fg: Commons.Color.popups.text
  readonly property color bg: Commons.Color.popups.background

  function flyTo(lat, lon) { globeView.flyTo(lat, lon); }
  function flyToIso(iso) {
    const ll = Model.coordFor(iso);
    globeView.flyTo(ll[0], ll[1]);
  }
  function zoomBy(factor) { globeView.zoomTo(globeView.zoom * factor); }
  function recenter(lat, lon) {
    if (Number.isFinite(lat) && Number.isFinite(lon)) {
      globeView.flyTo(lat, lon);
    } else {
      globeView.flyTo(22, 15);
      globeView.zoomTo(1);
    }
  }
  function formatCoordinates(lat, lon) {
    const ns = lat >= 0 ? "N" : "S";
    const ew = lon >= 0 ? "E" : "W";
    return Math.abs(lat).toFixed(1) + "°" + ns + " " + Math.abs(lon).toFixed(1) + "°" + ew;
  }

  Globe {
    id: globeView
    anchors.fill: parent
    visible: root.popupOpen
    popupOpen: root.popupOpen
    points: root.points
    stations: root.stationDots
    selectedIso: root.selectedIso
    playingIso: root.playingIso
    surfActive: root.surfActive
    surfDwellKey: root.surfDwellKey
    autoSpin: root.autoSpin
    showTerminator: root.showTerminator
    property string previewKey: ""
    onHoveredKeyChanged: {
      if (previewKey) root.hoverExited(previewKey);
      previewKey = hoveredKey;
    }
    onPointHovered: function (p) {
      if (p.uuid) root.stationHovered(hoveredKey, p.uuid);
      else root.countryHovered(hoveredKey, p.iso, p.name);
    }
    onPointSelected: function (p) { root.countrySelected(p.iso, p.name); }
    TapHandler {
      gesturePolicy: TapHandler.DragThreshold
      onPressedChanged: {
        if (pressed && globeView.previewKey) root.hoverExited(globeView.previewKey);
        if (pressed) root.interacted();
      }
    }
  }

  // ---- top-left: title and place ----
  Column {
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.leftMargin: Style.space(12)
    anchors.topMargin: Style.space(10)
    spacing: 2
    Text {
      textFormat: Text.PlainText
      text: root.title
      color: root.fg
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: true
      font.letterSpacing: 1.2
    }
    Text {
      textFormat: Text.PlainText
      text: root.subtitle
      color: Util.alpha(root.fg, 0.72)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
    Text {
      textFormat: Text.PlainText
      text: root.formatCoordinates(globeView.centerLat, globeView.centerLon)
      color: Util.alpha(root.fg, 0.55)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  Rectangle {
    visible: root.tuningText !== ""
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Style.space(36)
    width: label.width + Style.space(18)
    height: label.implicitHeight + Style.space(8)
    radius: Style.cornerRadius
    color: Util.alpha(Commons.Color.popups.background, 0.88)
    border.color: Util.alpha(Commons.Color.accent, 0.65)

    Text {
      id: label
      anchors.centerIn: parent
      width: Math.min(implicitWidth, Math.max(0, root.width - Style.space(40)))
      textFormat: Text.PlainText
      text: root.tuningText
      color: root.fg
      elide: Text.ElideRight
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  // ---- bottom-left: hint ----
  Text {
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.leftMargin: Style.space(12)
    anchors.bottomMargin: Style.space(10)
    textFormat: Text.PlainText
    text: root.hint
    color: Util.alpha(root.fg, 0.60)
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }

  // ---- bottom-right: zoom and recenter ----
  Column {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.rightMargin: Style.space(10)
    anchors.bottomMargin: Style.space(10)
    spacing: Style.space(4)

    Button {
      iconText: Glyph.plus
      tooltipText: root.tips.zoomIn || ""
      background: Util.alpha(root.bg, 0.90)
      bordered: true
      enabled: globeView.zoom < 7.99
      opacity: enabled ? 1 : 0.45
      onClicked: { root.interacted(); root.zoomBy(1.25); }
    }
    Button {
      iconText: Glyph.minus
      tooltipText: root.tips.zoomOut || ""
      background: Util.alpha(root.bg, 0.90)
      bordered: true
      enabled: globeView.zoom > 0.86
      opacity: enabled ? 1 : 0.45
      onClicked: { root.interacted(); root.zoomBy(0.8); }
    }
    Button {
      iconText: Glyph.locate
      tooltipText: root.tips.recenter || ""
      background: Util.alpha(root.bg, 0.90)
      bordered: true
      onClicked: { root.interacted(); root.recenterRequested(); }
    }
  }

  signal recenterRequested()
}
