import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// One country in the rail: status dot, name, station count.
Item {
  id: root

  property string iso: ""
  property string name: ""
  property int count: 0
  property bool selected: false
  property bool playing: false
  property bool hasCursor: false
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property var gate: null
  property bool scrolling: false

  signal activated()
  signal tuneHovered()
  signal hoverEnded()
  signal pointerEntered()

  readonly property bool hot: area.containsMouse || hasCursor

  height: Style.space(34)

  Rectangle {
    anchors.fill: parent
    color: root.selected ? Style.selectedFillFor(root.foreground, root.accent)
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

  Rectangle {
    id: dot
    anchors.left: parent.left
    anchors.leftMargin: Style.space(14)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(8)
    height: width
    radius: width / 2
    color: root.playing ? root.accent : root.selected ? root.foreground : Util.alpha(root.foreground, 0.35)
    Behavior on color { ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
  }
  Text {
    anchors.left: dot.right
    anchors.leftMargin: Style.space(10)
    anchors.right: countText.left
    anchors.rightMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: Model.prettyCountry(root.name)
    color: root.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }
  Text {
    id: countText
    anchors.right: parent.right
    anchors.rightMargin: Style.space(12)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: Commons.I18n.formatNumber(root.count)
    color: Util.alpha(root.foreground, 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
}
