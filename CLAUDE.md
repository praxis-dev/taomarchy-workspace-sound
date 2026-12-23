# taomarchy-workspace-sound

Public, open source, part of taomarchy (interface tweaks for Omarchy). Keep
every detail of a real setup out of code, tests, commits and the README: no
user or host names, no paths of a real home folder, no device or monitor
models, no accounts, no lists of what one person has installed.

- `bin/workspace-sound` (Python, standard library only) is the whole logic:
  streams from `pactl -f json list sink-inputs` and `list clients`, windows
  from `hyprctl clients -j`, parents and systemd units from `/proc`.
  `rebuild` copies it beside the widget, so the widget never depends on the
  link in `~/.local/bin`.
- The widget is a patched copy of Omarchy's workspaces widget (`patch.py`,
  every edit must match exactly once), built from another copy of that
  widget among the user's plugins when there is one (`clonedFrom:
  omarchy.workspaces`), else from the packaged one. The hook is named `zz-`
  to run after the hooks that rebuild such copies.
- Never edit `/usr/share/omarchy`.
- What it stands on, to recheck after an Omarchy or PipeWire update: the
  three places `patch.py` edits; `WidgetButton` passing the mouse button to
  `onPressed` and having `foreground`, `fontFamily`, `tooltipText`; a stream's
  process in `pipewire.sec.pid` of its client record or in
  `application.process.id`; `corked` and `mute` in pactl's JSON; for the
  window that plays, among several of one program: the MPRIS names in
  `busctl --user --json=short list` with the `pid` of their owner, `GetAll`
  on `org.mpris.MediaPlayer2.Player` giving `PlaybackStatus` and
  `xesam:title` in `Metadata` (a program whose player says `Paused` counts
  as silent: Chromium's stream stays uncorked for seconds after a pause),
  `busctl --user monitor` giving its `PropertiesChanged` signals, and the browser putting that title into the
  title of the window (seen with Chromium; a tab behind another, or two
  streams playing at once, fall back to every workspace of the program,
  after two seconds of sound). For a short sound (a chat web app's message):
  `busctl --user --json=short monitor` printing one JSON object a line for
  each `Notify` call, with `sender` and `payload.data[4]` the body; the
  browser starting the body with the site, as `<a href="https://site/">`
  (when the notification server has `body-hyperlinks`) or bare; the site
  in the class of a web app's window (`chrome-<site>__-Default`) or its
  name in a tab's title. Not seen live yet with a real message. Without a
  notification (a site not allowed to notify): `windowtitlev2>>address,title`
  lines on Hyprland's `.socket2.sock`, the address without `0x`; seen live
  with a tone and a title change in a Chromium tab. A window's title follows
  its front tab only, so a message in a tab behind another gives no mark.
  The weakest clue, for a lasting sound no title places (a video embedded in
  a page gives the video's title to MPRIS while the window has the page's):
  `activewindowv2>>address` lines on the same socket and `hyprctl
  activewindow -j` at the start give the window in focus when the stream
  first sounded; not used for a stream that sounded already when `watch`
  began.
  `WORKSPACE_SOUND_DEBUG=1 bin/workspace-sound watch` prints each look to
  stderr; a quiet tone played from a browser tab is the way to try it.
- Whether a stream sounds: `parec --monitor-stream=<index>` gives the
  stream's own samples (zeros for silence and for a muted stream). The
  listener's node is named `quickshell-peak-monitor`, the name Omarchy's
  microphone widget skips (`isShellLevelMeter` in
  `shell/Commons/AudioNodesModel.js`); under another name the bar would
  show the microphone in use all the time. Recheck that name after an
  Omarchy update.
- Tests: `bash tests/run.sh` (made-up sound server, windows and processes;
  nothing real is muted). The look of the marks:
  `omarchy agent look plugin <built widget folder>`; the widget reads the real
  state when it starts, so to see chosen states set `running: false` on
  `soundWatch` in a scratch copy and pass `--set 'sound={"1":"on","4":"muted"}'`.
- Testing with real sound: never through the speakers. Load a null sink
  (`pactl load-module module-null-sink sink_name=test`), play a file of
  silence into it from a terminal (`paplay --device=test silence.wav`), unload
  the module after. Do not run `toggle` on a workspace where the user's own
  program plays: mute your own stream by its index instead
  (`pactl set-sink-input-mute`).
- The bar inside `agent-workspace desktop` has no sound server: the widget
  loads there but shows no marks.
- The README is the user's page: what changes for them, install, uninstall.
