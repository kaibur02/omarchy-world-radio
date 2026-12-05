import Quickshell.Io

// Keep the shared library's Surf preference beside its station data.
RadioLibrary {
  id: root

  property bool surfHintReady: false
  property bool surfHintDismissed: false

  property FileView surfHintStorage: FileView {
    path: root.loadRequested && root.stateDir ? root.stateDir + "/library-surf.json" : ""
    atomicWrites: true
    blockWrites: true
    printErrors: false
    onLoaded: {
      if (data().byteLength === 4 && text() === "true") root.surfHintDismissed = true;
      root.surfHintReady = true;
    }
    onLoadFailed: root.surfHintReady = true
  }

  onReadyChanged: if (ready && !stateDir) surfHintReady = true

  function dismissSurfHint() {
    if (surfHintDismissed) return;
    surfHintDismissed = true;
    if (stateDir) surfHintStorage.setText("true");
  }
}
