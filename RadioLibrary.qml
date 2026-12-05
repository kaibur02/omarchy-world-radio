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

  property FileView storage: FileView {
    path: root.loadRequested && root.stateDir ? root.stateDir + "/library.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: {
      const data = root.storage.data();
      root.load(data.byteLength <= Logic.LIBRARY_BYTES ? root.storage.text() : "");
    }
    onLoadFailed: root.load("")
    onSaved: root.saveFinished()
    onSaveFailed: root.saveFinished()
  }

  function ensureLoaded() {
    if (loadRequested) return;
    loadRequested = true;
    if (!stateDir) load("");
  }

  function load(text) {
    if (ready) return;
    const state = Logic.readLibrary(text);
    favorites = state.favorites;
    recents = state.recents;
    lastStation = state.lastStation;
    // FileView must finish its read before an action can start a write.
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
      favorites = Logic.toggleFavorite(favorites, clean);
      scheduleSave();
    });
  }

  function recordStation(station) {
    const clean = Logic.cleanStationRecord(station);
    if (!clean) return;
    whenLoaded(function () {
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
    if (!stateDir || saving || !dirty) return;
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
