#!/usr/bin/env python3
"""Give a copy of Omarchy's workspaces widget a sound mark on each workspace.

Usage: patch.py <Workspaces.qml of the copy>

Adds to the widget: the state of every workspace, read from `workspace-sound
watch` (the program lies beside the widget); a small speaker in the corner of
the number of a workspace that makes sound, crossed out when it is muted; and
a right or middle click on that number to mute or unmute it. Every edit must
match exactly once; if Omarchy changed the code, exit 1 with the reason
rather than guess.
"""
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
s = path.read_text()


def swap(old, new):
    global s
    if s.count(old) != 1:
        print(f"workspaces widget: expected one of: {old!r}, found {s.count(old)}")
        sys.exit(1)
    s = s.replace(old, new)


swap('  moduleName: "omarchy.workspaces"\n', '''  moduleName: "omarchy.workspaces"

  // Workspace sound: workspace id -> "on" or "muted", as `workspace-sound
  // watch` prints it, one JSON line per change.
  property var sound: ({})
  readonly property string soundTool: Qt.resolvedUrl("workspace-sound").toString().replace(/^file:\\/\\//, "")

  function toggleSound(id) {
    Quickshell.execDetached([root.soundTool, "toggle", String(id)])
  }

  Process {
    id: soundWatch
    command: [root.soundTool, "watch"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var next = JSON.parse(line)
          if (next && typeof next === "object") root.sound = next
        } catch (e) {}
      }
    }
    onExited: soundRestart.start()
  }

  Timer {
    id: soundRestart
    interval: 5000
    onTriggered: soundWatch.running = true
  }
''')

swap('''        onPressed: function() {
          if (shown) root.cycleLayout()
''', '''        onPressed: function(button) {
          if (button === Qt.RightButton || button === Qt.MiddleButton) {
            if (sound !== "") root.toggleSound(modelData)
            return
          }
          if (shown) root.cycleLayout()
''')

swap('''        fixedHeight: root.barSize
''', '''        fixedHeight: root.barSize

        // Workspace sound: a speaker in the corner while a window here makes
        // sound, crossed out and dim while this workspace is muted.
        readonly property string sound: root.sound[String(modelData)] || ""
        tooltipText: sound === "on" ? "Makes sound. Right click: mute"
          : sound === "muted" ? "Muted. Right click: unmute" : ""

        Text {
          textFormat: Text.PlainText
          visible: parent.sound !== ""
          text: parent.sound === "muted" ? "\\u{F0581}" : "\\u{F057E}"
          color: parent.foreground
          opacity: parent.sound === "muted" ? 0.6 : 1
          font.family: parent.fontFamily
          font.pixelSize: Math.round(Style.font.body * 0.7)
          renderType: Text.NativeRendering
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.horizontalCenterOffset: root.vertical ? Style.space(9) : Style.space(7)
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: -Style.space(7)
        }
''')

path.write_text(s)
