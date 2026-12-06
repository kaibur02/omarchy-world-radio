import QtQuick
import Quickshell.Io
import "RadioLogic.js" as Logic

QtObject {
  id: root

  property string stateDir: ""
  property var favorites: []
  property var recents: []
  property var lastStation: null
  readonly property var favoriteIds: {
    const ids = {};
    for (const station of favorites) ids[station.uuid] = true;
    return ids;
  }

  property bool loadRequested: false
  property bool ready: false
  property var pendingActions: []
  property bool dirty: false
  property bool saving: false
  property bool writeProtected: false

  property BoundedStateRead loader: BoundedStateRead {
    onFinished: function (code, text) { root.load(code, text); }
  }

  // Write-only: FileView must never preload or read this path.
  property FileView storage: FileView {
    path: root.ready && !root.writeProtected && root.stateDir ? root.stateDir + "/library.json" : ""
    preload: false
    atomicWrites: true
    printErrors: false
    onSaved: root.saveFinished()
    onSaveFailed: root.saveFinished()
  }

  function ensureLoaded() {
    if (loadRequested) return;
    loadRequested = true;
    if (stateDir) loader.read(stateDir + "/library.json", Logic.LIBRARY_BYTES);
    else load(3, "");
  }

  function load(code, text) {
    const state = code === 0 ? Logic.readLibrary(text) : null;
    // Only a genuinely absent file is a writable new library. A corrupt,
    // unreadable or rejected file is preserved until the owner recovers it.
    writeProtected = !state && code !== 3;
    if (state) {
      favorites = state.favorites;
      recents = state.recents;
      lastStation = state.lastStation;
    }
    Qt.callLater(finishLoading);
  }

  function finishLoading() {
    ready = true;
    const actions = pendingActions;
    pendingActions = [];
    for (const action of actions) action();
  }

  function whenLoaded(action) {
    if (ready) { action(); return; }
    pendingActions.push(action);
    ensureLoaded();
  }

  function toggleFavorite(station) {
    const clean = Logic.cleanStationRecord(station);
    if (!clean) return;
    whenLoaded(function () {
      if (writeProtected) return;
      favorites = Logic.toggleFavorite(favorites, clean);
      scheduleSave();
    });
  }

  function recordStation(station) {
    const clean = Logic.cleanStationRecord(station);
    if (!clean) return;
    whenLoaded(function () {
      if (writeProtected) return;
      recents = Logic.rememberStation(recents, clean, Logic.MAX_RECENTS);
      lastStation = clean;
      scheduleSave();
    });
  }

  function scheduleSave() {
    dirty = true;
    Qt.callLater(save);
  }

  function save() {
    if (!ready || writeProtected || !stateDir || saving || !dirty) return;
    const text = JSON.stringify({ version: 1, favorites: favorites, recents: recents, lastStation: lastStation });
    if (Logic.utf8Size(text) > Logic.LIBRARY_BYTES) return;
    dirty = false;
    saving = true;
    storage.setText(text);
  }

  function saveFinished() {
    saving = false;
    if (dirty) Qt.callLater(save);
  }

  function flush() {
    if (saving) storage.waitForJob();
    save();
    if (saving) storage.waitForJob();
  }
}
