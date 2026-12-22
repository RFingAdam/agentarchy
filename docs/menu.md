# The menu, and the 21 commands that had no shell

## What was wrong

`bin/oal-menu` was nine lines of argument shuffling around one call:

```bash
exec oal-shell shell toggle oal.menu "$(menu_payload "$route")"
```

`oal-shell` is upstream's Quickshell IPC. It was excluded from vendoring in Phase 0 as
compositor-bound, and the `oal.menu` plugin it talks to lives in a `shell/` tree that was never
vendored either. **21 vendored commands reference `oal-shell`**, and every one of them exited 127:
present on `PATH`, listed in `--help`, doing nothing.

So the menu was not unwired. There was nothing on this tree to wire up.

## The backend

**kdialog, a native Qt dialog.** It is not the prettiest option and it was not the first one.

fuzzel was, and on paper it is the better pick: a Wayland-native launcher of about 200 KB, themed
from the current palette, keyboard-excellent. It shipped, and then clicking an entry turned out not
to select it -- reported twice from a real mouse, on a desktop whose owner uses one. fuzzel's own
changelog says left click selects and launches, so this is not a documented limitation; whatever the
cause, the result was four menu entries that did nothing when clicked.

A picker that is beautiful and inert loses to a plain one that works. kdialog is KDE's own, so it is
themed by the colour scheme, and a list in a Qt dialog responds to a mouse without anyone having to
wonder. It also answers with the tag rather than the label, so the chosen value is matched back by
index with no string round-trip at all.

`OAL_MENU_BACKEND=fuzzel` restores the old picker for anyone who lives on the keyboard.

### What fuzzel was chosen for originally

**fuzzel, in dmenu mode.** A Wayland-native picker of about 200 KB, themed from the current palette
by `default/themed/fuzzel.ini.tpl` like every other surface.

It was chosen because `oal-menu-select` already had a contract other commands depend on (options
in as `glyph⇥label⇥subtext`, the label back out, stdin accepted), and that contract is a picker's.
fuzzel implements it directly, so the rewrite is a backend swap rather than a change other callers
have to notice.

What was rejected, and why:

- **KRunner.** Native, installed, already has a shortcut and an index. But its model is a search box
  and the `oal-*` tree is a tree, and it cannot be used as a blocking picker that returns a value to
  a shell script, which is exactly what `oal-menu-select` is.
- **rofi / wofi.** rofi is X11-first and the Wayland fork is a fork; wofi is thinly maintained.
  Neither buys anything over fuzzel here.
- **A QML surface of our own.** Would match the desktop perfectly and theme natively. It is also the
  most code and the most to maintain, for a picker, and that trade only makes sense once there is
  something a picker cannot express.

## The triage

Every command that referenced `oal-shell`, and what happened to it.

### Reimplemented (7): the menu family

