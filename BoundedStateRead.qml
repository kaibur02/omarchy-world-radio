import QtQuick
import Quickshell.Io

// The worker bounds stdout before anything enters the shell's collector.
QtObject {
  id: root

  signal finished(int code, string text)
  property bool pending: false
  readonly property string helper: decodeURIComponent(String(Qt.resolvedUrl("helpers/read-state.py")).replace(/^file:\/\//, ""))

  function read(path, maxBytes) {
    if (pending) return;
    pending = true;
    deadline.restart();
    reader.command = ["/usr/bin/python3", "-I", helper, path, String(maxBytes)];
    reader.running = true;
  }

  function complete(code, text) {
    if (!pending) return;
    pending = false;
    deadline.stop();
    finished(code, text);
  }

  property Timer deadline: Timer {
    interval: 3000
    onTriggered: {
      if (root.reader.running) root.reader.running = false;
      root.complete(4, "");
    }
  }

  property Process reader: Process {
    stdout: StdioCollector { id: output }
    onExited: function (code, status) {
      root.complete(status === 0 ? code : 4, code === 0 && status === 0 ? output.text : "");
    }
  }
}
