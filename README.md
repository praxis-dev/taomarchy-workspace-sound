# taomarchy-workspace-sound

Which workspace makes sound, shown on the bar, and a mute switch for each
workspace.

- A workspace whose window plays sound gets a small speaker at the corner of
  its number in the bar.
- A right click (or middle click) on that number mutes everything that
  workspace plays; the speaker is then crossed out and dim. The same click
  brings the sound back. A left click goes to the workspace, as before.
- A paused player shows nothing, from the moment it is paused. A program
  that keeps a sound stream open without playing anything (a call app
  between calls) shows nothing either: the mark is there only while sound
  comes out, and for two seconds after. A muted workspace keeps its crossed speaker
  also while its player is paused, so the mute is not forgotten.
- A browser with windows on several workspaces marks the one whose window
  plays: the playing tab has to be the tab in front of its window once, and
  the mark then stays with that window when the tab goes behind another. The
  sound of a message in a chat web app marks the workspace of that app's
  window: the notification that comes with the sound names the site, or,
  without a notification, the one browser window whose title changed as the
  sound began (a count of unread messages on the tab in front) is taken.
  A video embedded in a page (a trailer inside an article) plays under its
  own title, which is in no window's title: it marks the workspace of the
  browser window you were in when it began to sound.
  When the window cannot be told (the playing tab is behind another, two
  tabs play at once, the program does not say what it plays), each of its
  workspaces is marked once the sound has lasted five seconds: a mark too
  many rather than none for music, and no mark for a short sound.
- Only the streams of that workspace are muted. The volume, the output and
  other workspaces stay as they are.
- Made and tested on Omarchy 4.6.1.

## Install

```bash
git clone https://github.com/praxis-dev/taomarchy-workspace-sound ~/.local/share/taomarchy-workspace-sound
~/.local/share/taomarchy-workspace-sound/install.sh
```

It links the `workspace-sound` command into `~/.local/bin`, builds the
workspaces widget with the marks into
`~/.config/omarchy/plugins/<user>.workspace-sound`, puts it in the bar in
place of the workspaces widget that is there (`~/.config/omarchy/shell.json`,
a copy of the file is kept), and writes a post-update hook that builds the
widget again after every `omarchy update`.

Needs `pactl` and `parec` (package `libpulse`), `python3`, `jq` and `rsync`; `busctl`
(part of systemd) tells the playing window of a browser.

## Uninstall

```bash
~/.local/share/taomarchy-workspace-sound/install.sh --remove
```

## The command

```
workspace-sound status         {"2":"on","5":"muted"}: workspace id and its state
workspace-sound status -v      the streams behind it
workspace-sound watch          the same line again whenever it changes
workspace-sound toggle <id>    mute everything that workspace plays, or unmute it
workspace-sound mute <id>
workspace-sound unmute <id>
```

Anything else that draws workspaces can show the same mark by reading
`workspace-sound status` or `watch`, and switch it with `toggle`. A key for
the workspace in view, in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + M", "Mute this workspace", "sh -c 'workspace-sound toggle \"$(hyprctl activeworkspace -j | jq .id)\"'")
```

## How it works

The sound server (PipeWire, through its PulseAudio interface) lists every
playing stream with the process that plays it. `workspace-sound` looks for
the window of that process: the process itself or one of its parents owns a
window (a player started in a terminal, a game under its launcher), or a
window's process runs in the same systemd unit (a game that left its
launcher's process tree). The workspace of that window is the workspace of
the stream. Streams of programs without a window (system sounds, a
notification daemon) belong to no workspace and are never touched.

The sound server calls a stream playing as long as it is open, also when it
carries silence. So `workspace-sound` listens to every open stream of a
program with a window (`parec --monitor-stream`, mono, 2000 samples a
second) and only checks whether the samples are silence; nothing is kept.
In sound mixers these listeners show as recordings named `workspace-sound`.

The sound server knows the program, not the window. For a program with
windows on several workspaces the window comes from MPRIS, where browsers
and players publish the title of what they play: the window whose title
contains that title is the one that plays. A short sound has no title; when
the program sends a desktop notification as the sound begins, and the text
of the notification starts with a site (browsers put it there), the window
whose class or title holds the site's name is the one. For that the watcher
reads the notifications passing on the session bus; it keeps the sender and
the site of each for ten seconds and nothing else. Without a notification,
Hyprland's events tell which windows changed their title; when one window
alone of the program did so as the sound began, it is the one. They also
tell which window is in focus: a sound that lasts and that nothing else
places goes to the window of its program that was in focus half a second
before it was first heard, if there was one.

The widget is not stored here. `rebuild` makes it from the workspaces widget
packaged with Omarchy, or from your own copy of that widget when you have
one, and adds the marks with `patch.py`. If an Omarchy update changes the
lines it edits, the rebuild fails with a desktop notification and the
previous build stays in use.
