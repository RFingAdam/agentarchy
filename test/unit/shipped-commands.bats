#!/usr/bin/env bats
#
# Commands the package puts on PATH. Every one of the defects pinned here had the same shape: a
# command present, listed in --help, and unable to do anything, because the thing it needed first --
# a file, a shell -- is not on this tree. Present-and-inert is worse than absent, since nothing tells
# them apart until somebody runs it.

setup() {
  SRC="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
}

# What the package installs on PATH: bin/oal-* minus the dev tooling PKGBUILD strips.
shipped() {
  find "$SRC/bin" -maxdepth 1 -type f -name 'oal*' -not -name 'oal-dev-*' | sort
}

# --- the package channel commands (#47) --------------------------------------------------------------

@test "the package channel commands are not shipped, and the manifest says so" {
  # They switched between package repositories by copying default/pacman/* over /etc/pacman.conf,
  # and there is no Agentarchy package repository: oal-refresh-pacman died at its first cp. An
  # exclude line, not a deletion, because a deleted vendored file comes back on the next --apply.
  for c in channel-set channel-current version-channel refresh-pacman; do
    [ ! -e "$SRC/bin/oal-$c" ] || { echo "oal-$c is still on PATH"; return 1; }
    grep -qx "exclude bin/omarchy-$c" "$SRC/upstream/VENDOR-MANIFEST" ||
      { echo "oal-$c is not excluded in VENDOR-MANIFEST"; return 1; }
    ! grep -qx "bin/oal-$c" "$SRC/upstream/VENDORED-FILES.txt"
  done
  # And --help no longer offers a group for them.
  run "$SRC/bin/oal" --help
  [ "$status" -eq 0 ]
  [[ $output != *channel* ]] || { echo "oal --help still lists a channel group"; return 1; }
}

@test "no shipped command reads default/pacman, which this tree does not have" {
  [ ! -e "$SRC/default/pacman" ]
  # Non-comment lines: oal-reinstall-pkgs explains in a comment why it no longer reads them.
  local f found=""
  while IFS= read -r f; do
    grep -v '^[[:space:]]*#' "$f" | grep -q 'default/pacman' && found+=" ${f##*/}"
  done < <(shipped)
  [ -z "$found" ] || { echo "still reads default/pacman:$found"; return 1; }
}

@test "every path a shipped command names under OAL_PATH exists, apart from the known few" {
  # A literal "$OAL_PATH/<path>" is a command's own tree; if the path is not in this checkout, the
  # command fails at that line on every machine. Where the literal runs into a variable
  # ("$OAL_PATH/default/pacman/pacman-$channel.conf"), the directory part is what has to exist.
  #
  # The known few are tracked elsewhere and may only shrink: remove a line once its path resolves.
  local known='bin/oal-migrate migrations
bin/oal-plugin-catalog shell/plugins
bin/oal-shell-config config/oal/shell.json
bin/oal-system-sleep-monitor bin/oal-system-sleep-lock'
  local f rel p found=""
  while IFS= read -r f; do
    rel="bin/${f##*/}"
    while IFS= read -r p; do
      [[ -n $p ]] || continue
      if [[ $p == *'$' || $p == *- ]]; then p="${p%/*}"; else p="${p%/}"; fi
      p="${p%\$}"
      [[ -e $SRC/$p ]] && continue
      grep -qxF "$rel $p" <<<"$known" && continue
      found+="$rel -> $p"$'\n'
    done < <(grep -v '^[[:space:]]*#' "$f" | grep -oE '\$\{?OAL_PATH\}?/[A-Za-z0-9._/-]+\$?' |
      sed -E 's#^\$\{?OAL_PATH\}?/##')
  done < <(shipped)
  [ -z "$found" ] || { printf 'names a path this tree does not have:\n%s' "$found"; return 1; }
  # Every known entry still has to be true, so the list cannot rot into history.
  local cmd path
  while read -r cmd path; do
    [ -f "$SRC/$cmd" ] && [ ! -e "$SRC/$path" ] && grep -q "OAL_PATH}\?/$path" "$SRC/$cmd" ||
      { echo "known entry no longer true, remove it: $cmd $path"; return 1; }
  done <<<"$known"
}

