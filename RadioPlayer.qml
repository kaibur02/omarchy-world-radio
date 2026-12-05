import QtQuick
import Quickshell.Services.Pipewire
import QtMultimedia
import "Model.js" as Model

// Playback: MediaPlayer + AudioOutput that follows the system default sink,
// the current station, and the play / stop / advance-on-failure intent.
// Knows nothing about the directory: the owner feeds it `queue` (the list to
// advance through) and `volume`, and listens to the signals.
Item {
  id: root
  visible: false

  // ---- in ----
  property var queue: []              // stations to advance through on failure
  property real volume: 0.8           // 0..1, applied unless muted

  // ---- state ----
  property var currentStation: null
  property string currentUrl: ""
  property bool playing: false
  property bool buffering: false
  property bool muted: false

  readonly property string playingIso: currentStation ? String(currentStation.countrycode || "") : ""
  readonly property string nowPlayingText: currentStation
    ? (currentStation.name + "  ·  " + Model.stationLabel(currentStation)) : "Nothing playing"

  // ---- out ----
  // The stream reached the playing state for `station`.
  signal streamStarted(var station)
  // One-line status and error for the UI. An empty error clears it.
  signal statusMessage(string text)
  signal errorMessage(string text)

  // Qt's PipeWire backend resolves the "default" output once, when the
  // AudioOutput opens its stream, and pins node.target to that node — so a
  // live stream never follows later default-device changes on its own. Read
  // the live default sink from Quickshell (Pipewire.defaultAudioSink, the
  // same source the omarchy audio panel uses), bind AudioOutput.device to
  // it, and re-open the stream when it changes so the radio follows the
  // system default like every other app.
  MediaDevices { id: mediaDevices }

  readonly property var pwDefaultSink: Pipewire.defaultAudioSink

  readonly property var defaultOutDevice: {
    var ds = pwDefaultSink;
    if (!ds) return null;
    var outs = mediaDevices.audioOutputs;
    var i;
    // Match the PipeWire node name first: it is unique, where the friendly
    // description is not (identical devices, and DSP filter nodes that
    // PipeWire also lists as outputs, can share one).
    var wantName = String(ds.name || "");
    if (wantName !== "")
      for (i = 0; i < outs.length; i++)
        if (String(outs[i].id || "") === wantName) return outs[i];
    var wantDesc = String(ds.description || "");
    if (wantDesc !== "")
      for (i = 0; i < outs.length; i++)
        if (String(outs[i].description || "") === wantDesc) return outs[i];
    // Unknown device: fall back to letting Qt pick, which is the behaviour
    // from before this fix rather than a broken one.
    return null;
  }

  // Stable identity of the resolved device, so a retarget only fires when the
  // device really changes and not on every audioOutputs refresh.
  readonly property string defaultOutKey: {
    var d = root.defaultOutDevice;
    return d ? (String(d.id || "") + "|" + String(d.description || "")) : "";
  }

  // Re-open a live stream so a new default device takes effect. Debounced
  // because a device change (a Bluetooth speaker connecting, say) updates the
  // default sink and the output list a beat apart, and both of those land
  // here — one restart per change, after everything has settled.
  Timer {
    id: retargetTimer
    interval: 350
    onTriggered: {
      if (!(root.playing || root.buffering) || root.currentUrl === "") return;
      var url = root.currentUrl;
      media.stop();
      media.source = "";
      media.source = url;
      media.play();
    }
  }
  onPwDefaultSinkChanged: retargetTimer.restart()
  onDefaultOutKeyChanged: retargetTimer.restart()

  MediaPlayer {
    id: media
    audioOutput: AudioOutput {
      id: audioOut
      // Never assign null here: before Pipewire is ready there is no resolved
      // device yet, and handing QAudioDevice a null logs a warning on every
      // shell start. MediaDevices' own default is a valid stand-in until then.
      device: root.defaultOutDevice !== null
        ? root.defaultOutDevice
        : mediaDevices.defaultAudioOutput
      volume: root.muted ? 0 : root.volume
    }
    onPlaybackStateChanged: {
      root.playing = playbackState === MediaPlayer.PlayingState;
      if (playbackState === MediaPlayer.PlayingState) {
        root.buffering = false;
        root.errorMessage("");
        root.statusMessage("Live · " + root.nowPlayingText);
        root.streamStarted(root.currentStation);
      } else if (playbackState === MediaPlayer.StoppedState && root.currentUrl !== "") {
        // Stopped with a URL set means buffering/handover, not a user stop.
      }
    }
    onMediaStatusChanged: {
      if (mediaStatus === MediaPlayer.LoadingMedia || mediaStatus === MediaPlayer.BufferingMedia
          || mediaStatus === MediaPlayer.StalledMedia) {
        root.buffering = true;
        root.statusMessage("Tuning… " + (root.currentStation ? root.currentStation.name : ""));
      } else if (mediaStatus === MediaPlayer.BufferedMedia || mediaStatus === MediaPlayer.LoadedMedia) {
        root.buffering = false;
      } else if (mediaStatus === MediaPlayer.InvalidMedia) {
        root.buffering = false;
        root.failStream("Stream unreachable — trying next station");
      } else if (mediaStatus === MediaPlayer.EndOfMedia) {
        root.failStream("Stream ended — trying next station");
      }
    }
    onErrorOccurred: function (error, errorString) {
      root.buffering = false;
      root.failStream(errorString || "Playback error — trying next station");
    }
  }

  function play(st) {
    if (!st || !st.url) return;
    if (st.url === root.currentUrl && root.playing) return;
    root.currentStation = st;
    root.currentUrl = st.url;
    root.errorMessage("");
    root.buffering = true;
    root.statusMessage("Tuning… " + st.name);
    media.source = st.url;
    media.play();
  }

  function stop() {
    root.currentStation = null;
    root.currentUrl = "";
    root.playing = false;
    root.buffering = false;
    root.errorMessage("");
    root.statusMessage("Stopped — hover the globe to tune in");
    media.stop();
    media.source = "";
  }

  function failStream(msg) {
    // Advance to the next station in the queue so a dead stream never leaves
    // silence behind.
    var idx = -1;
    for (var i = 0; i < queue.length; i++) {
      if (currentStation && queue[i].uuid === currentStation.uuid) { idx = i; break; }
    }
    if (idx >= 0 && idx + 1 < queue.length) {
      root.errorMessage(msg);
      play(queue[idx + 1]);
    } else {
      root.playing = false;
      root.buffering = false;
      root.errorMessage(msg);
      root.statusMessage("Idle");
      media.source = "";
    }
  }
}
