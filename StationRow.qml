import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model
import "PanelGlyphs.js" as Glyph

// One station in the rail: state glyph, name over a metadata line, and a
// favorite star. Pure view; the rail turns its signals into panel signals.
Item {
  id: root

  property var station: null
  property bool current: false
  property bool playing: false
  property bool buffering: false
  property bool failed: false
  property bool favorite: false
  property bool hasCursor: false
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property string favoriteTip: ""
  property string unfavoriteTip: ""
  // Filters hover noise from rows scrolling under a still pointer; `scrolling`
  // suppresses hover tuning while the list moves.
  property var gate: null
  property bool scrolling: false

  signal activated()
  signal favoriteToggled()
  signal tuneHovered()
  signal hoverEnded()
  signal pointerEntered()

  readonly property bool hot: area.containsMouse || hasCursor
  readonly property string meta: {
    const s = root.station || ({});
    const bits = [];
    const place = s.state || Model.prettyCountry(s.country);
    if (place) bits.push(place);
    if (s.codec) bits.push(s.codec);
    if (s.bitrate > 0) bits.push(s.bitrate + "k");
    if (s.countrycode) bits.push(s.countrycode);
    return bits.join(" · ");
  }

  height: Style.space(44)

  Rectangle {
    anchors.fill: parent
    color: root.current ? Style.selectedFillFor(root.foreground, root.accent)
      : root.hot ? Style.hoverFillFor(root.foreground, root.accent) : "transparent"
    Behavior on color { ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
  }
  Rectangle {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.leftMargin: Style.space(10)
    anchors.rightMargin: Style.space(10)
    height: 1
    color: Util.alpha(root.foreground, 0.06)
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    property bool hoverReported: false
    onPositionChanged: function (mouse) {
      root.pointerEntered();
      if (pressed || root.scrolling || !root.gate || !root.gate.moved(area, mouse) || hoverReported) return;
      hoverReported = true;
      root.tuneHovered();
    }
    onExited: {
      hoverReported = false;
      root.hoverEnded();
    }
    onPressed: root.hoverEnded()
    onClicked: root.activated()
  }

  Text {
    id: glyph
    anchors.left: parent.left
    anchors.leftMargin: Style.space(10)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(24)
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: root.current && root.failed ? Glyph.alert
      : root.current && root.buffering ? Glyph.buffering
      : root.current && root.playing ? Glyph.play : Glyph.note
    color: root.current && root.failed ? Commons.Color.urgent
      : root.current ? root.accent : Util.alpha(root.foreground, 0.45)
    font.family: Style.font.family
    font.pixelSize: Style.font.icon
    Behavior on color { ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
  }

  Column {
    anchors.left: glyph.right
    anchors.leftMargin: Style.space(8)
    anchors.right: star.left
    anchors.verticalCenter: parent.verticalCenter
    spacing: 1
    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.station ? root.station.name : ""
      color: root.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: root.current && root.playing
      elide: Text.ElideRight
    }
    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.meta
      color: Util.alpha(root.foreground, 0.58)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  Item {
    id: star
    anchors.right: parent.right
    anchors.rightMargin: Style.space(6)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(28)
    height: Style.space(28)

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.favorite ? Glyph.star : Glyph.starOutline
      color: root.favorite ? Commons.Color.warning : root.foreground
      opacity: root.favorite ? 1 : starArea.containsMouse ? 0.8 : root.hot ? 0.5 : 0.28
      font.family: Style.font.family
      font.pixelSize: Style.font.icon
      Behavior on opacity { NumberAnimation { duration: Style.duration(110) } }
    }
    MouseArea {
      id: starArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onPressed: root.hoverEnded()
      onClicked: root.favoriteToggled()
    }
  }
}
