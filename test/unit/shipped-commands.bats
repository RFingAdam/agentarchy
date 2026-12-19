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
