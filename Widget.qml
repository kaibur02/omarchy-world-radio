import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui

// World Radio — bar widget + big globe popup (agents pattern).
//
// Bar: a globe glyph that sits next to Weather. Lit (urgent) while playing.
// Click: opens a large globe popup with every country. Hovering a country
// on the globe, in the country list, or a city/station row starts live
// radio from there (toggleable via Hover-play). All paint comes from the
// Color/Style singletons, so theme switches restyle the whole plugin live.
//
// This file only wires the parts together:
//   RadioDirectory  countries, stations, cache, selection (network)
//   RadioPlayer     MediaPlayer, audio output, current station, volume/mute
//   RadioPanel      the popup view (properties in, signals out)
// plus the bar button, IPC, settings persistence and hover-to-play intent.
Panel {
  id: root
  moduleName: "io.github.kaibur02.omarchy-world-radio"
  ipcTarget: "io.github.kaibur02.omarchy-world-radio"
  manageIpc: false

  // ------------------------------- state -------------------------------
  // Directory state is aliased so the widget keeps its public surface.
  property alias countries: directory.countries
  property alias stations: directory.stations
  property alias selectedIso: directory.selectedIso
  property alias selectedName: directory.selectedName
  property string statusText: "Hover the globe to tune in"
  property string errorText: ""
  property bool hoverPlay: setting("hoverPlay", true) === true || String(setting("hoverPlay", true)) === "true"
  property real volume: {
    var v = Number(setting("volume", 0.8));
    return isFinite(v) ? Math.max(0, Math.min(1, v)) : 0.8;
  }
  property string pendingIso: ""
  property var pendingStation: null
  property bool _persistGuard: false

  readonly property string barTooltip: player.playing || player.buffering
    ? (player.nowPlayingText + (player.buffering ? "  (tuning…)" : "")) : "World Radio — click for the globe"

  // The bar tracks this widget (not the nested popup) as the popout owner.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  readonly property bool opened: controller.open

  function open() {
    directory.ensureData();
    controller.show();
    Qt.callLater(function () {
      if (root.opened) setCenterHoverRevealSuppressed(true);
    });
  }
  function close() {
    setCenterHoverRevealSuppressed(false);
    hoverTimer.stop();
    controller.hide();
  }
  function toggle() { root.opened ? root.close() : root.open(); }
  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction);
    return false;
  }
  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && typeof root.bar.setCenterHoverRevealSuppressed === "function")
      root.bar.setCenterHoverRevealSuppressed(value);
    else if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value;
  }

  function persistSettings(values) {
    var entry = { id: root.moduleName };
    for (var k in root.settings) if (k !== "id") entry[k] = root.settings[k];
    for (var key in values) entry[key] = values[key];
    _persistGuard = true;
    root.settings = entry;
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry;
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry);
    _persistGuard = false;
  }

  function openGarden() {
    if (root.bar) root.bar.run("xdg-open 'https://radio.garden'");
  }

  // ------------------------------- parts -------------------------------
  RadioDirectory {
    id: directory
    onStatusMessage: function (text) { root.statusText = text; }
    onErrorMessage: function (text) { root.errorText = text; }
    onStationsReady: function (iso, list, autoplay, isHover) {
      // A hover preview may have been waiting on this fetch — honor it
      // only if hover-play is still on (it may have been toggled off
      // mid-flight). Click-initiated fetches always play on arrival.
      if (autoplay && (!isHover || root.hoverPlay) && list.length > 0
          && (root.pendingIso === iso || directory.selectedIso === iso))
        player.play(list[0]);
    }
  }

  RadioPlayer {
    id: player
    queue: directory.stations
    volume: root.volume
    onStatusMessage: function (text) { root.statusText = text; }
    onErrorMessage: function (text) { root.errorText = text; }
    onStreamStarted: function (station) { directory.reportClick(station); }
  }

  function stopPlayback() {
    hoverTimer.stop();
    root.pendingStation = null;
    player.stop();
  }

  // ------------------------------- hover-to-play -------------------------------
  // Hovering is chatty, playback must not be.
  Timer {
    id: hoverTimer
    interval: 380
    repeat: false
    onTriggered: {
      if (!root.hoverPlay || !root.opened) {
        // Hover mode went off (or panel closed) with a preview armed:
        // disarm so nothing can start playing afterwards.
        root.pendingIso = "";
        root.pendingStation = null;
        return;
      }
      if (pendingStation) {
        player.play(pendingStation);
        pendingStation = null;
      } else if (pendingIso !== "") {
        var iso = pendingIso;
        pendingIso = "";
        var hit = null;
        for (var i = 0; i < directory.countries.length; i++)
          if (directory.countries[i].iso === iso) { hit = directory.countries[i]; break; }
        if (!hit) return;
        directory.selectCountry(hit.iso, hit.name, true, false);
      }
    }
  }

  function previewCountry(iso, name) {
    var cached = directory.cachedStations(iso);
    if (directory.selectedIso !== iso) {
      if (!cached) {
        pendingIso = iso;
        pendingStation = null;
        hoverTimer.restart();
      }
      directory.selectCountry(iso, name, hoverPlay, true);
    } else if (hoverPlay && cached && cached.length > 0
               && (!player.currentStation || player.currentStation.countrycode !== iso)) {
      player.play(cached[0]);
    }
  }

  function previewStation(st) {
    if (!hoverPlay || !st) return;
    if (player.currentUrl === st.url && player.playing) return;
    pendingIso = "";
    pendingStation = st;
    hoverTimer.restart();
  }

  function togglePlayback(useFirstStation) {
    if (player.playing) root.stopPlayback();
    else if (player.currentStation) player.play(player.currentStation);
    else if (useFirstStation && directory.stations.length > 0) player.play(directory.stations[0]);
  }

  Component.onCompleted: directory.ensureData()
  onOpenedChanged: if (opened) directory.ensureData()

  // ------------------------------- bar button -------------------------------
  visible: true
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open(); }
    function close(): void { root.close(); }
    function show(): void { root.open(); }
    function hide(): void { root.close(); }
    function toggle(): void { root.toggle(); }
    function stop(): void { root.stopPlayback(); }
    function status(): string {
      return JSON.stringify({
        hoverPlay: root.hoverPlay,
        playing: player.playing,
        buffering: player.buffering,
        selected: directory.selectedName,
        nowPlaying: player.currentStation ? player.currentStation.name : "",
        countries: directory.countries.length,
        stations: directory.stations.length,
        pending: root.pendingIso !== "" || root.pendingStation !== null
      });
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    active: player.playing
    tooltipText: root.barTooltip
    slotSize: Style.bar.statusSlot
    onPressed: function (b) {
      if (b === Qt.RightButton) {
        if (player.playing || player.buffering) root.stopPlayback();
        else if (player.currentStation) player.play(player.currentStation);
      } else if (b === Qt.MiddleButton) {
        root.openGarden();
      } else {
        root.toggle();
      }
    }
  }

  // ------------------------------- popup -------------------------------
  RadioPanel {
    id: panel
    anchorItem: button
    owner: root.barIdentity
    bar: root.bar
    open: root.opened

    countries: directory.countries
    stations: directory.stations
    selectedIso: directory.selectedIso
    selectedName: directory.selectedName
    loadingCountries: directory.loadingCountries
    loadingStations: directory.loadingStations
    currentStation: player.currentStation
    playingIso: player.playingIso
    nowPlayingText: player.nowPlayingText
    playing: player.playing
    buffering: player.buffering
    muted: player.muted
    volume: root.volume
    hoverPlay: root.hoverPlay
    statusText: root.statusText
    errorText: root.errorText

    onCloseRequested: root.close()
    onSwitchPanelRequested: function (direction) { root.switchPanel(direction); }
    onReloadRequested: directory.fetchCountries()
    onHoverPlayToggled: {
      root.hoverPlay = !root.hoverPlay;
      if (!root.hoverPlay) {
        // Disarm anything hover queued so the station can only
        // change by click from here on.
        hoverTimer.stop();
        root.pendingIso = "";
        root.pendingStation = null;
      }
      root.persistSettings({ hoverPlay: root.hoverPlay, volume: root.volume });
    }
    onCountryHovered: function (iso, name) { root.previewCountry(iso, name); }
    onCountrySelected: function (iso, name) { directory.selectCountry(iso, name, true, false); }
    onStationHovered: function (station) { root.previewStation(station); }
    onStationClicked: function (station) { player.play(station); }
    onPlayToggleRequested: function (useFirstStation) { root.togglePlayback(useFirstStation); }
    onMuteToggled: player.muted = !player.muted
    onVolumeMoved: function (v) {
      root.volume = v;
      if (v > 0) player.muted = false;
    }
    onVolumeReleased: function (v) { root.persistSettings({ hoverPlay: root.hoverPlay, volume: v }); }
    onGardenRequested: root.openGarden()
  }
}
