import Quickshell.Io

// Keep the shared library's Surf preference beside its station data.
RadioLibrary {
  id: root

  property bool surfHintReady: false
  property bool surfHintDismissed: false

  property BoundedStateRead surfHintReader: BoundedStateRead {
    onFinished: function (code, text) {
      if (code === 0 && text === "true") root.surfHintDismissed = true;
      root.surfHintReady = true;
    }
  }

  property FileView surfHintStorage: FileView {
    path: root.loadRequested && root.stateDir ? root.stateDir + "/library-surf.json" : ""
    preload: false
    atomicWrites: true
    blockWrites: true
    printErrors: false
  }

  onLoadRequestedChanged: {
    if (!loadRequested) return;
    if (stateDir) surfHintReader.read(stateDir + "/library-surf.json", 4);
    else surfHintReady = true;
  }

  function dismissSurfHint() {
    if (surfHintDismissed) return;
    surfHintDismissed = true;
    if (stateDir) surfHintStorage.setText("true");
  }
}
