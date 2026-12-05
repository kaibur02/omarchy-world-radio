import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The popup: header, search, globe, country and station lists, now-playing
// footer. Pure view: state comes in through properties, every user action goes
// out as a signal. It never plays, fetches or persists anything itself.
KeyboardPanel {
  id: root

  // ---- in: directory ----
  property var countries: []          // {name, iso, count}
  property var stations: []           // stations of the selected country
  property string selectedIso: ""
  property string selectedName: ""
  property bool loadingCountries: false
  property bool loadingStations: false
  // ---- in: playback ----
  property var currentStation: null
  property string playingIso: ""
  property string nowPlayingText: ""
  property bool playing: false
  property bool buffering: false
  property bool canStop: false
  property bool muted: false
  property real volume: 0.8
  // ---- in: settings and status ----
  property bool hoverPlay: true
  property string statusText: ""
  property string countryError: ""
  property string stationError: ""
  property string playbackError: ""
  property bool hasNextStation: false

  // ---- out ----
  signal closeRequested()
  signal switchPanelRequested(int direction)
  signal reloadRequested()
  signal hoverPlayToggled()
  signal countryHovered(string key, string iso, string name)
  signal countrySelected(string iso, string name)
  signal stationHovered(string key, var station)
  signal hoverExited(string key)
  signal stationClicked(var station)
  // useFirstStation: also start the first listed station when nothing is current.
  signal playToggleRequested(bool useFirstStation)
  signal retryRequested()
  signal nextRequested()
  signal muteToggled()
  signal volumeMoved(real value)
  signal volumeReleased(real value)
  signal gardenRequested()

  property Commons.Translations translations: Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  property PointerMoveGate countryMotion: PointerMoveGate { referenceItem: countryList }
  property PointerMoveGate stationMotion: PointerMoveGate { referenceItem: stationList }
  onFilteredCountriesChanged: if (countryMotion) countryMotion.reset();
  onStationsChanged: if (stationMotion) stationMotion.reset();

  // ---- view state ----
  property string searchText: ""

  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property var globePoints: {
    var out = [];
    for (var i = 0; i < countries.length; i++) {
      var c = countries[i];
      if (!c || c.count < 1) continue;
      var ll = Model.coordFor(c.iso);
      // Keep the raw API name for station fetches (the API matches exact
      // names like "The United States Of America"); `display` is for paint.
      out.push({ iso: c.iso, name: c.name, display: Model.prettyCountry(c.name), lat: ll[0], lon: ll[1], count: c.count });
    }
    return out;
  }
  readonly property var filteredCountries: {
    var q = searchText.trim().toLowerCase();
    var out = [];
    for (var i = 0; i < countries.length; i++) {
      var c = countries[i];
      if (q !== "" && String(Model.prettyCountry(c.name)).toLowerCase().indexOf(q) < 0
          && String(c.iso).toLowerCase().indexOf(q) < 0) continue;
      out.push(c);
    }
    return out;
  }

  focusTarget: keyCatcher
  contentWidth: root.fittedContentWidth(Style.space(920))
  contentHeight: root.fittedContentHeight(sheet.implicitHeight, Style.space(700))

  PanelKeyCatcher {
    id: keyCatcher
    anchors.fill: parent
    onCloseRequested: root.closeRequested()
    onTabRequested: function (direction) { root.switchPanelRequested(direction); }
    onTextKey: function (t) {
      if (t === "/") { searchField.forceActiveFocus(); }
      else if (t === " ") root.playToggleRequested(false);
    }

    Flickable {
      id: sheetFlick
      anchors.fill: parent
      contentWidth: width
      contentHeight: sheet.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height

      Column {
        id: sheet
        width: sheetFlick.width
        spacing: Style.space(10)

        // ---- Hero ----
        PanelHero {
          width: parent.width
          title: strings.t("panel.title")
          meta: {
            const total = root.countries.length;
            if (!total) return strings.t("panel.loadingDial");
            const summary = root.playing || root.buffering ? root.statusText : strings.t("widget.hint");
            return strings.tn("panel.summary", total).arg(Commons.I18n.formatNumber(total)).arg(summary);
          }
          foreground: root.fg
          fontFamily: root.fontFamily
          iconComponent: Component {
            Text {
              text: ""
              color: root.playing ? Commons.Color.accent : root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              verticalAlignment: Text.AlignVCenter
              Behavior on color { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
            }
          }
          trailingControl: Component {
            Row {
              spacing: Style.space(8)
              Button {
                text: strings.t(root.hoverPlay ? "panel.hoverOn" : "panel.hoverOff")
                fontSize: Style.font.caption
                bordered: true
                selected: root.hoverPlay
                onClicked: root.hoverPlayToggled()
              }
              Button {
                text: "↻"
                fontSize: Style.font.body
                bordered: true
                tooltipText: strings.t("panel.reload")
                onClicked: root.reloadRequested()
              }
              Button {
                text: "✕"
                fontSize: Style.font.body
                bordered: true
                tooltipText: strings.t("panel.close")
                onClicked: root.closeRequested()
              }
            }
          }
        }

        // ---- Search + counts ----
        Row {
          width: parent.width
          spacing: Style.space(8)
          TextField {
            id: searchField
            width: parent.width - countLabel.width - parent.spacing
            placeholderText: root.countries.length
              ? strings.tn("panel.searchCount", root.countries.length).arg(Commons.I18n.formatNumber(root.countries.length))
              : strings.t("panel.search")
            text: root.searchText
            font.family: root.fontFamily
            onTextChanged: root.searchText = text
            onAccepted: {
              if (filteredCountries.length > 0)
                root.countrySelected(filteredCountries[0].iso, filteredCountries[0].name);
            }
          }
          Text {
            id: countLabel
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("panel.found").arg(Commons.I18n.formatNumber(root.filteredCountries.length))
            color: Util.alpha(root.fg, 0.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        // ---- Main: globe + lists ----
        Row {
          width: parent.width
          spacing: Style.space(12)

          // Globe card.
          Rectangle {
            width: Math.min(Style.space(430), parent.width * 0.47)
            height: Style.space(430)
            radius: Style.cornerRadius
            color: Util.alpha(root.fg, 0.045)
            border.width: 1
            border.color: Util.alpha(Commons.Color.popups.border, 0.8)
            Behavior on color { ColorAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }

            Globe {
              id: globe
              visible: root.open
              anchors.fill: parent
              anchors.margins: Style.space(6)
              points: root.globePoints
              selectedIso: root.selectedIso
              playingIso: root.playingIso
              property string previewKey: ""
              onHoveredIsoChanged: {
                if (previewKey) root.hoverExited(previewKey);
                previewKey = hoveredIso ? "globe:" + hoveredIso : "";
              }
              onPointHovered: function (p) { root.countryHovered(previewKey, p.iso, p.name); }
              onPointSelected: function (p) { root.countrySelected(p.iso, p.name); }
              TapHandler {
                gesturePolicy: TapHandler.DragThreshold
                onPressedChanged: if (pressed && globe.previewKey) root.hoverExited(globe.previewKey);
              }
            }
          }

          // Right column: countries over stations.
          Column {
            width: parent.width - Style.space(430) - Style.space(12) > 200
              ? parent.width - Math.min(Style.space(430), parent.width * 0.47) - Style.space(12)
              : 200
            spacing: Style.space(8)

            PanelSectionHeader {
              text: strings.t("panel.countries")
              foreground: root.fg
              fontFamily: root.fontFamily
            }
            Rectangle {
              width: parent.width
              height: Style.space(168)
              radius: Style.cornerRadius
              color: Util.alpha(root.fg, 0.045)
              border.width: 1
              border.color: Util.alpha(root.fg, 0.14)
              clip: true

              Text {
                visible: root.countries.length === 0 && !root.loadingCountries && root.countryError === ""
                anchors.centerIn: parent
                text: "…"
                color: Util.alpha(root.fg, 0.5)
                font.family: root.fontFamily
              }
              Text {
                visible: root.loadingCountries && root.countries.length === 0
                anchors.centerIn: parent
                text: strings.t("directory.loading")
                color: Util.alpha(root.fg, 0.6)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.italic: true
              }
              Text {
                visible: root.countryError !== "" && root.countries.length === 0
                anchors.centerIn: parent
                width: parent.width - Style.space(24)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.countryError
                color: Commons.Color.urgent
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Flickable {
                anchors.fill: parent
                anchors.margins: Style.space(4)
                contentWidth: width
                id: countryList
                onMovementStarted: root.hoverExited("")
                contentHeight: countryCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                Column {
                  id: countryCol
                  width: parent.width
                  Repeater {
                    model: root.filteredCountries.slice(0, 200)
                    Rectangle {
                      required property var modelData
                      required property int index
                      width: countryCol.width
                      height: Style.space(30)
                      radius: Style.cornerRadius
                      color: modelData.iso === root.selectedIso
                        ? Style.selectedFillFor(root.fg, Commons.Color.accent)
                        : (rowHover.containsMouse ? Style.hoverFillFor(root.fg, Commons.Color.accent) : "transparent")
                      Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

                      Row {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: Style.space(10)
                        anchors.rightMargin: Style.space(10)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(8)
                        Rectangle {
                          width: 8; height: 8; radius: 4
                          anchors.verticalCenter: parent.verticalCenter
                          color: modelData.iso === root.playingIso ? Commons.Color.accent
                            : (modelData.iso === root.selectedIso ? root.fg : Util.alpha(root.fg, 0.35))
                          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
                        }
                        Text {
                          textFormat: Text.PlainText
                          width: parent.width - 8 - countText.width - 24
                          text: Model.prettyCountry(modelData.name)
                          color: root.fg
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.body
                          elide: Text.ElideRight
                        }
                        Text {
                          id: countText
                          text: Commons.I18n.formatNumber(modelData.count)
                          color: Util.alpha(root.fg, 0.55)
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                        }
                      }
                      MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        readonly property string hoverKey: "country:" + modelData.iso
                        property bool hoverReported: false
                        onPositionChanged: function (mouse) {
                          if (pressed || countryList.moving || !countryMotion.moved(rowHover, mouse) || hoverReported) return;
                          hoverReported = true;
                          root.countryHovered(hoverKey, modelData.iso, modelData.name);
                        }
                        onExited: {
                          hoverReported = false;
                          root.hoverExited(hoverKey);
                        }
                        onPressed: root.hoverExited(hoverKey)
                        onClicked: root.countrySelected(modelData.iso, modelData.name)
                      }
                    }
                  }
                }
              }
            }

            PanelSectionHeader {
              text: root.selectedName
                ? strings.t("panel.countryStations").arg(Model.prettyCountry(root.selectedName).toUpperCase())
                : strings.t("panel.stations")
              foreground: root.fg
              fontFamily: root.fontFamily
            }
            Rectangle {
              width: parent.width
              height: Style.space(196)
              radius: Style.cornerRadius
              color: Util.alpha(root.fg, 0.045)
              border.width: 1
              border.color: Util.alpha(root.fg, 0.14)
              clip: true

              Text {
                visible: root.loadingStations
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("directory.loadingStations").arg(Model.prettyCountry(root.selectedName))
                color: Util.alpha(root.fg, 0.6)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.italic: true
              }
              Text {
                visible: !root.loadingStations && root.stations.length === 0
                anchors.centerIn: parent
                width: parent.width - Style.space(24)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: root.stationError || strings.t("directory.stationsHint")
                color: root.stationError ? Commons.Color.urgent : Util.alpha(root.fg, 0.5)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Flickable {
                anchors.fill: parent
                anchors.margins: Style.space(4)
                contentWidth: width
                id: stationList
                onMovementStarted: root.hoverExited("")
                contentHeight: stationCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                Column {
                  id: stationCol
                  width: parent.width
                  Repeater {
                    model: root.stations
                    Rectangle {
                      required property var modelData
                      width: stationCol.width
                      height: Style.space(40)
                      radius: Style.cornerRadius
                      color: (root.currentStation && modelData.uuid === root.currentStation.uuid)
                        ? Style.selectedFillFor(root.fg, Commons.Color.accent)
                        : (stHover.containsMouse ? Style.hoverFillFor(root.fg, Commons.Color.accent) : "transparent")
                      Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

                      Row {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: Style.space(10)
                        anchors.rightMargin: Style.space(10)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(8)
                        Text {
                          text: (root.currentStation && modelData.uuid === root.currentStation.uuid && root.playing) ? "▶" : "♫"
                          width: Style.space(16)
                          color: (root.currentStation && modelData.uuid === root.currentStation.uuid) ? Commons.Color.accent : Util.alpha(root.fg, 0.55)
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.body
                          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
                        }
                        Column {
                          width: parent.width - Style.space(16) - Style.space(8)
                          spacing: 1
                          Text {
                            textFormat: Text.PlainText
                            width: parent.width
                            text: modelData.name
                            color: root.fg
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.body
                            elide: Text.ElideRight
                          }
                          Text {
                            textFormat: Text.PlainText
                            width: parent.width
                            text: (modelData.state ? modelData.state + " · " : "") + Model.streamMeta(modelData)
                            color: Util.alpha(root.fg, 0.55)
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            elide: Text.ElideRight
                          }
                        }
                      }
                      MouseArea {
                        id: stHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        readonly property string hoverKey: "station:" + modelData.uuid
                        property bool hoverReported: false
                        onPositionChanged: function (mouse) {
                          if (pressed || stationList.moving || !stationMotion.moved(stHover, mouse) || hoverReported) return;
                          hoverReported = true;
                          root.stationHovered(hoverKey, modelData);
                        }
                        onExited: {
                          hoverReported = false;
                          root.hoverExited(hoverKey);
                        }
                        onPressed: root.hoverExited(hoverKey)
                        onClicked: root.stationClicked(modelData)
                      }
                    }
                  }
                }
              }
            }
          }
        }

        // ---- Now playing footer ----
        PanelSeparator { foreground: root.fg }
        Row {
          visible: root.playbackError !== ""
          spacing: Style.space(8)
          Button {
            text: strings.t("player.retry")
            bordered: true
            onClicked: root.retryRequested()
          }
          Button {
            text: strings.t("player.next")
            bordered: true
            enabled: root.hasNextStation
            onClicked: root.nextRequested()
          }
        }
        Row {
          width: parent.width
          spacing: Style.space(10)

          Button {
            id: transport
            text: root.canStop ? "⏹" : "▶"
            fontSize: Style.font.title
            bordered: true
            tooltipText: strings.t(root.canStop ? "player.stop" : "player.play")
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.playToggleRequested(true)
          }
          Column {
            width: Math.max(0, parent.width - transport.width - mute.width - volSlider.width - garden.width - parent.spacing * 4)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: root.buffering ? root.statusText : root.nowPlayingText
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: root.playing
              elide: Text.ElideRight
            }
            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: root.playbackError || root.countryError || (root.buffering ? "" : root.statusText)
              color: root.playbackError || root.countryError ? Commons.Color.urgent : Util.alpha(root.fg, 0.6)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
          Button {
            id: mute
            text: root.muted ? "󰝟" : "󰕾"
            fontSize: Style.font.title
            bordered: false
            tooltipText: strings.t(root.muted ? "player.unmute" : "player.mute")
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.muteToggled()
          }
          PanelSlider {
            id: volSlider
            width: Style.space(120)
            anchors.verticalCenter: parent.verticalCenter
            bar: root.bar
            value: root.volume
            onMoved: function (v) { root.volumeMoved(v); }
            onReleased: function (v) { root.volumeReleased(v); }
          }
          Button {
            id: garden
            text: strings.t("panel.garden")
            fontSize: Style.font.caption
            bordered: true
            tooltipText: strings.t("panel.openGarden")
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.gardenRequested()
          }
        }

        Item { width: parent.width; height: Style.space(2) }
      }
    }
  }
}
