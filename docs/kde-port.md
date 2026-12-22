# The KDE port: what was kept, what was ported, what was dropped

Agentarchy vendors 648 files from an upstream Hyprland distribution and runs KDE Plasma 6.
Most of what came across is desktop-agnostic and works. Some of it is compositor-bound and
cannot. This file records the decision for each piece of that second group, so nobody has to
work it out twice.

`docs/theme-hooks.md` did this for the theme hooks. This is the same exercise for everything
else, and it exists because the alternative -- leaving a command on `PATH` that can only ever
exit 127 -- is indistinguishable from a working one until somebody runs it.

## The rule

A vendored command stays only if it does something on this desktop. Otherwise:

- **Port** it, if the feature is wanted and KDE has a mechanism for it.
- **Drop** it, if it is not wanted, or if porting means guessing at somebody else's service.

"Drop" means an `exclude` line in `upstream/VENDOR-MANIFEST`, not a deleted file: every gate
here is text-based and a deletion comes back on the next `--apply`.

## Ported

| Was | Is now | Why |
|---|---|---|
| `omarchy-launch-floating-terminal-with-presentation` | `bin/oal-run-in-terminal` | The float and the presentation were compositor rules. Finding a terminal and holding the window open is the part that mattered. |
| Quickshell menu (`default/oal/oal-menu.jsonc`) | `bin/oal-menu` | A hand-written tree over `kdialog`. Every entry runs a command that exists, and `test/unit/menu.bats` enforces it. |
| `oal-system-{lock,logout,reboot,shutdown}` | `bin/oal-session-end` | They drove uwsm and a window-closing helper that was never vendored, so `oal logout` exited 0 having done nothing. Now `loginctl` and `org.kde.Shutdown`, with `systemctl` as the no-session fallback. |
| Notification click targets (the `oal-exec` hint) | `notify-send --wait --action=` | The hint was read by the compositor shell, which is not here, so every "click to diagnose" notification was a dead popup. |
| `oal-notification-wait` | freedesktop probe only | It required `oal-shell notifications ping` as well, which can never succeed, so it burned its full timeout on every call. |
| `oal-osd`, `oal-notification-dismiss`, `oal-notification-weather`, `oal-toggle-notification-silencing`, `oal-reminder -i` | `org.kde.osdService`, freedesktop `CloseNotification`, `plasmanotifyrc`, `oal-menu-input` | Each exited 127 on the Quickshell IPC. `docs/menu.md` has the per-command detail. |
| Theme hooks | `docs/theme-hooks.md` | Ported or dropped one by one; `oal-theme-set-kde` was the piece that was missing entirely. |
| The `etc/` tree | named file by file in `PKGBUILD` | It was copied whole into `/usr/share/agentarchy/etc`, which nothing reads. Each file is now installed where its consumer looks (drop-ins in the `/usr/lib` vendor directories, the rest in `/etc` under `backup=`), installed by the script that already owns it, or excluded with the reason beside it. `test/unit/pkgbuild.bats` fails on a file in none of the three. |

## Dropped, and not coming back

| What | Why |
|---|---|
| `shell/`, `config/hypr`, `default/hypr`, `default/uwsm` | The Hyprland/Quickshell desktop. Excluded at the manifest, which is the only kind of "never" a text gate can enforce. |
| `oal-hyprland-*` | Window, monitor and workspace controls for a compositor that is not here. KWin's equivalents live in System Settings and `kwriteconfig6`. |
| `default/voxtype/**` | Dictation that could not be installed, offered by a first-run card. |
| Branding assets | Upstream's marks and wallpapers. Ours are in `default/branding/` and generated. |
| The channel cluster: `oal-channel-set`, `oal-channel-current`, `oal-version-channel`, `oal-refresh-pacman`, and the `pre-refresh-pacman` sample hook | They switch between upstream's stable, rc and edge package repositories by copying `default/pacman/*` over `/etc/pacman.conf`, and there is no Agentarchy package repository for them to switch between: `default/pacman/*` was already excluded for pointing at hosts that do not exist, so `oal-refresh-pacman` died at its first `cp`. The package is built from a checkout and updated by re-running the bootstrap. If a repository ever exists they come back with it (#47). `oal-update-available` still asks pacman about a package called `oal`; the answer is always no, which is right for a package built locally. |

## Still to decide

These are known-dead and still shipped. Each needs a call, not a patch:

- **`default/oal/oal-menu.jsonc`** -- 365 lines of Quickshell menu naming about forty absent
  commands and `~/.config/hypr/*.lua`. Nothing reads it. It sits beside the live `default/oal/`
  tree and is named exactly like "the menu config", so it is a landmine for the next person
  extending the menu. Recommend: exclude it.
- **`default/nautilus-python/`** -- a file-manager extension for a file manager this
  distribution does not install. Dolphin is the one that ships. Recommend: exclude it, or port
  the transcode action to a Dolphin service menu if it is wanted.
- **The web-app launchers** (`applications/{Basecamp,Discord,Google *,WhatsApp,X,YouTube}.desktop`)
  -- nine entries calling `oal-launch-webapp`, which was excluded from vendoring. A
  `chromium --app=` wrapper is about ten lines and Chromium is now installed, so these are
  cheap to revive. The open question is whether a distribution should put nine web apps in
  somebody's launcher by default; `PKGBUILD` currently says no, and that is a taste call.
  Their icons are also in `applications/icons/` rather than an icon theme, so a revival needs
  both halves.
- **`applications/{HEY,Zoom}.desktop`** -- these claim the `mailto:`, `zoommtg:` and `zoomus:`
  URL schemes and need service-specific handlers. Porting means guessing at another company's
  URL shapes, which is how you ship something that looks right and is not. Recommend: exclude.
- **`xdg-terminal-exec`** in `applications/{Docker,Disk Usage}.desktop` and
  `bin/oal-tui-install:87` -- not in any package list. `bin/oal-run-in-terminal` already does
  this job. Recommend: swap the three call sites.
- **`oal-system-factory-reset`** -- hard-requires `/usr/bin/oal-provision-owner`, which is
  never shipped, so it cannot succeed on any machine built from this tree.
- **`migrations/`** -- `oal-migrate` and the `oal-migrate-notify` unit are wired up and
  enabled, and the directory they read does not exist and never has. Either the feature is
  real or it is not.
- **Swap on zram.** `etc/sysctl.d/99-oal-sysctl.conf` (`vm.swappiness=150`, `page-cluster=0`)
  and `etc/tmpfiles.d/oal-zswap.conf` (zswap off) are tuned for swap on zram, and
  `default/systemd/zram-generator.conf.d/90-oal.conf` is the config for a zram-generator no package
  list installs. All three are inert together, and `PKGBUILD` excludes the first two rather than
  apply zram tuning to disk swap. Either zram-generator joins the base list and all three ship, or
  none of them does.