# --- notifications and the on-screen display (#48) ---------------------------------------------------
#
# oal-shell is upstream's Quickshell IPC, excluded from vendoring with the shell it talks to. Six
# notification and OSD commands called it and exited 127; oal-crash-watch calls one of them before
# announcing a crash. They speak to Plasma now: org.freedesktop.Notifications, org.kde.osdService
# and plasmanotifyrc.

# A directory of stand-in commands, put first on PATH by the tests that use it.
shim_dir() {
  local d="$BATS_TEST_TMPDIR/shim-$1"
  mkdir -p "$d"
  printf '%s' "$d"
}

# Every word "oal-shell" in a file, comments included: that is what upstream/DANGLING.txt counts,
# and a comment that names the IPC is how the next person decides to call it again.
names_shell() { grep -qw 'oal-shell' "$1"; }

@test "no notification or OSD command names the shell that was never vendored" {
  local c bad=""
  for c in notification-dismiss notification-wait notification-weather notification-send osd \
    toggle-notification-silencing reminder system-lock chromium-ytdlp-host; do
    [ -f "$SRC/bin/oal-$c" ] || { echo "oal-$c is gone; this list is out of date"; return 1; }
    names_shell "$SRC/bin/oal-$c" && bad+=" oal-$c"
  done
  [ -z "$bad" ] || { echo "still name oal-shell:$bad"; return 1; }
}

@test "the shipped commands that still name oal-shell are exactly the ones docs/menu.md lists" {
  # Not part of #48: each needs its own decision and docs/menu.md says which. The list may only
  # shrink -- port one, and this test tells you to take it off.
  local open='oal-apply-lock oal-audio-source-switch oal-shell-config oal-theme-bg-set oal-theme-set oal-update-status'
  local f found=""
  while IFS= read -r f; do
    names_shell "$f" && found+="${f##*/} "
  done < <(shipped)
  [ "${found% }" = "$open" ] || { echo "expected: $open"; echo "found:    ${found% }"; return 1; }
  for f in $open; do
    grep -q "\`$f\`" "$SRC/docs/menu.md" || { echo "docs/menu.md does not account for $f"; return 1; }
  done
}

@test "the OSD uses Plasma's own bar for a level and showText for anything else" {
  local shim log="$BATS_TEST_TMPDIR/osd.log"
  shim="$(shim_dir osd)"
  printf '#!/bin/bash\nprintf "%%s|" "$@" >>"%s"; echo >>"%s"\n' "$log" "$log" >"$shim/qdbus6"
  chmod +x "$shim/qdbus6"
  export PATH="$shim:$SRC/bin:$PATH"
  oal-osd -i brightness -p 40
  oal-osd -i keyboard -p 100
  oal-osd -i volume-high -p 70
  oal-osd -i microphone-muted -m "Microphone muted"
  oal-osd -i volume-medium -m "Speakers"
  oal-osd -i 󰇚 -m Downloading -p 45 -d 8000
  run cat "$log"
  [ "${lines[0]}" = "org.kde.plasmashell|/org/kde/osdService|org.kde.osdService.brightnessChanged|40|" ]
  [ "${lines[1]}" = "org.kde.plasmashell|/org/kde/osdService|org.kde.osdService.keyboardBrightnessChanged|100|" ]
  [ "${lines[2]}" = "org.kde.plasmashell|/org/kde/osdService|org.kde.osdService.volumeChanged|70|" ]
  [ "${lines[3]}" = "org.kde.plasmashell|/org/kde/osdService|org.kde.osdService.showText|microphone-sensitivity-muted|Microphone muted|" ]
  [ "${lines[4]}" = "org.kde.plasmashell|/org/kde/osdService|org.kde.osdService.showText|audio-volume-medium|Speakers|" ]
  # A nerd-font glyph is not an icon name, so it is dropped rather than drawn as a missing icon.
  [ "${lines[5]}" = "org.kde.plasmashell|/org/kde/osdService|org.kde.osdService.showText||Downloading 45%|" ]
}

