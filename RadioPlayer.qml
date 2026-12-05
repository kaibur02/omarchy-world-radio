import QtQuick
import Quickshell.Services.Pipewire
import QtMultimedia
import "RadioLogic.js" as Logic

// Each tune owns its media object so callbacks from a stopped stream cannot
// alter a newer session. Audio device discovery exists only during playback.
Item {
  id: root
  visible: false

  property real volume: 0.8
  property int allowedPreview: 0
  property var currentStation: null
  property string currentUrl: ""
  property var queue: []
  property int previewIntent: 0
  property int attempts: 0
  property var session: null
  property bool reported: false
  property bool playing: false
  property bool buffering: false
  property bool muted: false
  property string errorKey: ""
  property string statusKey: ""

  readonly property string playingIso: (playing || buffering) && currentStation ? currentStation.countrycode : ""
  readonly property var nextStation: Logic.nextStation(queue, currentStation)
  readonly property bool playbackFailed: errorKey !== "" && previewIntent === 0
  readonly property string nowTitle: playing && session ? session.trackTitle : ""
  signal streamStarted(var station)

  Timer {
    id: stallTimer
    interval: 12000
    onTriggered: if (root.session) root.session.fail("player.stalled")
  }

  Timer {
    id: retargetTimer
    interval: 350
    onTriggered: {
      if (!root.session || root.session.failing || !(root.playing || root.buffering)) return;
      root.startSession(root.currentUrl);
    }
  }

  Component {
    id: sessionComponent

    Item {
      id: attempt

      property bool failing: false
      readonly property string trackTitle: Logic.trackTitle(media.metaData.stringValue(MediaMetaData.Title),
        root.currentStation ? root.currentStation.name : "")
      readonly property var sink: Pipewire.defaultAudioSink
      readonly property var audioDevice: {
        const outputs = devices.audioOutputs;
        if (sink) {
          for (const output of outputs)
            if (sink.name && String(output.id) === sink.name) return output;
          for (const output of outputs)
            if (sink.description && output.description === sink.description) return output;
        }
        return devices.defaultAudioOutput;
      }
      // The sink name covers device changes that Qt hasn't enumerated yet.
      readonly property string deviceKey: (sink ? sink.name : "") + "|" + String(audioDevice.id || "")
      onDeviceKeyChanged: {
        if (root.session === attempt && !failing && (root.playing || root.buffering)) retargetTimer.restart();
      }

      function start(url) {
        media.source = url;
        media.play();
      }

      function shutdown() {
        media.stop();
        media.source = "";
      }

      function fail(key) {
        if (root.session !== attempt || failing) return;
        failing = true;
        // InvalidMedia and errorOccurred can both fire for the same failure.
        Qt.callLater(function () {
          if (root.session === attempt) root.failStream(key);
        });
      }

      function update() {
        if (root.session !== attempt || failing) return;
        if (media.mediaStatus === MediaPlayer.InvalidMedia) { fail("player.unreachable"); return; }
        if (media.mediaStatus === MediaPlayer.EndOfMedia) { fail("player.ended"); return; }

        if (media.playbackState === MediaPlayer.PlayingState
            && (media.mediaStatus === MediaPlayer.BufferedMedia || media.mediaStatus === MediaPlayer.LoadedMedia)) {
          root.playing = true;
          root.buffering = false;
          root.statusKey = "player.live";
          stallTimer.stop();
          if (!root.reported) {
            root.reported = true;
            root.streamStarted(root.currentStation);
          }
        } else {
          root.startBuffering();
        }
      }

      MediaDevices { id: devices }

      MediaPlayer {
        id: media
        audioOutput: AudioOutput {
          device: attempt.audioDevice
          volume: root.muted ? 0 : root.volume
        }
        onPlaybackStateChanged: attempt.update()
        onMediaStatusChanged: attempt.update()
        onErrorOccurred: attempt.fail("player.unreachable")
      }
    }
  }

  function startBuffering() {
    playing = false;
    buffering = true;
    statusKey = "player.tuning";
    if (!stallTimer.running) stallTimer.start();
  }

  function releaseSession() {
    retargetTimer.stop();
    const previous = session;
    session = null;
    if (previous) {
      previous.shutdown();
      previous.destroy();
    }
  }

  function startSession(url) {
    releaseSession();
    startBuffering();
    session = sessionComponent.createObject(root);
    session.start(url);
  }

  function play(station, stations, preview) {
    const url = station && Logic.streamUrl(station.url);
    if (!url) return;
    if (url === currentUrl && currentStation && currentStation.uuid === station.uuid && session && !session.failing) {
      if (!preview) {
        currentStation = station;
        queue = stations.slice();
        previewIntent = 0;
      }
      return;
    }
    queue = stations.slice();
    previewIntent = preview;
    attempts = 1;
    tune(station, url);
  }

  function tune(station, url) {
    currentStation = station;
    currentUrl = url;
    reported = false;
    errorKey = "";
    stallTimer.stop();
    startSession(url);
  }

  function cancelPendingPreview(token) {
    if (session && !reported && Logic.isCurrent(previewIntent, token)) stop();
  }

  function stop() {
    releaseSession();
    stallTimer.stop();
    currentStation = null;
    currentUrl = "";
    queue = [];
    previewIntent = 0;
    playing = false;
    buffering = false;
    errorKey = "";
    statusKey = "player.stopped";
  }

  function failStream(key) {
    releaseSession();
    stallTimer.stop();
    if (attempts < 2 && Logic.isCurrent(previewIntent, allowedPreview) && nextStation) {
      const url = Logic.streamUrl(nextStation.url);
      if (url) {
        attempts++;
        tune(nextStation, url);
        return;
      }
    }
    currentUrl = "";
    playing = false;
    buffering = false;
    errorKey = key;
    statusKey = "";
  }
}
