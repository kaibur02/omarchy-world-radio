import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "PanelGlyphs.js" as Glyph

// The player footer: station identity, now-playing line (track, tuning or
// error with Retry/Next), transport, mute and volume. Pure view.
Item {
  id: root

  property var station: null
  property bool opened: false
  property bool playing: false
  property bool buffering: false
  property bool canStop: false
  property bool canNext: false
  property bool canPrevious: false
  property bool favorite: false
  property bool failed: false
  property string errorText: ""
  property string statusText: ""
  property string trackTitle: ""
  property string idleTitle: ""
  property string idleHint: ""
  property bool muted: false
  property real volume: 0.8
  property var tips: ({})
  property string retryText: ""
  property string nextText: ""

  signal playToggled()
  signal previousClicked()
  signal nextClicked()
  signal randomClicked()
  signal favoriteToggled()
  signal retryClicked()
  signal muteToggled()
  signal volumeMoved(real value)
  signal volumeReleased(real value)
  signal volumeStepped(real delta)

  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property bool hasStation: !!station
  readonly property bool hasError: errorText !== "" || failed
  readonly property string track: {
    let title = String(root.trackTitle || "").trim();
    const name = root.station ? String(root.station.name || "") : "";
    if (title === "") return "";
    if (name !== "" && title.toLowerCase().indexOf(name.toLowerCase()) === 0) {
      title = title.slice(name.length).replace(/^[\s\-–—:|·]+/, "");
    }
    return title.slice(0, 200);
  }
  readonly property string faviconUrl: {
    const f = root.station && typeof root.station.favicon === "string" ? root.station.favicon : "";
    return f.length <= 2048 && /^https:\/\/[^\s\\]+$/i.test(f) ? f : "";
  }
  readonly property string monogram: {
    const words = String(root.station ? root.station.name : "").replace(/[^A-Za-z0-9À-￿\s]/g, " ")
      .trim().split(/\s+/).filter(w => w !== "");
    if (words.length === 0) return "";
    const letters = words.length > 1 ? words[0].charAt(0) + words[1].charAt(0) : words[0].slice(0, 2);
    return letters.toUpperCase();
  }
  readonly property string line2: {
    if (!root.hasStation) return root.idleHint;
    if (root.hasError) return root.errorText;
    if (root.buffering) return root.statusText;
    if (root.playing && root.track !== "") return Glyph.note + " " + root.track;
    const place = Model.stationLabel(root.station);
    const meta = Model.streamMeta(root.station);
    return place && meta ? place + " · " + meta : place || meta || "";
  }

  height: Style.space(88)

  // ---- identity ----
  Rectangle {
    id: tile
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.topMargin: Style.space(8)
    width: Style.space(40)
    height: width
    radius: Style.cornerRadius
    color: root.hasStation ? Util.alpha(root.accent, 0.14) : Util.alpha(root.fg, 0.06)
    clip: true

    Text {
      anchors.centerIn: parent
      visible: !logo.ready
      textFormat: Text.PlainText
      text: root.hasStation ? root.monogram : Glyph.radio
      color: root.hasStation ? root.accent : Util.alpha(root.fg, 0.45)
      font.family: Style.font.family
      font.pixelSize: root.hasStation ? Style.font.subtitle : Style.font.title
      font.bold: true
    }
    SizedImage {
      id: logo
      readonly property bool ready: status === Image.Ready
      anchors.fill: parent
      crop: true
      url: root.opened ? root.faviconUrl : ""
      visible: ready
    }
  }

  Item {
    id: texts
    anchors.left: tile.right
    anchors.leftMargin: Style.space(10)
    anchors.right: parent.right
    anchors.top: tile.top
    height: tile.height

    Item {
      id: line1
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      height: Style.space(22)
      Text {
        anchors.left: parent.left
        anchors.right: favStar.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.hasStation ? root.station.name : root.idleTitle
        color: root.hasStation ? root.fg : Util.alpha(root.fg, 0.7)
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: root.playing
        elide: Text.ElideRight
      }
      Item {
        id: favStar
        visible: root.hasStation
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(24)
        height: Style.space(22)
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.favorite ? Glyph.star : Glyph.starOutline
          color: root.favorite ? Commons.Color.warning : root.fg
          opacity: root.favorite ? 1 : favArea.containsMouse ? 0.85 : 0.5
          font.family: Style.font.family
          font.pixelSize: Style.font.icon
        }
        MouseArea {
          id: favArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.favoriteToggled()
        }
        ToolTip.visible: favArea.containsMouse
        ToolTip.text: root.favorite ? root.tips.unfavorite : root.tips.favorite
        ToolTip.delay: 400
      }
    }

    Item {
      anchors.top: line1.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom

      Text {
        id: sub
        anchors.left: parent.left
        anchors.right: errorButtons.visible ? errorButtons.left : parent.right
        anchors.rightMargin: errorButtons.visible ? Style.space(6) : 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.line2
        elide: Text.ElideRight
        color: root.hasError && root.hasStation ? Commons.Color.urgent
          : root.buffering ? root.accent : Util.alpha(root.fg, 0.62)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        SequentialAnimation on opacity {
          running: root.buffering && !root.hasError && root.opened && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { to: 0.55; duration: Style.duration(700); easing.type: Easing.InOutSine }
          NumberAnimation { to: 1.0; duration: Style.duration(700); easing.type: Easing.InOutSine }
          onRunningChanged: if (!running) sub.opacity = 1
        }
      }
      Row {
        id: errorButtons
        visible: root.hasError && root.hasStation
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(4)
        Button {
          text: root.retryText
          fontSize: Style.font.caption
          horizontalPadding: Style.space(7)
          verticalPadding: Style.space(2)
          bordered: true
          onClicked: root.retryClicked()
        }
        Button {
          text: root.nextText
          fontSize: Style.font.caption
          horizontalPadding: Style.space(7)
          verticalPadding: Style.space(2)
          bordered: true
          enabled: root.canNext
          opacity: enabled ? 1 : 0.5
          onClicked: root.nextClicked()
        }
      }
    }
  }

  // ---- controls ----
  Row {
    id: transport
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Style.space(6)
    spacing: Style.space(4)

    Button {
      iconText: Glyph.previous
      iconSize: Style.font.body
      tooltipText: root.tips.previous || ""
      enabled: root.canPrevious
      opacity: enabled ? 1 : 0.4
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(3)
      onClicked: root.previousClicked()
    }
    Button {
      iconText: root.canStop ? Glyph.stop : Glyph.play
      iconSize: Style.font.body
      tooltipText: root.canStop ? root.tips.stop : root.tips.play
      bordered: true
      selected: root.playing || root.buffering
      horizontalPadding: Style.space(12)
      verticalPadding: Style.space(3)
      onClicked: root.playToggled()
    }
    Button {
      iconText: Glyph.next
      iconSize: Style.font.body
      tooltipText: root.tips.next || ""
      enabled: root.canNext
      opacity: enabled ? 1 : 0.4
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(3)
      onClicked: root.nextClicked()
    }
    Button {
      iconText: Glyph.shuffle
      iconSize: Style.font.body
      tooltipText: root.tips.random || ""
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(3)
      onClicked: root.randomClicked()
    }
  }

  Row {
    id: volumeRow
    anchors.right: parent.right
    anchors.verticalCenter: transport.verticalCenter
    spacing: Style.space(2)

    Button {
      id: muteButton
      anchors.verticalCenter: parent.verticalCenter
      iconText: root.muted || root.volume <= 0 ? Glyph.muted : Glyph.volume
      tooltipText: root.muted ? root.tips.unmute : root.tips.mute
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(3)
      onClicked: root.muteToggled()
    }
    PanelSlider {
      id: slider
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(96)
      value: root.volume
      step: 0.05
      trackColor: Style.selectedFillFor(root.fg, root.accent)
      fillColor: root.accent
      knobColor: root.fg
      onMoved: function (v) { root.volumeMoved(v); }
      onReleased: function (v) { root.volumeReleased(v); }
      onRightClicked: root.muteToggled()
    }
    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      onWheel: function (event) {
        if (event.angleDelta.y !== 0) root.volumeStepped(event.angleDelta.y > 0 ? 0.05 : -0.05);
      }
    }
  }
}
