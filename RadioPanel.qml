import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "PanelGlyphs.js" as Glyph

// The popup: full-height globe on the left, a tabbed rail (search, Stations,
// Countries, Favorites, Recent) and the player footer on the right. Pure view:
// state comes in through properties, every user action goes out as a signal.
// It never plays, fetches or persists anything itself.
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
  property bool surfEnabled: true
  property bool surfActive: false
  property bool surfSound: false
  property bool showSurfHint: false
  property string surfDwellKey: ""
  property string statusText: ""
  property string countryError: ""
  property string stationError: ""
  property string playbackError: ""
  property bool hasNextStation: false
  // ---- in: library, search and media (panel contract v2; all default safe) ----
  property var favorites: []
  property var favoriteIds: ({})
  property var recents: []
  property bool libraryProtected: false
  property var searchResults: []
  property bool searching: false
  property string searchError: ""
  property bool canNext: false
  property bool canPrevious: false
  property bool playbackFailed: false
  property string nowTitle: ""
  // ---- in: globe options (not part of the contract; forwarded to the globe) ----
  property bool autoSpin: false
  property bool showTerminator: false

  // ---- out ----
  signal closeRequested()
  signal switchPanelRequested(int direction)
  signal reloadRequested()
  signal surfToggled()
  signal surfSoundToggled()
  signal countryHovered(string key, string iso, string name)
  signal countrySelected(string iso, string name)
  signal stationHovered(string key, var station, var queue)
  signal hoverExited(string key)
  // Kept for the existing wiring: a click on a station of the selected
  // country. The glue should move to stationActivated, which covers every tab.
  signal stationClicked(var station)
  // useFirstStation: also start the first listed station when nothing is current.
  signal playToggleRequested(bool useFirstStation)
  signal retryRequested()
  signal nextRequested()
  signal muteToggled()
  signal volumeMoved(real value)
  signal volumeReleased(real value)
  // The old footer link. The panel no longer shows it; the signal stays so
  // existing handlers keep loading.
  signal gardenRequested()
  signal favoriteToggled(var station)
  signal searchRequested(string query)
  signal previousRequested()
  signal randomRequested()
  signal stationActivated(var station)

  property Commons.Translations translations: Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- view state ----
  property string searchText: ""
  property int tabIndex: 0
  property int cursorIndex: -1
  property bool keyboardCursor: false
  property bool helpOpen: false
  property string requestedQuery: ""
  property real pendingVolume: -1
  property bool enterPressed: false

  readonly property color fg: Commons.Color.popups.text
  readonly property string trimmedSearch: searchText.trim()
  readonly property bool searchActive: tabIndex === 0 && trimmedSearch.length >= 2
  readonly property var globePoints: {
    let out = [];
    for (let i = 0; i < countries.length; i++) {
      let c = countries[i];
      if (!c || c.count < 1) continue;
      let ll = Model.coordFor(c.iso);
      // Keep the raw API name for station fetches (the API matches exact
      // names like "The United States Of America"); `display` is for paint.
      out.push({ iso: c.iso, name: c.name, display: Model.prettyCountry(c.name), lat: ll[0], lon: ll[1], count: c.count });
    }
    return out;
  }
  readonly property var displayByIso: {
    let out = ({});
    for (let i = 0; i < globePoints.length; i++) out[globePoints[i].iso] = globePoints[i].display;
    return out;
  }
  // Station dots for the zoomed globe: the selected country's stations that
  // carry coordinates (geo_lat / geo_long).
  readonly property var stationDots: {
    let out = [];
    for (let i = 0; i < stations.length && out.length < 400; i++) {
      let s = stations[i];
      if (!s) continue;
      let lat = Number(s.geo_lat), lon = Number(s.geo_long);
      if (!isFinite(lat) || !isFinite(lon) || (lat === 0 && lon === 0)) continue;
      out.push({ uuid: s.uuid, iso: s.countrycode, name: s.name, lat: lat, lon: lon, count: 1 });
    }
    return out;
  }
  readonly property var filteredCountries: {
    var q = searchText.trim().toLowerCase();
    let out = [];
    for (let i = 0; i < countries.length; i++) {
      let c = countries[i];
      if (q !== "" && String(Model.prettyCountry(c.name)).toLowerCase().indexOf(q) < 0
          && String(c.iso).toLowerCase().indexOf(q) < 0) continue;
      out.push(c);
    }
    return out;
  }
  readonly property var favoriteRows: filterStations(favorites, trimmedSearch)
  readonly property var recentRows: filterStations(recents, trimmedSearch)
  readonly property var stationRows: tabIndex === 2 ? favoriteRows
    : tabIndex === 3 ? recentRows
    : searchActive ? searchResults : stations
  readonly property int rowCount: tabIndex === 1 ? filteredCountries.length : stationRows.length
  readonly property bool failed: playbackFailed || playbackError !== ""
  readonly property bool nextAvailable: canNext || hasNextStation
  readonly property bool currentFavorite: !!currentStation && !!favoriteIds[currentStation.uuid]

  function filterStations(list, query) {
    var rows = Array.isArray(list) ? list : [];
    var q = String(query || "").toLowerCase();
    if (q === "") return rows;
    let out = [];
    for (let i = 0; i < rows.length; i++) {
      let s = rows[i];
      if (!s) continue;
      let tags = Array.isArray(s.tags) ? s.tags.join(" ") : String(s.tags || "");
      let hay = (String(s.name || "") + " " + String(s.country || "") + " " + String(s.state || "")
        + " " + String(s.countrycode || "") + " " + tags).toLowerCase();
      if (hay.indexOf(q) >= 0) out.push(s);
    }
    return out;
  }

  // ---- search ----
  onSearchTextChanged: { cursorIndex = -1; syncSearch(); }
  onTabIndexChanged: syncSearch()
  onStationsChanged: cursorIndex = -1
  onSearchResultsChanged: cursorIndex = -1

  function syncSearch() {
    var q = tabIndex === 0 && searchText.trim().length >= 2 ? searchText.trim() : "";
    if (q === requestedQuery) { searchTimer.stop(); return; }
    if (q === "") {
      searchTimer.stop();
      requestedQuery = "";
      searchRequested("");
    } else {
      searchTimer.restart();
    }
  }

  // ---- actions ----
  function focusKeys() { Qt.callLater(function () { if (keys) keys.forceActiveFocus(); }); }
  function setTab(index) {
    var next = Math.max(0, Math.min(3, index));
    if (next === tabIndex) return;
    tabIndex = next;
    cursorIndex = -1;
    keyboardCursor = false;
  }
  function stepTab(delta) { setTab((tabIndex + delta + 4) % 4); }
  function chooseCountry(iso, name) {
    searchText = "";
    setTab(0);
    cursorIndex = -1;
    globeCardView.flyToIso(iso);
    root.countrySelected(iso, name);
    focusKeys();
  }
  function activateStation(station) {
    if (!station) return;
    root.stationActivated(station);
    if (tabIndex === 0 && !searchActive) root.stationClicked(station);
  }
  function moveCursor(delta) {
    if (rowCount === 0) return;
    keyboardCursor = true;
    cursorIndex = cursorIndex < 0 ? (delta > 0 ? 0 : rowCount - 1)
      : Math.max(0, Math.min(rowCount - 1, cursorIndex + delta));
  }
  function cursorStation() {
    if (tabIndex === 1) return null;
    let i = keyboardCursor && cursorIndex >= 0 ? cursorIndex : -1;
    return i >= 0 && i < stationRows.length ? stationRows[i] : null;
  }
  function activateCursor() {
    let i = cursorIndex >= 0 ? cursorIndex : 0;
    if (tabIndex === 1) {
      if (i < filteredCountries.length) chooseCountry(filteredCountries[i].iso, filteredCountries[i].name);
    } else if (i < stationRows.length) {
      activateStation(stationRows[i]);
    }
  }
  function toggleFavoriteAtCursor() {
    let s = cursorStation() || currentStation;
    if (s) root.favoriteToggled(s);
  }
  function stepVolume(delta) {
    var base = pendingVolume >= 0 ? pendingVolume : volume;
    var next = Math.round(Math.max(0, Math.min(1, base + delta)) * 100) / 100;
    pendingVolume = next;
    root.volumeMoved(next);
    volumeCommit.restart();
  }
  function handleEscape() {
    if (helpOpen) helpOpen = false;
    else if (searchText !== "") searchText = "";
    else root.closeRequested();
  }
  function recenterGlobe() {
    var iso = playingIso || selectedIso;
    let s = currentStation;
    if (playing && s && isFinite(Number(s.geo_lat)) && isFinite(Number(s.geo_long))
        && !(Number(s.geo_lat) === 0 && Number(s.geo_long) === 0)) {
      globeCardView.recenter(Number(s.geo_lat), Number(s.geo_long));
    } else if (iso) {
      let ll = Model.coordFor(iso);
      globeCardView.recenter(ll[0], ll[1]);
    } else {
      globeCardView.recenter(NaN, NaN);
    }
  }
  onOpenChanged: if (!open) {
    searchText = "";
    helpOpen = false;
    keyboardCursor = false;
    cursorIndex = -1;
  }

  // Follow a tune that did not come from the globe under the pointer (Random,
  // media keys, the rail).
  onPlayingIsoChanged: if (open && playingIso !== "" && globeCardView.hoveredIso === "") globeCardView.flyToIso(playingIso)

  // Timers are not Items, so they live under a plain holder.
  Item {
    visible: false
    Timer {
      id: searchTimer
      interval: 250
      onTriggered: {
        var q = root.searchActive ? root.trimmedSearch : "";
        if (q === root.requestedQuery) return;
        root.requestedQuery = q;
        root.searchRequested(q);
      }
    }

    Timer {
      id: volumeCommit
      interval: 400
      onTriggered: {
        var v = root.pendingVolume;
        root.pendingVolume = -1;
        if (v >= 0) root.volumeReleased(v);
      }
    }
  }

  // ---- derived text ----
  readonly property string placeLine: {
    if (globeCardView.hoveredIso !== "") return displayByIso[globeCardView.hoveredIso] || globeCardView.hoveredIso;
    if (currentStation) return Model.stationLabel(currentStation) || currentStation.name;
    if (!countries.length) return strings.t("panel.loadingDial");
    return strings.tn("panel.countryCount", countries.length).arg(Commons.I18n.formatNumber(countries.length));
  }
  readonly property var tabLabels: [
    strings.t("tab.stations"), strings.t("tab.countries"), strings.t("tab.favorites"), strings.t("tab.recent")
  ]
  readonly property string listHeader: {
    if (tabIndex !== 0) return "";
    if (searchActive) {
      let n = searchResults.length;
      return strings.tn("panel.results", n).arg(Commons.I18n.formatNumber(n)) + " · “" + trimmedSearch + "”";
    }
    if (!selectedName) return "";
    return (Model.prettyCountry(selectedName) + " · "
      + strings.tn("panel.stationCount", stations.length).arg(Commons.I18n.formatNumber(stations.length))).toUpperCase();
  }
  readonly property string loadingText: tabIndex === 1 ? strings.t("directory.loading")
    : searchActive ? strings.t("panel.searching")
    : strings.t("directory.loadingStations").arg(Model.prettyCountry(selectedName))
  readonly property bool railLoading: tabIndex === 1 ? loadingCountries && countries.length === 0
    : tabIndex === 0 ? (searchActive ? searching : loadingStations) : false
  readonly property string railError: tabIndex === 1 ? countryError
    : tabIndex === 0 ? (searchActive ? searchError : stationError)
    : libraryProtected ? strings.t("library.readOnly") : ""
  readonly property string emptyTitle: {
    if (tabIndex === 1) return strings.t("empty.countries");
    if (tabIndex === 2) return trimmedSearch ? strings.t("empty.favoritesSearch") : strings.t("empty.favorites");
    if (tabIndex === 3) return trimmedSearch ? strings.t("empty.recentSearch") : strings.t("empty.recent");
    if (searchActive) return strings.t("empty.search").arg(trimmedSearch);
    return selectedName ? strings.t("empty.stations") : strings.t("empty.pickCountry");
  }
  readonly property string emptyHint: {
    if (tabIndex === 2) return trimmedSearch ? "" : strings.t("empty.favoritesHint");
    if (tabIndex === 3) return trimmedSearch ? "" : strings.t("empty.recentHint");
    if (tabIndex === 0 && searchActive) return strings.t("empty.searchHint");
    if (tabIndex === 0 && !selectedName) return strings.t("empty.pickCountryHint");
    return "";
  }
  readonly property var tips: ({
    previous: strings.t("player.previous"), next: strings.t("player.next"), random: strings.t("player.random"),
    play: strings.t("player.play"), stop: strings.t("player.stop"),
    mute: strings.t("player.mute"), unmute: strings.t("player.unmute"),
    favorite: strings.t("player.favorite"), unfavorite: strings.t("player.unfavorite"),
    zoomIn: strings.t("globe.zoomIn"), zoomOut: strings.t("globe.zoomOut"), recenter: strings.t("globe.recenter")
  })

  // The globe column, for harnesses that need to frame the camera.
  readonly property alias globeCard: globeCardView

  focusTarget: keys
  contentWidth: root.fittedContentWidth(Style.space(980))
  contentHeight: root.cappedContentHeight(Style.space(620))

  PanelKeyCatcher {
    id: keyCatcher
    anchors.fill: parent
    blocked: rail.searchField.activeFocus
    onCloseRequested: root.handleEscape()
    onTabRequested: function (direction) { root.switchPanelRequested(direction); }
    onMoveRequested: function (dx, dy) { if (dy !== 0) { root.helpOpen = false; root.moveCursor(dy); } }
    onReturnRequested: root.enterPressed = true
    onActivateRequested: {
      var enter = root.enterPressed;
      root.enterPressed = false;
      if (enter) root.activateCursor();
      else root.playToggleRequested(true);
    }
    onTextKey: function (t, modifiers) {
      if (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
      if (t === "/") { root.helpOpen = false; rail.focusSearch(); }
      else if (t === "?") root.helpOpen = !root.helpOpen;
      else if (t === "f" || t === "F") root.toggleFavoriteAtCursor();
      else if (t === "r") root.randomRequested();
      else if (t === "R") root.reloadRequested();
      else if (t === "s" || t === "S") root.surfToggled();
      else if (t === "m" || t === "M") root.muteToggled();
      else if (t === "+" || t === "=") root.stepVolume(0.05);
      else if (t === "-" || t === "_") root.stepVolume(-0.05);
      else if (t === "[") root.stepTab(-1);
      else if (t === "]") root.stepTab(1);
    }

    // Shortcuts the catcher has no signal for: Shift+arrows turn the globe,
    // Ctrl+Left/Right change tab. Anything else falls through to the catcher.
    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.priority: Keys.BeforeItem
      readonly property var rotationKeys: ({
        [Qt.Key_Left]: Globe.RotateLeft, [Qt.Key_Right]: Globe.RotateRight,
        [Qt.Key_Up]: Globe.RotateUp, [Qt.Key_Down]: Globe.RotateDown
      })
      onActiveFocusChanged: if (!activeFocus && globeCardView) globeCardView.globe.stopKeyRotation()

      Keys.onPressed: function (event) {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        const arrow = rotationKeys[event.key];
        if (ctrl && event.key === Qt.Key_Left) root.stepTab(-1);
        else if (ctrl && event.key === Qt.Key_Right) root.stepTab(1);
        else if (shift && !ctrl && arrow) {
          if (!event.isAutoRepeat) globeCardView.globe.pressRotationKey(arrow);
        } else return;
        event.accepted = true;
      }
      Keys.onReleased: function (event) {
        const globe = globeCardView.globe;
        const released = event.key === Qt.Key_Shift ? globe.heldArrows
          : globe.heldArrows & (rotationKeys[event.key] || 0);
        if (!released) return;
        if (!event.isAutoRepeat) globe.heldArrows &= ~released;
        event.accepted = true;
      }
    }

    Item {
      id: layout
      anchors.fill: parent
      readonly property real railWidth: Math.min(Style.space(340), Math.round(width * 0.5))

      GlobeCard {
        id: globeCardView
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: divider.left
        points: root.globePoints
        stationDots: root.stationDots
        selectedIso: root.selectedIso
        playingIso: root.playingIso
        popupOpen: root.open
        autoSpin: root.autoSpin
        showTerminator: root.showTerminator
        title: strings.t("panel.title")
        subtitle: root.placeLine
        surfActive: root.surfActive
        surfDwellKey: root.surfDwellKey
        hint: strings.t(root.showSurfHint ? "surf.hint" : "globe.hint")
        tuningText: globeCardView.tuningName ? strings.t("surf.tuning").arg(globeCardView.tuningName) : ""
        tips: root.tips
        onCountryHovered: function (key, iso, name) { root.countryHovered(key, iso, name); }
        onStationHovered: function (key, uuid) {
          const station = root.stations.find(item => item.uuid === uuid);
          if (station) root.stationHovered(key, station, root.stations);
        }
        onCountrySelected: function (iso, name) { root.chooseCountry(iso, name); }
        onHoverExited: function (key) { root.hoverExited(key); }
        onInteracted: root.focusKeys()
        onRecenterRequested: root.recenterGlobe()
      }

      Rectangle {
        id: divider
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: column.left
        width: 1
        color: Util.alpha(root.fg, 0.12)
      }

      Item {
        id: column
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: layout.railWidth

        // ---- control strip ----
        Item {
          id: strip
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Style.space(12)
          height: Style.space(32)

          Button {
            id: surfPill
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            iconText: root.surfActive ? "\u2007" : ""
            text: strings.t(!root.surfEnabled ? "surf.off" : root.surfActive ? "surf.live" : "surf.ready")
            fontSize: Style.font.caption
            iconSize: Style.font.bodySmall
            bordered: true
            selected: root.surfActive
            tooltipText: strings.t(!root.surfEnabled ? "surf.offTip" : root.surfActive ? "surf.liveTip" : "surf.readyTip")
              .arg(strings.t(root.surfSound ? "surf.muteTip" : "surf.soundTip"))
            onClicked: root.surfToggled()
            onRightClicked: root.surfSoundToggled()

            Rectangle {
              visible: root.surfActive
              anchors.left: parent.left
              anchors.leftMargin: surfPill.horizontalPadding + 2
              anchors.verticalCenter: parent.verticalCenter
              width: 6
              height: 6
              radius: 3
              color: Commons.Color.accent
            }

            SequentialAnimation on opacity {
              running: root.open && root.surfActive && root.buffering && Style.duration(1) > 0
              loops: Animation.Infinite
              alwaysRunToEnd: false
              NumberAnimation { to: 0.65; duration: Style.duration(180); easing.type: Easing.OutCubic }
              NumberAnimation { to: 1; duration: Style.duration(220); easing.type: Easing.OutCubic }
              onStopped: surfPill.opacity = 1
            }
          }
          Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)
            Button {
              iconText: Glyph.helpOutline
              tooltipText: strings.t("panel.keys")
              selected: root.helpOpen
              onClicked: root.helpOpen = !root.helpOpen
            }
            Button {
              iconText: Glyph.close
              tooltipText: strings.t("panel.close")
              onClicked: root.closeRequested()
            }
          }
        }

        PanelRail {
          id: rail
          anchors.top: strip.bottom
          anchors.topMargin: Style.space(4)
          anchors.bottom: footerRule.top
          anchors.bottomMargin: Style.space(4)
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Style.space(12)

          tabLabels: root.tabLabels
          tabIndex: root.tabIndex
          searchText: root.searchText
          placeholder: strings.t("panel.searchPlaceholder")
          clearTip: strings.t("panel.clearSearch")
          stationRows: root.tabIndex === 1 ? [] : root.stationRows
          countryRows: root.tabIndex === 1 ? root.filteredCountries.slice(0, 300) : []
          listHeader: root.listHeader
          loading: root.railLoading
          loadingText: root.loadingText
          errorText: root.railError
          retryText: root.tabIndex === 1 ? strings.t("panel.reload") : ""
          emptyTitle: root.emptyTitle
          emptyHint: root.emptyHint
          currentStation: root.currentStation
          playing: root.playing
          buffering: root.buffering
          failed: root.failed
          favoriteIds: root.favoriteIds
          selectedIso: root.selectedIso
          playingIso: root.playingIso
          keyboardCursor: root.keyboardCursor
          cursorIndex: root.cursorIndex

          onTabRequested: function (index) { root.setTab(index); root.focusKeys(); }
          onSearchEdited: function (text) { root.searchText = text; }
          onSearchAccepted: { root.activateCursorOrFirst(); }
          onSearchLeft: root.focusKeys()
          onSearchNavigatedDown: { root.focusKeys(); root.moveCursor(1); }
          onStationActivated: function (station) { root.activateStation(station); root.focusKeys(); }
          onFavoriteToggled: function (station) { root.favoriteToggled(station); root.focusKeys(); }
          onCountryChosen: function (iso, name) { root.chooseCountry(iso, name); }
          onStationHovered: function (key, station) {
            if (!wheelQuiet.running) root.stationHovered(key, station, root.stationRows);
          }
          onCountryHovered: function (key, iso, name) {
            if (!wheelQuiet.running) root.countryHovered(key, iso, name);
          }
          onHoverExited: function (key) { root.hoverExited(key); }
          onPointerTookCursor: root.keyboardCursor = false
          onReloadRequested: root.reloadRequested()

          WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            blocking: false
            onWheel: function (event) {
              root.hoverExited("");
              rail.stationMotion.reset();
              rail.countryMotion.reset();
              wheelQuiet.restart();
              event.accepted = false;
            }
          }

          Binding {
            target: rail.stationMotion
            property: "threshold"
            value: Infinity
            when: wheelQuiet.running
          }

          Binding {
            target: rail.countryMotion
            property: "threshold"
            value: Infinity
            when: wheelQuiet.running
          }

          Timer {
            id: wheelQuiet
            interval: 150
            onTriggered: {
              rail.stationMotion.reset();
              rail.countryMotion.reset();
            }
          }
        }

        // ---- keyboard map ----
        Rectangle {
          id: help
          visible: root.helpOpen
          anchors.fill: rail
          anchors.topMargin: Style.space(4)
          color: Commons.Color.popups.background
          z: 5
          MouseArea { anchors.fill: parent; onClicked: root.helpOpen = false }
          Column {
            anchors.fill: parent
            anchors.topMargin: Style.space(4)
            spacing: Style.space(5)
            Text {
              text: strings.t("help.title")
              color: root.fg
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              font.letterSpacing: 0.8
              bottomPadding: Style.space(4)
            }
            Repeater {
              model: [
                ["/", "help.search"], ["Esc", "help.escape"], ["↑ ↓  j k", "help.move"],
                ["Enter", "help.enter"], ["Space", "help.space"], ["F", "help.favorite"],
                ["R", "help.random"], ["Shift+R", "help.reload"], ["S", "help.surf"],
                ["M", "help.mute"], ["+ −", "help.volume"], ["[ ]  Ctrl+←→", "help.tabs"],
                ["Shift + ← ↑ → ↓", "help.rotate"], ["Tab", "help.panel"], ["?", "help.toggle"]
              ]
              Item {
                required property var modelData
                width: help.width
                height: Style.space(20)
                Text {
                  width: Style.space(104)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: parent.modelData[0]
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
                Text {
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(108)
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: strings.t(parent.modelData[1])
                  color: Util.alpha(root.fg, 0.8)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }
          }
        }

        PanelSeparator {
          id: footerRule
          anchors.bottom: footer.top
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Style.space(12)
          foreground: root.fg
        }

        PlayerFooter {
          id: footer
          anchors.bottom: parent.bottom
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Style.space(12)
          station: root.currentStation
          opened: root.open
          playing: root.playing
          buffering: root.buffering
          canStop: root.canStop
          canNext: root.nextAvailable
          canPrevious: root.canPrevious
          favorite: root.currentFavorite
          failed: root.failed
          errorText: root.playbackError || (root.playbackFailed ? strings.t("player.unreachable") : "")
          statusText: root.statusText
          trackTitle: root.nowTitle
          idleTitle: strings.t("player.nothing")
          idleHint: strings.t("player.idleHint")
          muted: root.muted
          volume: root.volume
          tips: root.tips
          retryText: strings.t("player.retry")
          nextText: strings.t("player.next")
          onPlayToggled: root.playToggleRequested(true)
          onPreviousClicked: root.previousRequested()
          onNextClicked: root.nextRequested()
          onRandomClicked: root.randomRequested()
          onFavoriteToggled: if (root.currentStation) root.favoriteToggled(root.currentStation)
          onRetryClicked: root.retryRequested()
          onMuteToggled: root.muteToggled()
          onVolumeMoved: function (v) { root.volumeMoved(v); }
          onVolumeReleased: function (v) { root.volumeReleased(v); }
          onVolumeStepped: function (delta) { root.stepVolume(delta); }
        }
      }
    }
  }

  function activateCursorOrFirst() {
    cursorIndex = -1;
    activateCursor();
    focusKeys();
  }
}