@test "the OSD refuses an empty or malformed request, and a missing qdbus6, out loud" {
  local shim bare
  shim="$(shim_dir osd-refuse)"
  printf '#!/bin/bash\nexit 0\n' >"$shim/qdbus6"
  chmod +x "$shim/qdbus6"
  PATH="$shim:$PATH" run "$SRC/bin/oal-osd"
  [ "$status" -ne 0 ] && [[ $output == *"nothing to show"* ]]
  PATH="$shim:$PATH" run "$SRC/bin/oal-osd" -i brightness -p lots
  [ "$status" -ne 0 ] && [[ $output == *"whole number"* ]]
  bare="$(shim_dir osd-bare)"
  ln -sf "$(command -v bash)" "$bare/bash"
  PATH="$bare" run "$SRC/bin/oal-osd" -m hello
  [ "$status" -ne 0 ] && [[ $output == *"qdbus6 is not installed"* ]]
  # And a plasmashell that does not answer is a failure, not a silent success.
  printf '#!/bin/bash\nexit 2\n' >"$shim/qdbus6"
  PATH="$shim:$PATH" run "$SRC/bin/oal-osd" -m hello
  [ "$status" -ne 0 ] && [[ $output == *"did not answer"* ]]
}

@test "waiting for the notification server returns as soon as it owns the name, and gives up otherwise" {
  local shim
  shim="$(shim_dir wait)"
  printf '#!/bin/bash\nexit 0\n' >"$shim/busctl"
  chmod +x "$shim/busctl"
  PATH="$shim:$PATH" run timeout 5 "$SRC/bin/oal-notification-wait" 10
  [ "$status" -eq 0 ]
  printf '#!/bin/bash\nexit 1\n' >"$shim/busctl"
  PATH="$shim:$PATH" run timeout 5 "$SRC/bin/oal-notification-wait" 1
  [ "$status" -eq 1 ]
}

