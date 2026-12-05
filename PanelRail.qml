import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PanelGlyphs.js" as Glyph

// The right rail: search field, four tabs and the list under them. It owns no
// data. The panel hands in the rows for the current tab and receives intents.
Item {
  id: root

  // ---- in ----
  property var tabLabels: []
  property int tabIndex: 0
  property string searchText: ""
  property string placeholder: ""
  property string clearTip: ""
  property string favoriteTip: ""
  property string unfavoriteTip: ""
  // Rows for the current tab: stations (tabs 0, 2, 3) or countries (tab 1).
  property var stationRows: []
  property var countryRows: []
  property string listHeader: ""
  property bool loading: false
  property string loadingText: ""
  property string errorText: ""
  property string emptyTitle: ""
  property string emptyHint: ""
  property string retryText: ""
  property var currentStation: null
  property bool playing: false
  property bool buffering: false
  property bool failed: false
  property var favoriteIds: ({})
  property string selectedIso: ""
  property string playingIso: ""
  property bool keyboardCursor: false
  property int cursorIndex: -1

  // ---- out ----
  signal tabRequested(int index)
  signal searchEdited(string text)
  signal searchAccepted()
  signal searchLeft()
  signal searchNavigatedDown()
  signal stationActivated(var station)
  signal favoriteToggled(var station)
  signal countryChosen(string iso, string name)
  signal stationHovered(string key, var station)
  signal countryHovered(string key, string iso, string name)
  signal hoverExited(string key)
  signal pointerTookCursor()
  signal reloadRequested()

  readonly property bool countryTab: tabIndex === 1
  readonly property int rowCount: countryTab ? countryRows.length : stationRows.length
  readonly property alias searchField: searchInput
  readonly property color fg: Commons.Color.popups.text

  property PointerMoveGate stationMotion: PointerMoveGate { referenceItem: stationList }
  property PointerMoveGate countryMotion: PointerMoveGate { referenceItem: countryList }
  onStationRowsChanged: if (stationMotion) stationMotion.reset()
  onCountryRowsChanged: if (countryMotion) countryMotion.reset()

  function focusSearch() { searchInput.forceActiveFocus(); searchInput.selectAll(); }
  function scrollToCursor() {
    if (cursorIndex < 0) return;
    const view = countryTab ? countryList : stationList;
    view.positionViewAtIndex(cursorIndex, ListView.Contain);
  }
  onCursorIndexChanged: scrollToCursor()

  // ---- search ----
  TextField {
    id: searchInput
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    height: Style.space(32)
    verticalPadding: Style.space(5)
    trailingPadding: Style.space(30)
    foreground: root.fg
    placeholderText: root.placeholder
    selectByMouse: true
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    onTextChanged: if (text !== root.searchText) root.searchEdited(text)
    // Typing replaces any binding, so mirror panel-side changes (clear, country pick) by hand.
    Connections {
      target: root
      function onSearchTextChanged() { if (searchInput.text !== root.searchText) searchInput.text = root.searchText; }
    }
    onAccepted: root.searchAccepted()
    Keys.onEscapePressed: function (event) { root.searchLeft(); event.accepted = true; }
    Keys.onDownPressed: function (event) { root.searchNavigatedDown(); event.accepted = true; }

    Item {
      visible: searchInput.text !== ""
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(28)
      height: parent.height
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: Glyph.close
        color: root.fg
        opacity: clearArea.containsMouse ? 0.9 : 0.55
        font.family: Style.font.family
        font.pixelSize: Style.font.icon
      }
      MouseArea {
        id: clearArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { root.searchEdited(""); searchInput.forceActiveFocus(); }
      }
      ToolTip.visible: clearArea.containsMouse && root.clearTip !== ""
      ToolTip.text: root.clearTip
      ToolTip.delay: 400
    }
  }

  // ---- tabs ----
  Item {
    id: tabBar
    anchors.top: searchInput.bottom
    anchors.topMargin: Style.space(6)
    anchors.left: parent.left
    anchors.right: parent.right
    height: Style.space(30)

    Row {
      id: tabRow
      anchors.fill: parent
      Repeater {
        model: root.tabLabels
        Item {
          id: tab
          required property string modelData
          required property int index
          width: tabRow.width / Math.max(1, root.tabLabels.length)
          height: tabRow.height
          readonly property bool current: index === root.tabIndex
          Text {
            anchors.centerIn: parent
            width: parent.width - Style.space(8)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: tab.modelData
            elide: Text.ElideRight
            color: tab.current ? root.fg : Util.alpha(root.fg, tabArea.containsMouse ? 0.85 : 0.58)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: tab.current
            Behavior on color { ColorAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
          }
          MouseArea {
            id: tabArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.tabRequested(tab.index)
          }
        }
      }
    }
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: Util.alpha(root.fg, 0.12)
    }
    Rectangle {
      id: underline
      readonly property real cell: tabRow.width / Math.max(1, root.tabLabels.length)
      anchors.bottom: parent.bottom
      height: Style.space(2)
      x: root.tabIndex * cell + Style.space(10)
      width: Math.max(0, cell - Style.space(20))
      color: Commons.Color.accent
      Behavior on x {
        NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }
    }
  }

  // ---- list area ----
  Item {
    id: body
    anchors.top: tabBar.bottom
    anchors.topMargin: Style.space(4)
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    clip: true

    Text {
      id: headerLabel
      visible: text !== "" && !root.countryTab
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      topPadding: Style.space(6)
      bottomPadding: Style.space(4)
      height: visible ? Style.space(34) : 0
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: root.listHeader
      elide: Text.ElideRight
      color: Util.alpha(root.fg, 0.58)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.6
    }

    ListView {
      id: stationList
      anchors.top: headerLabel.bottom
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      visible: !root.countryTab
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      reuseItems: true
      model: root.countryTab ? [] : root.stationRows
      onMovementStarted: root.hoverExited("")
      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
      delegate: StationRow {
        id: srow
        required property var modelData
        required property int index
        width: ListView.view.width
        station: modelData
        foreground: root.fg
        current: !!root.currentStation && modelData.uuid === root.currentStation.uuid
        playing: root.playing
        buffering: root.buffering
        failed: root.failed
        favorite: !!root.favoriteIds[modelData.uuid]
        hasCursor: root.keyboardCursor && index === root.cursorIndex
        gate: root.stationMotion
        scrolling: stationList.moving
        onActivated: root.stationActivated(modelData)
        onFavoriteToggled: root.favoriteToggled(modelData)
        onTuneHovered: root.stationHovered("station:" + modelData.uuid, modelData)
        onHoverEnded: root.hoverExited("station:" + modelData.uuid)
        onPointerEntered: root.pointerTookCursor()
      }
    }

    ListView {
      id: countryList
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      visible: root.countryTab
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      reuseItems: true
      model: root.countryTab ? root.countryRows : []
      onMovementStarted: root.hoverExited("")
      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
      delegate: CountryRow {
        id: crow
        required property var modelData
        required property int index
        width: ListView.view.width
        foreground: root.fg
        iso: modelData.iso
        name: modelData.name
        count: modelData.count
        selected: modelData.iso === root.selectedIso
        playing: modelData.iso === root.playingIso
        hasCursor: root.keyboardCursor && index === root.cursorIndex
        gate: root.countryMotion
        scrolling: countryList.moving
        onActivated: root.countryChosen(modelData.iso, modelData.name)
        onTuneHovered: root.countryHovered("country:" + modelData.iso, modelData.iso, modelData.name)
        onHoverEnded: root.hoverExited("country:" + modelData.iso)
        onPointerEntered: root.pointerTookCursor()
      }
    }

    // Empty, loading and error states share one centred stack.
    Column {
      id: notice
      visible: root.rowCount === 0
      anchors.centerIn: parent
      width: parent.width - Style.space(40)
      spacing: Style.space(6)

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        visible: text !== ""
        text: root.errorText !== "" ? root.errorText : root.loading ? root.loadingText : root.emptyTitle
        color: root.errorText !== "" ? Commons.Color.urgent : Util.alpha(root.fg, root.loading ? 0.6 : 0.78)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.italic: root.loading && root.errorText === ""
      }
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        visible: text !== "" && !root.loading && root.errorText === ""
        text: root.emptyHint
        color: Util.alpha(root.fg, 0.5)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
      Button {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.errorText !== "" && root.retryText !== ""
        text: root.retryText
        iconText: Glyph.refresh
        bordered: true
        fontSize: Style.font.bodySmall
        onClicked: root.reloadRequested()
      }
    }
  }
}
