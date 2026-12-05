import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "RadioLogic.js" as Logic

Panel {
  id: root
  moduleName: "io.github.kaibur02.omarchy-world-radio"
  ipcTarget: "io.github.kaibur02.omarchy-world-radio"
  manageIpc: false

  property alias countries: directory.countries
  property alias stations: directory.stations
  property alias selectedIso: directory.selectedIso
  property alias selectedName: directory.selectedName
  property bool hoverPlay: setting("hoverPlay", true) === true || String(setting("hoverPlay", true)) === "true"
  readonly property real storedVolume: {
    const value = Number(setting("volume", 0.8));
    return isFinite(value) ? Math.max(0, Math.min(1, value)) : 0.8;
  }
  property real volumePreview: -1
  property real volume: volumePreview < 0 ? storedVolume : volumePreview
  onStoredVolumeChanged: volumePreview = -1
  onHoverPlayChanged: if (!hoverPlay) cancelHover();

  property int intent: 0
  property int directoryIntent: 0
  property int explicitIntent: 0
  property string hoverTarget: ""
  property var pendingPreview: null
  readonly property bool canStop: player.playing || player.buffering || directoryIntent !== 0
  readonly property string nowPlayingText: {
    if (!player.currentStation) return strings.t("player.nothing");
    const location = Model.stationLabel(player.currentStation);
    return location ? strings.t("player.stationLocation").arg(player.currentStation.name).arg(location)
      : player.currentStation.name;
  }
  readonly property string statusText: {
    if (player.statusKey === "player.tuning") return strings.t(player.statusKey).arg(player.currentStation ? player.currentStation.name : "");
    if (player.statusKey === "player.live") return strings.t(player.statusKey).arg(nowPlayingText);
    if (player.statusKey) return strings.t(player.statusKey);
    if (directory.loadingCountries) return strings.t("directory.loading");
    return strings.t("widget.hint");
  }
  readonly property string barTooltip: player.playing || player.buffering
    ? Logic.safeTooltip(player.buffering ? statusText : nowPlayingText) : strings.t("widget.tooltip");

  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  readonly property bool opened: controller.open

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function open() {
    controller.show();
    Qt.callLater(function () {
      if (root.opened) setCenterHoverRevealSuppressed(true);
    });
  }
  function close() { controller.hide(); }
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

  onOpenedChanged: {
    if (opened) {
      directory.ensureData(false);
    } else {
      setCenterHoverRevealSuppressed(false);
      clearIntent();
      directory.cancelBrowse();
    }
  }

  function persistSettings(values) {
    const entry = Object.assign({}, root.settings, values, { id: root.moduleName });
    root.settings = entry;
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry;
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry);
  }

  function openGarden() {
    if (root.bar) root.bar.run("xdg-open 'https://radio.garden'");
  }

  RadioDirectory {
    id: directory
    unknownStationName: strings.t("player.unknownStation")
    onStationsReady: function (iso, list, token, preview) {
      if (!Logic.shouldAutoplay(token, root.intent, root.opened, preview, root.hoverPlay)) return;
      root.directoryIntent = 0;
      root.explicitIntent = 0;
      if (list.length && (!preview || player.playingIso !== iso))
        player.play(list[0], list, preview ? token : 0);
    }
  }

  RadioPlayer {
    id: player
    volume: root.volume
    allowedPreview: root.opened && root.hoverPlay && root.hoverTarget !== "" ? root.intent : 0
    onStreamStarted: function (station) { directory.reportClick(station); }
  }

  function clearIntent() {
    player.cancelPendingPreview(intent);
    hoverTimer.stop();
    hoverTarget = "";
    pendingPreview = null;
    directoryIntent = 0;
    explicitIntent = 0;
    intent = Logic.nextToken(intent);
  }

  function cancelHover(key) {
    if (hoverTarget === "" || (key && key !== hoverTarget)) return;
    clearIntent();
  }

  function stopPlayback() {
    clearIntent();
    directory.cancelRequest("click");
    player.stop();
  }

  Timer {
    id: hoverTimer
    interval: 450
    onTriggered: {
      const preview = root.pendingPreview;
      root.pendingPreview = null;
      if (!preview || !Logic.shouldAutoplay(preview.token, root.intent, root.opened, true, root.hoverPlay)) return;
      if (preview.station) player.play(preview.station, directory.stations, preview.token);
      else root.selectCountry(preview.iso, preview.name, true);
    }
  }

  function preview(key, target) {
    if (!opened || !hoverPlay || explicitIntent || hoverTarget === key) return;
    clearIntent();
    hoverTarget = key;
    target.token = intent;
    pendingPreview = target;
    hoverTimer.restart();
  }

  function selectCountry(iso, name, hover) {
    if (!opened || !Logic.countryIso(iso) || !name) return;
    if (!hover) {
      clearIntent();
      explicitIntent = intent;
    }
    directoryIntent = intent;
    directory.selectCountry(iso, name, intent, hover);
  }

  function playStation(station, queue) {
    clearIntent();
    player.play(station, queue, 0);
  }

  function togglePlayback(useFirstStation) {
    if (canStop) stopPlayback();
    else if (player.currentStation) playStation(player.currentStation, player.queue);
    else if (useFirstStation && directory.stations.length) playStation(directory.stations[0], directory.stations);
  }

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
        pending: root.pendingPreview !== null || root.directoryIntent !== 0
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
      if (b === Qt.RightButton) root.togglePlayback(false);
      else if (b === Qt.MiddleButton) root.openGarden();
      else root.toggle();
    }
  }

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
    nowPlayingText: root.nowPlayingText
    playing: player.playing
    buffering: player.buffering
    canStop: root.canStop
    muted: player.muted
    volume: root.volume
    hoverPlay: root.hoverPlay
    statusText: root.statusText
    countryError: directory.countryError ? strings.t(directory.countryError) : ""
    stationError: directory.stationError ? strings.t(directory.stationError) : ""
    playbackError: player.errorKey ? strings.t(player.errorKey) : ""
    hasNextStation: player.nextStation !== null

    onCloseRequested: root.close()
    onSwitchPanelRequested: function (direction) { root.switchPanel(direction); }
    onReloadRequested: {
      root.clearIntent();
      directory.reload();
    }
    onHoverPlayToggled: root.persistSettings({ hoverPlay: !root.hoverPlay })
    onCountryHovered: function (key, iso, name) { root.preview(key, { iso: iso, name: name }); }
    onCountrySelected: function (iso, name) { root.selectCountry(iso, name, false); }
    onStationHovered: function (key, station) { root.preview(key, { station: station }); }
    onHoverExited: function (key) { root.cancelHover(key); }
    onStationClicked: function (station) { root.playStation(station, directory.stations); }
    onRetryRequested: root.playStation(player.currentStation, player.queue)
    onNextRequested: root.playStation(player.nextStation, player.queue)
    onPlayToggleRequested: function (useFirstStation) { root.togglePlayback(useFirstStation); }
    onMuteToggled: player.muted = !player.muted
    onVolumeMoved: function (v) {
      root.volumePreview = v;
      if (v > 0) player.muted = false;
    }
    onVolumeReleased: function (v) {
      root.persistSettings({ volume: v });
      root.volumePreview = -1;
    }
    onGardenRequested: root.openGarden()
  }
}
