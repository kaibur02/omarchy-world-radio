import QtQuick
import QtMultimedia
import qs.Commons

Item {
  id: root
  visible: false

  property bool panelOpen: false
  property bool surfEnabled: true
  property bool armed: false
  readonly property bool active: panelOpen && surfEnabled && armed

  property bool soundEnabled: false
  property bool muted: false
  property real volume: 0.8
  property var audioDevice: null

  property real gain: 1
  property bool awaitingStream: false
  property var pendingSwitch: null
  property bool soundPending: false

  onPanelOpenChanged: if (!panelOpen) armed = false
  onSoundEnabledChanged: if (!soundEnabled) silenceSound()
  onMutedChanged: if (muted) silenceSound()
  onActiveChanged: if (!active) silenceSound()

  function arm() {
    if (panelOpen) armed = true;
  }

  function switchStation(stage, playing) {
    fadeIn.stop();
    pendingSwitch = stage;
    if (playing && gain > 0 && Style.duration(80) > 0) fadeOut.start();
    else commitSwitch();
  }

  function commitSwitch() {
    const stage = pendingSwitch;
    pendingSwitch = null;
    if (!stage) return;
    gain = 0;
    awaitingStream = true;
    stage();
    playSound();
  }

  function cancelPendingSwitch() {
    if (!pendingSwitch) return;
    pendingSwitch = null;
    fadeOut.stop();
    if (!awaitingStream) restoreGain();
  }

  function streamPlaying() {
    if (!awaitingStream) return;
    awaitingStream = false;
    if (!pendingSwitch) restoreGain();
  }

  function restoreGain() {
    if (Style.duration(220) > 0) fadeIn.restart();
    else gain = 1;
  }

  function resetFade() {
    pendingSwitch = null;
    awaitingStream = false;
    fadeOut.stop();
    fadeIn.stop();
    gain = 1;
  }

  function silenceSound() {
    soundPending = false;
    const loaded = sound.item as SoundEffect;
    if (loaded) loaded.stop();
  }

  function playSound() {
    if (!active || !soundEnabled || muted || volume <= 0 || cooldown.running) return;
    cooldown.start();
    soundPending = true;
    sound.active = true;
    playLoadedSound();
  }

  function playLoadedSound() {
    const effect = sound.item as SoundEffect;
    if (!soundPending || !effect || effect.status !== SoundEffect.Ready) return;
    soundPending = false;
    effect.play();
  }

  NumberAnimation {
    id: fadeOut
    target: root
    property: "gain"
    to: 0
    duration: Style.duration(80)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
    onFinished: root.commitSwitch()
  }

  NumberAnimation {
    id: fadeIn
    target: root
    property: "gain"
    to: 1
    duration: Style.duration(220)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
  }

  Timer {
    id: cooldown
    interval: 350
    onTriggered: root.soundPending = false
  }

  Loader {
    id: sound
    active: false
    onLoaded: root.playLoadedSound()
    sourceComponent: SoundEffect {
      property MediaDevices devices: MediaDevices {}
      source: Qt.resolvedUrl("assets/dial-tune.wav")
      audioDevice: root.audioDevice || devices.defaultAudioOutput
      volume: root.volume * 0.22
      muted: root.muted || !root.soundEnabled
      loops: 1
      onStatusChanged: root.playLoadedSound()
    }
  }
}
