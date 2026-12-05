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
  property bool muted: false
  property real volume: 0.8
  // ---- in: settings and status ----
  property bool hoverPlay: true
  property string statusText: ""
  property string errorText: ""

  // ---- out ----
  signal closeRequested()
  signal switchPanelRequested(int direction)
  signal reloadRequested()
  signal hoverPlayToggled()
  signal countryHovered(string iso, string name)
  signal countrySelected(string iso, string name)
  signal stationHovered(var station)
  signal stationClicked(var station)
  // useFirstStation: also start the first listed station when nothing is current.
  signal playToggleRequested(bool useFirstStation)
  signal muteToggled()
  signal volumeMoved(real value)
  signal volumeReleased(real value)
  signal gardenRequested()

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
          title: "WORLD RADIO"
          meta: countries.length > 0
            ? (countries.length + " countries · " + (playing ? ("LIVE · " + nowPlayingText) : (buffering ? "tuning…" : "hover the globe to tune in")))
            : "loading the dial…"
          foreground: root.fg
          fontFamily: root.fontFamily
          iconComponent: Component {
            Text {
              text: ""
              color: root.playing ? Commons.Color.accent : root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              verticalAlignment: Text.AlignVCenter
              Behavior on color { ColorAnimation { duration: 240 } }
            }
          }
          trailingControl: Component {
            Row {
              spacing: Style.space(8)
              Button {
                text: root.hoverPlay ? "hover ▶ on" : "hover ▶ off"
                fontSize: Style.font.caption
                bordered: true
                selected: root.hoverPlay
                onClicked: root.hoverPlayToggled()
              }
              Button {
                text: "↻"
                fontSize: Style.font.body
                bordered: true
                tooltipText: "Reload countries"
                onClicked: root.reloadRequested()
              }
              Button {
                text: "✕"
                fontSize: Style.font.body
                bordered: true
                tooltipText: "Close"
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
            placeholderText: "Search " + (countries.length > 0 ? countries.length : "…") + " countries…  ( / )"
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
            text: filteredCountries.length + " found"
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
            Behavior on color { ColorAnimation { duration: 240 } }

            Globe {
              id: globe
              anchors.fill: parent
              anchors.margins: Style.space(6)
              points: root.globePoints
              selectedIso: root.selectedIso
              playingIso: root.playingIso
              onPointHovered: function (p) { if (root.hoverPlay) root.countryHovered(p.iso, p.name); }
              onPointSelected: function (p) { root.countrySelected(p.iso, p.name); }
            }
          }

          // Right column: countries over stations.
          Column {
            width: parent.width - Style.space(430) - Style.space(12) > 200
              ? parent.width - Math.min(Style.space(430), parent.width * 0.47) - Style.space(12)
              : 200
            spacing: Style.space(8)

            PanelSectionHeader {
              text: "COUNTRIES"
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
                visible: root.countries.length === 0 && !root.loadingCountries && root.errorText === ""
                anchors.centerIn: parent
                text: "…"
                color: Util.alpha(root.fg, 0.5)
                font.family: root.fontFamily
              }
              Text {
                visible: root.loadingCountries
                anchors.centerIn: parent
                text: "Loading countries…"
                color: Util.alpha(root.fg, 0.6)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.italic: true
              }
              Text {
                visible: root.errorText !== "" && root.countries.length === 0
                anchors.centerIn: parent
                width: parent.width - 24
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.errorText
                color: Commons.Color.urgent
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Flickable {
                anchors.fill: parent
                anchors.margins: Style.space(4)
                contentWidth: width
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
                      Behavior on color { ColorAnimation { duration: 120 } }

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
                          Behavior on color { ColorAnimation { duration: 200 } }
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
                          text: modelData.count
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
                        onContainsMouseChanged: {
                          // Hover mode off: hover only highlights, selection
                          // and playback are click-only.
                          if (containsMouse && root.hoverPlay) root.countryHovered(modelData.iso, modelData.name);
                        }
                        onClicked: root.countrySelected(modelData.iso, modelData.name)
                      }
                    }
                  }
                }
              }
            }

            PanelSectionHeader {
              text: (root.selectedName !== "" ? Model.prettyCountry(root.selectedName).toUpperCase() + " · " : "") + "LIVE STATIONS"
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
                text: "Tuning " + Model.prettyCountry(root.selectedName) + "…"
                color: Util.alpha(root.fg, 0.6)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.italic: true
              }
              Text {
                visible: !root.loadingStations && root.stations.length === 0
                anchors.centerIn: parent
                text: "Hover a country to list its stations"
                color: Util.alpha(root.fg, 0.5)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Flickable {
                anchors.fill: parent
                anchors.margins: Style.space(4)
                contentWidth: width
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
                      Behavior on color { ColorAnimation { duration: 120 } }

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
                          Behavior on color { ColorAnimation { duration: 200 } }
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
                        onContainsMouseChanged: {
                          if (containsMouse) root.stationHovered(modelData);
                        }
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
          width: parent.width
          spacing: Style.space(10)

          Button {
            text: root.playing ? "⏹" : "▶"
            fontSize: Style.font.title
            bordered: true
            tooltipText: root.playing ? "Stop" : "Play"
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.playToggleRequested(true)
          }
          Column {
            width: parent.width - Style.space(44) * 3 - Style.space(120) - 40
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: root.buffering ? ("Tuning… " + (root.currentStation ? root.currentStation.name : "")) : root.nowPlayingText
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: root.playing
              elide: Text.ElideRight
            }
            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: root.errorText !== "" ? root.errorText : root.statusText
              color: root.errorText !== "" ? Commons.Color.urgent : Util.alpha(root.fg, 0.6)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
          Button {
            text: root.muted ? "󰝟" : "󰕾"
            fontSize: Style.font.title
            bordered: false
            tooltipText: root.muted ? "Unmute" : "Mute"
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
            text: "garden ↗"
            fontSize: Style.font.caption
            bordered: true
            tooltipText: "Open radio.garden in browser"
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.gardenRequested()
          }
        }

        Item { width: parent.width; height: Style.space(2) }
      }
    }
  }
}
