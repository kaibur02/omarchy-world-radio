import QtQuick
import Quickshell

ShellRoot {
  id: root
  readonly property bool protectedExpected: Quickshell.env("WR_TEST_PROTECTED") === "1"
  readonly property bool favoritesExpected: Quickshell.env("WR_TEST_FAVORITES") === "1"
  readonly property var station: {
    return { uuid: "434a4675-ffe5-4c4f-b17c-000000000002", name: "Test 2", url: "https://radio.example.test/2" };
  }

  SurfLibrary {
    id: library
    stateDir: Quickshell.env("WR_TEST_STATE")
    onReadyChanged: if (ready) verify.start()
  }

  Timer {
    id: verify
    interval: 100
    onTriggered: {
      const expectedFavorites = root.favoritesExpected ? 2 : root.protectedExpected ? 0 : 1;
      if (library.writeProtected !== root.protectedExpected
          || library.favorites.length !== expectedFavorites
          || library.recents.length !== (root.protectedExpected ? 0 : 1)
          || !library.surfHintReady
          || library.surfHintDismissed !== root.favoritesExpected) {
        console.error("LIBRARY_CHECK_FAILED", library.writeProtected, library.favorites.length, library.recents.length, library.surfHintReady);
        Qt.exit(1);
        return;
      }
      library.flush();
      console.info("LIBRARY_CHECK_OK");
      Qt.quit();
    }
  }

  Component.onCompleted: {
    library.recordStation(station);
    library.toggleFavorite(station);
  }
}