| Command | |
|---|---|
| `oal-menu` | Rewritten as a tree over `oal-menu-select`. Native, not vendored. |
| `oal-menu-select` | Rewritten on fuzzel. Contract unchanged. Native, not vendored. |
| `oal-menu-clipboard`, `oal-menu-images`, `oal-menu-timezone` | Through `oal-menu-select` (#49). Clipboard reads Klipper's history over D-Bus and puts the chosen entry back; images is a list of names now, not a thumbnail grid; timezone uses `timedatectl` without `sudo`, so polkit prompts on screen. Captured in `upstream/patches/0032-menu-commands-through-the-picker.patch`. |
| `oal-menu-emoji` | Opens `plasma-emojier`, Plasma's own emoji selector: a picker needs emoji data to offer, and Plasma ships one with it. |
| `oal-menu-input` | A free-text answer is not something a picker returns, so it uses the picker's backends directly: `kdialog --inputbox`, or `fuzzel --prompt-only` with `OAL_MENU_BACKEND=fuzzel`. |

### Ported to Plasma's notification server and OSD (6)

Notifications and the on-screen display, not menus, so they went to the services Plasma already
runs rather than to the picker (#48). `test/unit/shipped-commands.bats` covers each with the D-Bus
and KConfig tools shimmed.

| Command | |
|---|---|
| `oal-notification-wait` | Waits for `org.freedesktop.Notifications` to have an owner, and only that. It also required a ping over the shell's IPC, which could never answer, so it burned its whole timeout on every call -- including the one `oal-crash-watch` makes before announcing a crash. |
| `oal-notification-dismiss` | The freedesktop API closes a popup by id, and only the sender learns the id, so `oal-notification-send` now records each one beside its headline in `$XDG_RUNTIME_DIR/oal-notifications` (the last hundred; a clickable one is recorded while it is still waiting for the click). Dismiss closes every recorded popup whose headline contains the argument, with `CloseNotification`. That is what lets `oal-migrate` take down the critical "Pending migrations" popup once the migrations have run another way. |
| `oal-osd` | Plasma's own OSD, `org.kde.osdService` over `qdbus6`: `brightnessChanged`, `keyboardBrightnessChanged`, `volumeChanged` and `microphoneVolumeChanged` for a level, which draw Plasma's bar, and `showText` for anything else. Upstream's icon names are mapped to freedesktop ones; a nerd-font glyph is dropped. Plasma decides how long the OSD stays up, so `--duration` is accepted and ignored. |
| `oal-toggle-notification-silencing` | Plasma's Do Not Disturb, the switch the notifications applet shows: `[DoNotDisturb] Until` in `plasmanotifyrc`, set a year out the way the applet stores "until turned off", written with `kwriteconfig6 --notify` so the server rereads it. Not the freedesktop `Inhibit` call, which lasts only as long as the caller's D-Bus connection. |
| `oal-reminder` | The reminders were always systemd timers and notifications. What called the shell was the bar indicator refresh, which is gone, and `-i`, which opened a panel and now asks two questions with `oal-menu-input`: how many minutes, and what for. |
| `oal-notification-weather` | Toggled a weather panel. Plasma's weather widget is the panel; the command now answers the question in a notification, from `oal-weather-status`. |

`oal-chromium-ytdlp-host` drove the old OSD and closed it over the IPC when a download ended.
Plasma's OSD hides itself, so the close is gone and the progress goes through `oal-osd`.

### Answered by Plasma directly (2)

`oal-apply-lock`, `oal-system-lock`. The session lock is `loginctl lock-session` and the greeter is
already ours. The menu's **System → lock** entry does this today; `oal-system-lock` already locks
through logind, and `oal-apply-lock` writes PAM files for a lock screen that is not here and asks
the shell's IPC whether it worked. It is redundant rather than broken and a candidate to drop at the
next vendoring review.

### Still open (5)

`oal-shell-config`, `oal-update-status`, `oal-theme-bg-set`, `oal-theme-set`,
`oal-audio-source-switch`.

`oal-theme-set`'s use is already documented in `docs/theme-hooks.md` as inert: the calls fail fast
and the wallpaper is applied by `oal-theme-set-kde` instead. The rest are individually small and none
is on a path anything currently takes.

## What the menu contains

Only entries that run a command which exists on this tree. That is enforced by
`test/unit/menu.bats`, which pulls the commands out of the source rather than from a list someone has
to remember to update, because an entry that silently does nothing is worse than an absent one, and
an entire menu of exactly that is what this replaced.

```
Hermes   the dashboard, fleet status, and what is waiting
Theme    every installed theme, applied with oal-theme-set
Layout   ubuntu / mint, applied with oal-layout-set
Agent    posture (oal-agent-profile), registered MCP servers (oal-mcp-status)
Tools    emoji, clipboard history, timezone
System   lock, log out, restart, shut down
```

Reachable from `Meta+Space` and from the dock.

### Why Hermes gets three entries and not a tree

There was a deeper one: board, task, action, confirm. Six levels of a picker that needs two clicks a
level, to promote one task. Hermes ships a dashboard built for driving boards, and a menu that
reimplements it badly is worse than a link to the real one. Claiming, promoting and completing happen
there. The OS's job is to put it one click away and to say, on the panel, when something is waiting.
