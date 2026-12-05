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
  property int resumeIntent: 0
  property string hoverTarget: ""
  property var pendingPreview: null
  property var heldStation: null
  property var heldQueue: []
  property var previousQueue: null
  property RadioLibrary library: null

  readonly property var favorites: library ? library.favorites : []
  readonly property var favoriteIds: library ? library.favoriteIds : ({})
  readonly property var recents: library ? library.recents : []
  readonly property var lastStation: library ? library.lastStation : null
  readonly property var searchResults: directory.searchResults
  readonly property bool searching: directory.searching
  readonly property string searchError: directory.searchError
    ? strings.t(directory.searchError, "Could not search stations. Try again.") : ""
  readonly property bool playbackFailed: player.playbackFailed
  readonly property string nowTitle: player.nowTitle
  readonly property var playbackStation: player.currentStation || heldStation
  readonly property var playbackQueue: heldStation ? heldQueue : player.queue
  readonly property var nextStation: Logic.nextStation(playbackQueue, playbackStation)
  readonly property var previousStation: Logic.previousStation(previousQueue || recents, playbackStation || lastStation)
  readonly property var randomChoices: {
    const seen = new Set();
    if (playbackStation) seen.add(playbackStation.uuid);
    return playbackQueue.concat(directory.stations, searchResults, favorites, recents).filter(function (station) {
      if (seen.has(station.uuid)) return false;
      seen.add(station.uuid);
      return true;
    });
  }
  readonly property bool canNext: nextStation !== null || randomChoices.length > 0
  readonly property bool canPrevious: previousStation !== null
  readonly property bool canStop: player.playing || player.buffering || directoryIntent !== 0 || resumeIntent !== 0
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

  Component.onCompleted: {
    library = Logic.acquireLibrary(Qt.resolvedUrl("RadioLibrary.qml"), directory.stateDir);
    if (opened && library) library.ensureLoaded();
  }
  Component.onDestruction: Logic.releaseLibrary(library)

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
      if (library) library.ensureLoaded();
      directory.ensureData(false);
    } else {
      setCenterHoverRevealSuppressed(false);
      clearIntent();
      directory.cancelBrowse();
      directory.cancelSearch();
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
        root.startStation(list[0], list, preview ? token : 0);
    }
  }

  RadioPlayer {
    id: player
    volume: root.volume
    allowedPreview: root.opened && root.hoverPlay && root.hoverTarget !== "" ? root.intent : 0
    onStreamStarted: function (station) {
      if (root.library) root.library.recordStation(station);
      directory.reportClick(station);
    }
  }

  MprisBridge {
    id: mpris
    readonly property var station: root.playbackStation
    active: playing || root.heldStation !== null
    playing: player.playing || player.buffering
    title: station ? station.name : ""
    artist: Model.stationLabel(station)
    artUrl: station ? station.favicon : ""
    volume: player.muted ? 0 : player.volume
    canNext: root.canNext
    canPrevious: root.canPrevious
    onPlayRequested: root.resumePlayback()
    onPauseRequested: root.pausePlayback()
    onPlayPauseRequested: playing ? root.pausePlayback() : root.resumePlayback()
    onStopRequested: root.stopPlayback()
    onNextRequested: root.playNext()
    onPreviousRequested: root.playPrevious()
    onRaiseRequested: root.open()
  }

  function clearIntent() {
    player.cancelPendingPreview(intent);
    hoverTimer.stop();
    hoverTarget = "";
    pendingPreview = null;
    directoryIntent = 0;
    explicitIntent = 0;
    resumeIntent = 0;
    intent = Logic.nextToken(intent);
  }

  function cancelHover(key) {
    if (hoverTarget === "" || (key && key !== hoverTarget)) return;
    clearIntent();
  }

  function stopPlayback() {
    clearIntent();
    directory.cancelRequest("click");
    heldStation = null;
    heldQueue = [];
    previousQueue = null;
    player.stop();
  }

  function pausePlayback() {
    if (!player.playing && !player.buffering) return;
    heldQueue = player.queue;
    heldStation = player.currentStation;
    clearIntent();
    player.stop();
  }

  function resumePlayback() {
    if (player.playing || player.buffering) return;
    if (heldStation) playStation(heldStation, heldQueue, true);
    else if (directory.stations.length) playStation(directory.stations[0], directory.stations);
  }

  function resumeLastStation() {
    if (!library) return;
    clearIntent();
    const token = intent;
    resumeIntent = token;
    library.whenLoaded(function () {
      if (!root || !Logic.isCurrent(token, root.resumeIntent)) return;
      root.resumeIntent = 0;
      if (root.lastStation) root.playStation(root.lastStation, root.recents);
    });
  }

  Timer {
    id: hoverTimer
    interval: 450
    onTriggered: {
      const preview = root.pendingPreview;
      root.pendingPreview = null;
      if (!preview || !Logic.shouldAutoplay(preview.token, root.intent, root.opened, true, root.hoverPlay)) return;
      if (preview.station) root.startStation(preview.station, directory.stations, preview.token);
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

  function startStation(station, queue, preview, continueHistory) {
    if (!station || !Logic.streamUrl(station.url)) return;
    if (!continueHistory) previousQueue = null;
    if (library) library.ensureLoaded();
    player.play(station, queue, preview);
    heldStation = null;
    heldQueue = [];
  }

  function playStation(station, queue, continueHistory) {
    clearIntent();
    startStation(station, queue, 0, continueHistory);
  }

  function toggleFavorite(station) { if (library) library.toggleFavorite(station); }
  function searchStations(query) { directory.searchStations(query); }

  function activateStation(station, queue) {
    if (!station) return;
    const lists = [searchResults, directory.stations, favorites, recents];
    const source = queue || lists.find(list => list.includes(station))
      || lists.find(list => list.some(item => item.uuid === station.uuid)) || [station];
    playStation(station, source);
  }

  function playNext() {
    if (nextStation) playStation(nextStation, playbackQueue);
    else playRandom();
  }

  function playPrevious() {
    if (!library) return;
    const token = intent;
    library.whenLoaded(function () {
      if (!root || token !== root.intent || !root.previousStation) return;
      if (!root.previousQueue) root.previousQueue = root.recents;
      root.playStation(root.previousStation, root.previousQueue, true);
    });
  }

  function playRandom() {
    const choices = randomChoices;
    if (choices.length) playStation(choices[Math.floor(Math.random() * choices.length)], choices);
  }

  function retryPlayback() {
    if (player.currentStation) playStation(player.currentStation, player.queue, true);
  }

  function togglePlayback(useFirstStation) {
    if (canStop) stopPlayback();
    else if (heldStation) resumePlayback();
    else if (player.currentStation) retryPlayback();
    else if (useFirstStation) resumePlayback();
  }

  function barPlayback() {
    if (canStop) stopPlayback();
    else if (heldStation) resumePlayback();
    else resumeLastStation();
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
        pending: root.pendingPreview !== null || root.directoryIntent !== 0 || root.resumeIntent !== 0
      });
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf0ac"
    active: player.playing
    tooltipText: root.barTooltip
    slotSize: Style.bar.statusSlot
    onPressed: function (b) {
      if (b === Qt.RightButton) root.barPlayback();
      else if (b === Qt.MiddleButton) root.openGarden();
      else root.toggle();
    }
  }

  // TODO(glue): Bind favorites, favoriteIds, recents, searchResults, searching,
  // searchError, canNext, canPrevious, playbackFailed and nowTitle after T-019.
  // Wire favoriteToggled -> toggleFavorite, searchRequested -> searchStations,
  // previousRequested -> playPrevious and randomRequested -> playRandom.
  // Replace onStationClicked with stationActivated -> activateStation(station, panel.stationRows).
  // Next and Retry already share the same actions with the existing panel.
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
    hasNextStation: root.canNext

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
    onRetryRequested: root.retryPlayback()
    onNextRequested: root.playNext()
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
