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
  property bool surfEnabled: String(setting("surfEnabled", setting("hoverPlay", true))) === "true"
  property bool surfSound: String(setting("surfSound", false)) === "true"
  readonly property bool autoSpin: String(setting("autoSpin", false)) === "true"
  readonly property bool showTerminator: String(setting("showTerminator", false)) === "true"
  readonly property bool surfArmed: surf.armed
  readonly property bool surfActive: surf.active
  readonly property bool showSurfHint: surfActive && library && library.surfHintReady && !library.surfHintDismissed
  readonly property real storedVolume: {
    const value = Number(setting("volume", 0.8));
    return isFinite(value) ? Math.max(0, Math.min(1, value)) : 0.8;
  }
  property real volumePreview: -1
  property real volume: volumePreview < 0 ? storedVolume : volumePreview
  onStoredVolumeChanged: volumePreview = -1
  onSurfActiveChanged: if (!surfActive) cancelHover()

  property int intent: 0
  property int directoryIntent: 0
  property int explicitIntent: 0
  property int resumeIntent: 0
  property string hoverTarget: ""
  property var pendingPreview: null
  property var heldStation: null
  property var heldQueue: []
  property var previousQueue: null
  property SurfLibrary library: null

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
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  // Bar geometry, as BarWidget exposes it. BarIconButton lays the icon out for
  // a vertical bar itself; these keep the extras (activity dot) in step.
  property string fixedEdge: "center"
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property int barSize: bar ? bar.barSize : Style.bar.sizeHorizontal

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Component.onCompleted: {
    library = Logic.acquireLibrary(Qt.resolvedUrl("SurfLibrary.qml"), directory.stateDir);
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

  function toggleSurf() { persistSettings({ surfEnabled: !surfEnabled }); }
  function toggleSurfSound() { persistSettings({ surfSound: !surfSound }); }

  function openGarden() {
    if (root.bar) root.bar.run("xdg-open 'https://radio.garden'");
  }

  RadioDirectory {
    id: directory
    unknownStationName: strings.t("player.unknownStation")
    onStationsReady: function (iso, list, token, preview) {
      if (!Logic.shouldAutoplay(token, root.intent, root.opened, preview, root.surfActive)) return;
      root.directoryIntent = 0;
      root.explicitIntent = 0;
      if (!list.length) return;
      if (preview) {
        if (player.playingIso !== iso) root.surfStation(list[0], list, token);
      } else root.startStation(list[0], list);
    }
  }

  Surf {
    id: surf
    panelOpen: root.opened
    surfEnabled: root.surfEnabled
    soundEnabled: root.surfSound
    muted: player.muted
    volume: root.volume
    audioDevice: player.session ? player.session.audioDevice : null
  }

  RadioPlayer {
    id: player
    volume: root.volume * surf.gain
    onPlayingChanged: if (playing) surf.streamPlaying()
    onPlaybackFailedChanged: if (playbackFailed) surf.resetFade()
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
    volume: player.muted ? 0 : root.volume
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
    surf.cancelPendingSwitch();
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
    surf.armed = false;
    clearIntent();
    surf.resetFade();
    directory.cancelRequest("click");
    heldStation = null;
    heldQueue = [];
    previousQueue = null;
    player.stop();
  }

  function pausePlayback() {
    if (!player.playing && !player.buffering) return;
    surf.armed = false;
    heldQueue = player.queue;
    heldStation = player.currentStation;
    clearIntent();
    surf.resetFade();
    player.stop();
  }

  function resumePlayback() {
    if (player.playing || player.buffering) return;
    if (heldStation) playStation(heldStation, heldQueue, true);
    else if (directory.stations.length) playStation(directory.stations[0], directory.stations);
    else resumeLastStation();
  }

  function resumeLastStation() {
    if (player.playing || player.buffering) return;
    if (heldStation) {
      playStation(heldStation, heldQueue, true);
      return;
    }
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
      if (!preview || !Logic.shouldAutoplay(preview.token, root.intent, root.opened, true, root.surfActive)) return;
      if (preview.station) root.surfStation(preview.station, preview.queue, preview.token);
      else root.selectCountry(preview.iso, preview.name, true);
    }
  }

  function preview(key, target) {
    if (!surfActive || explicitIntent || resumeIntent || hoverTarget === key) return;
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

  function tuneStation(station, queue, continueHistory) {
    if (!continueHistory) previousQueue = null;
    if (library) library.ensureLoaded();
    player.play(station, queue, 0);
    heldStation = null;
    heldQueue = [];
  }

  function startStation(station, queue, continueHistory) {
    if (!station || !Logic.streamUrl(station.url)) return;
    surf.resetFade();
    surf.arm();
    tuneStation(station, queue, continueHistory);
  }

  function surfStation(station, queue, token) {
    if (!Logic.shouldAutoplay(token, intent, opened, true, surfActive)
        || !station || !Logic.streamUrl(station.url)) return;
    if ((player.playing || player.buffering) && player.currentStation.uuid === station.uuid) return;
    surf.switchStation(function () {
      if (library) library.dismissSurfHint();
      tuneStation(station, queue, false);
    }, player.playing);
  }

  function playStation(station, queue, continueHistory) {
    clearIntent();
    startStation(station, queue, continueHistory);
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
    else button.playRandomFromBar();
  }

  function playPrevious() {
    if (!library) return;
    clearIntent();
    const token = intent;
    resumeIntent = token;
    library.whenLoaded(function () {
      if (!root || !Logic.isCurrent(token, root.resumeIntent)) return;
      root.resumeIntent = 0;
      if (!root.previousStation) return;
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
    function play(): void { root.resumeLastStation(); }
    function playPause(): void {
      if (player.playing || player.buffering) root.pausePlayback();
      else if (root.canStop) root.stopPlayback();
      else root.resumeLastStation();
    }
    function next(): void { root.playNext(); }
    function previous(): void { root.playPrevious(); }
    function random(): void { button.playRandomFromBar(); }
    function surf(): void { root.toggleSurf(); }
    function status(): string {
      return JSON.stringify({
        surfEnabled: root.surfEnabled,
        surfArmed: root.surfArmed,
        surfSound: root.surfSound,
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
    text: "󰇧"
    slotSize: Style.bar.statusSlot
    foreground: root.barForeground
    active: player.playing || player.buffering || player.playbackFailed
    activeColor: player.playbackFailed ? Commons.Color.urgent
      : Util.alpha(Commons.Color.accent, pulse.running ? pulseOpacity : 1)
    tooltipText: {
      const volume = Commons.I18n.formatNumber(Math.round((player.muted ? 0 : root.volume) * 100));
      if (showWheelVolume && !player.playing)
        return strings.t("bar.volume", "Volume: %1%").arg(volume);
      if (player.playbackFailed) {
        const error = tooltipPart(strings.t(player.errorKey), 160).replace(/\.$/, "");
        return strings.t("bar.error", "%1: right-click to retry").arg(error);
      }
      const station = player.currentStation;
      const name = tooltipPart(station ? station.name : "", 80) || strings.t("player.unknownStation");
      if (player.buffering) return strings.t("bar.buffering", "Tuning %1").arg(name);
      if (player.playing) {
        const country = station ? Model.prettyCountry(station.country) || station.countrycode : "";
        const detail = tooltipPart(player.nowTitle || country, 100);
        const format = detail ? strings.t("bar.playing", "%1 · %2 · %3%")
          : strings.t("bar.playingVolume", "%1 · %2%");
        const parts = detail ? [name, detail, volume] : [name, volume];
        return format.replace(/%([123])/g, (_, position) => parts[position - 1]);
      }
      return strings.t("bar.idle", "World Radio: click for the globe");
    }

    property real pulseOpacity: 1
    property int wheelRemainder: 0
    property real pendingWheelVolume: -1
    property bool showWheelVolume: false

    function tooltipPart(value, limit) {
      return Logic.safeTooltip(Logic.boundedString(value, limit).replace(/[\uD800-\uDBFF]$/, ""));
    }

    function playRandomFromBar() {
      directory.cancelRequest("barRandom");
      if (root.randomChoices.length) {
        root.playRandom();
        return;
      }
      root.clearIntent();
      const token = root.intent;
      root.resumeIntent = token;
      if (root.library) root.library.whenLoaded(() => playRandomWhenReady(token));
      else playRandomWhenReady(token);
    }

    function playRandomWhenReady(token) {
      if (!Logic.isCurrent(token, root.resumeIntent)) return;
      if (root.randomChoices.length) {
        root.playRandom();
        return;
      }
      const limit = Logic.MAX_STATIONS;
      const key = "barRandom";
      const job = directory.beginRequest(key);
      directory.queryMirrors(key, job, base => Model.topStationsUrl(base, limit),
        256 * 1024, rows => Model.cleanStationList(rows, limit, "", directory.unknownStationName), list => {
          if (!Logic.isCurrent(token, root.resumeIntent)) return;
          root.resumeIntent = 0;
          const current = root.playbackStation;
          const choices = (list || []).filter(station => !current || station.uuid !== current.uuid);
          if (choices.length) root.playStation(choices[Math.floor(Math.random() * choices.length)], choices);
        });
    }

    SequentialAnimation {
      id: pulse
      running: player.buffering && !Style.reduceMotion
      loops: Animation.Infinite
      NumberAnimation {
        target: button
        property: "pulseOpacity"
        from: 1
        to: 0.45
        duration: Style.duration(350)
        easing.type: Easing.InOutSine
      }
      NumberAnimation {
        target: button
        property: "pulseOpacity"
        from: 0.45
        to: 1
        duration: Style.duration(350)
        easing.type: Easing.InOutSine
      }
    }

    Rectangle {
      visible: player.playing || player.playbackFailed
      width: Style.space(4)
      height: width
      radius: width / 2
      anchors.centerIn: parent
      anchors.horizontalCenterOffset: Style.bar.iconSize / 2
      anchors.verticalCenterOffset: Style.bar.iconSize / 2
      color: button.activeColor
      scale: button.pressScale
    }

    Timer {
      id: saveWheelVolume
      interval: 400
      onTriggered: {
        const value = button.pendingWheelVolume;
        button.pendingWheelVolume = -1;
        // A newer panel adjustment or settings update takes precedence.
        if (root.volumePreview !== value) return;
        root.persistSettings({ volume: value });
        root.volumePreview = -1;
      }
    }

    onTooltipHoveredChanged: {
      if (tooltipHovered) return;
      showWheelVolume = false;
      wheelRemainder = 0;
    }
    onTooltipTextChanged: {
      if (bar && tooltipHovered) bar.showTooltip(button, tooltipText);
    }
    onPressed: function (b) {
      showWheelVolume = false;
      if (b === Qt.LeftButton) root.toggle();
      else if (b === Qt.MiddleButton) playRandomFromBar();
      else if (b === Qt.RightButton) {
        directory.cancelRequest("barRandom");
        if (root.canStop) root.stopPlayback();
        else if (player.playbackFailed) root.retryPlayback();
        else if (root.heldStation) root.resumePlayback();
        else root.resumeLastStation();
      }
    }
    onWheelMoved: function (delta) {
      const wheel = Util.wheelSteps(wheelRemainder, delta);
      wheelRemainder = wheel.remainder;
      if (wheel.steps === 0) return;
      const nextVolume = Util.clamp(Math.round((root.volume + wheel.steps * 0.05) * 10000) / 10000, 0, 1);
      if (wheel.steps > 0) player.muted = false;
      if (nextVolume !== root.volume) {
        pendingWheelVolume = nextVolume;
        root.volumePreview = nextVolume;
        saveWheelVolume.restart();
      }
      showWheelVolume = true;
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
    surfEnabled: root.surfEnabled
    surfActive: root.surfActive
    surfSound: root.surfSound
    autoSpin: root.autoSpin
    showTerminator: root.showTerminator
    showSurfHint: root.showSurfHint
    surfDwellKey: root.pendingPreview ? root.hoverTarget : ""
    statusText: root.statusText
    countryError: directory.countryError ? strings.t(directory.countryError) : ""
    stationError: directory.stationError ? strings.t(directory.stationError) : ""
    playbackError: player.errorKey ? strings.t(player.errorKey) : ""
    favorites: root.favorites
    favoriteIds: root.favoriteIds
    recents: root.recents
    libraryProtected: !!root.library && root.library.writeProtected
    searchResults: root.searchResults
    searching: root.searching
    searchError: root.searchError
    canNext: root.canNext
    canPrevious: root.canPrevious
    playbackFailed: root.playbackFailed
    nowTitle: root.nowTitle

    onCloseRequested: root.close()
    onSwitchPanelRequested: function (direction) { root.switchPanel(direction); }
    onReloadRequested: {
      root.clearIntent();
      directory.reload();
    }
    onSurfToggled: root.toggleSurf()
    onSurfSoundToggled: root.toggleSurfSound()
    onCountryHovered: function (key, iso, name) { root.preview(key, { iso: iso, name: name }); }
    onCountrySelected: function (iso, name) { root.selectCountry(iso, name, false); }
    onStationHovered: function (key, station, queue) { root.preview(key, { station: station, queue: queue }); }
    onHoverExited: function (key) { root.cancelHover(key); }
    onStationActivated: function (station) { root.activateStation(station, panel.stationRows); }
    onFavoriteToggled: function (station) { root.toggleFavorite(station); }
    onSearchRequested: function (query) { root.searchStations(query); }
    onRetryRequested: root.retryPlayback()
    onNextRequested: root.playNext()
    onPreviousRequested: root.playPrevious()
    onRandomRequested: button.playRandomFromBar()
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