@test "a sent notification can be dismissed by its summary, and only that one" {
  local shim log="$BATS_TEST_TMPDIR/close.log"
  shim="$(shim_dir dismiss)"
  # notify-send hands out ids 7, 8, 9... the way the server would.
  cat >"$shim/notify-send" <<SH
#!/bin/bash
n=\$(cat "$BATS_TEST_TMPDIR/next" 2>/dev/null || echo 7)
echo \$((n + 1)) >"$BATS_TEST_TMPDIR/next"
[[ " \$* " == *" --print-id "* ]] && echo "\$n"
exit 0
SH
  printf '#!/bin/bash\necho "$*" >>"%s"\n' "$log" >"$shim/qdbus6"
  chmod +x "$shim"/*
  export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/run" PATH="$shim:$SRC/bin:$PATH"
  mkdir -p "$XDG_RUNTIME_DIR"
  oal-notification-send "Pending Agentarchy Migrations" "Click to run 1 pending migration."
  oal-notification-send "Download complete" "a video"
  [ "$(cut -f2 "$XDG_RUNTIME_DIR/oal-notifications")" = $'Pending Agentarchy Migrations\nDownload complete' ]
  run oal-notification-dismiss "Agentarchy Migrations"
  [ "$status" -eq 0 ]
  [ "$(cat "$log")" = "org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications.CloseNotification 7" ]
  [ "$(cat "$XDG_RUNTIME_DIR/oal-notifications")" = $'8\tDownload complete' ]
  # Nothing left that matches is not an error.
  run oal-notification-dismiss "Agentarchy Migrations"
  [ "$status" -eq 0 ]
}

@test "a clickable notification is recorded too, while it is still waiting for the click" {
  # The migrations prompt is critical and clickable, which is exactly the one oal-migrate dismisses
  # once the migrations have run some other way. Its id has to be on record before the click.
  local shim
  shim="$(shim_dir dismiss-exec)"
  cat >"$shim/notify-send" <<SH
#!/bin/bash
echo 42
# Hold the popup open until the test has seen the id recorded, then click it.
for _ in \$(seq 50); do grep -q '^42' "$BATS_TEST_TMPDIR/run/oal-notifications" 2>/dev/null && break; sleep 0.1; done
echo default
SH
  chmod +x "$shim/notify-send"
  export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/run" PATH="$shim:$SRC/bin:$PATH"
  mkdir -p "$XDG_RUNTIME_DIR"
  oal-notification-send -u critical "Pending Agentarchy Migrations" "Click to run" \
    --exec "touch '$BATS_TEST_TMPDIR/clicked'"
  for _ in $(seq 50); do [ -e "$BATS_TEST_TMPDIR/clicked" ] && break; sleep 0.1; done
  [ -e "$BATS_TEST_TMPDIR/clicked" ]
  [ "$(cat "$XDG_RUNTIME_DIR/oal-notifications")" = $'42\tPending Agentarchy Migrations' ]
}

@test "do not disturb toggles Plasma's own setting, the one the applet shows" {
  local shim rc="$BATS_TEST_TMPDIR/plasmanotifyrc"
  shim="$(shim_dir dnd)"
  # A one-key stand-in for KConfig: the value lives in a file; --notify is logged, since without it
  # the notification server never rereads the setting.
  cat >"$shim/kreadconfig6" <<SH
#!/bin/bash
cat "$rc" 2>/dev/null || true
SH
  cat >"$shim/kwriteconfig6" <<SH
#!/bin/bash
[[ " \$* " == *" --notify "* ]] || { echo "written without --notify" >&2; exit 1; }
[[ " \$* " == *" --file plasmanotifyrc --group DoNotDisturb --key Until "* ]] || exit 1
if [[ " \$* " == *" --delete"* ]]; then rm -f "$rc"; else printf '%s' "\${!#}" >"$rc"; fi
SH
  chmod +x "$shim"/*
  export PATH="$shim:$PATH"
  run "$SRC/bin/oal-toggle-notification-silencing"
  [ "$status" -eq 0 ] && [[ $output == *"is on"* ]]
  # A year out, in KConfig's year,month,day,hour,minute,second form.
  [[ $(cat "$rc") =~ ^$(date -d '+1 year' +%Y),[0-9]+,[0-9]+,[0-9]+,[0-9]+,[0-9]+$ ]]
  run "$SRC/bin/oal-toggle-notification-silencing"
  [ "$status" -eq 0 ] && [[ $output == *"is off"* ]]
  [ ! -e "$rc" ]
  # A time already past is the applet's "off", so the next toggle turns it on rather than off.
  printf '2001,1,1,0,0,0' >"$rc"
  run "$SRC/bin/oal-toggle-notification-silencing"
  [[ $output == *"is on"* ]]
}

@test "a reminder set interactively asks how long and what for, then sets a timer" {
  local shim log="$BATS_TEST_TMPDIR/run.log"
  shim="$(shim_dir reminder)"
  cat >"$shim/oal-menu-input" <<'SH'
#!/bin/bash
case "$1" in
  *minutes*) echo 5 ;;
  *) echo "Check the oven" ;;
esac
SH
  printf '#!/bin/bash\nprintf "%%s\\n" "$@" >"%s"\n' "$log" >"$shim/systemd-run"
  printf '#!/bin/bash\nexit 0\n' >"$shim/oal-notification-send"
  chmod +x "$shim"/*
  export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/run" PATH="$shim:$PATH"
  mkdir -p "$XDG_RUNTIME_DIR"
  run "$SRC/bin/oal-reminder" -i
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qx -- '--on-active=5m' "$log"
  grep -qx 'Check the oven' "$log"
  # Cancelling the first question sets nothing.
  rm -f "$log"
  printf '#!/bin/bash\nexit 1\n' >"$shim/oal-menu-input"
  run "$SRC/bin/oal-reminder" -i
  [ "$status" -eq 0 ]
  [ ! -e "$log" ]
}

@test "the weather command answers in a notification" {
  local shim log="$BATS_TEST_TMPDIR/sent"
  shim="$(shim_dir weather)"
  printf '#!/bin/bash\necho "Chicago  ·  Temp 3°C  ·  Wind 10km/h"\n' >"$shim/oal-weather-status"
  printf '#!/bin/bash\nprintf "%%s\\n" "$@" >"%s"\n' "$log" >"$shim/oal-notification-send"
  chmod +x "$shim"/*
  PATH="$shim:$PATH" run "$SRC/bin/oal-notification-weather"
  [ "$status" -eq 0 ]
  grep -qx 'Chicago  ·  Temp 3°C  ·  Wind 10km/h' "$log"
  printf '#!/bin/bash\necho "Weather unavailable"; exit 1\n' >"$shim/oal-weather-status"
  PATH="$shim:$PATH" run "$SRC/bin/oal-notification-weather"
  grep -qx 'Weather unavailable' "$log"
}
