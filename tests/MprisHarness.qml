import QtQuick
import Quickshell
import Quickshell.Io

// Test harness for tests/mpris-bridge-qml.test.sh: a MprisBridge driven by
// lines read from the FIFO named in WR_TEST_FIFO; events are logged as WR_EVENT.
ShellRoot {
  MprisBridge {
    id: bridge
    interpreter: Quickshell.env("WR_TEST_PYTHON") || "/usr/bin/python3"
    onPlayRequested: console.log("WR_EVENT play")
    onPauseRequested: console.log("WR_EVENT pause")
    onPlayPauseRequested: console.log("WR_EVENT playpause")
    onStopRequested: console.log("WR_EVENT stop")
    onNextRequested: console.log("WR_EVENT next")
    onPreviousRequested: console.log("WR_EVENT previous")
    onRaiseRequested: console.log("WR_EVENT raise")
    onAvailableChanged: console.log("WR_EVENT available=" + available)
    onRunningChanged: console.log("WR_EVENT running=" + running)
  }

  Process {
    running: true
    command: ["cat", Quickshell.env("WR_TEST_FIFO")]
    stdout: SplitParser {
      onRead: function(line) {
        var space = line.indexOf(" ")
        var verb = space < 0 ? line : line.substring(0, space)
        var rest = space < 0 ? "" : line.substring(space + 1)
        if (verb === "active") bridge.active = rest === "1"
        else if (verb === "playing") bridge.playing = rest === "1"
        else if (verb === "title") bridge.title = rest
        else if (verb === "artist") bridge.artist = rest
        else if (verb === "art") bridge.artUrl = rest
        else if (verb === "volume") bridge.volume = Number(rest)
        else if (verb === "reset") bridge.reset()
        else if (verb === "quit") Qt.quit()
        console.log("WR_EVENT ack " + line)
      }
    }
  }
}
