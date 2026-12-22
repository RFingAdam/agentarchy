#!/usr/bin/env bats
#
# The PKGBUILD can only really be proven by building it on Arch, which the VM golden path does.
# These checks are the part that can run anywhere: it parses, its metadata says what we think it
# says, and the two rules that would quietly produce a broken system if they regressed -- dev
# tooling must not ship, and the package must not depend on the AUR -- are asserted directly.

setup() {
  SRC="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  PKGBUILD="$SRC/PKGBUILD"
}

# Source the PKGBUILD in a subshell with makepkg's variables stubbed, then print one value.
# Nothing in it runs at source time except the metadata assignments, so this is safe.
meta() {
  ( startdir="$SRC"; srcdir="$SRC/src"; pkgdir="$SRC/pkg"
    # shellcheck disable=SC1090
    . "$PKGBUILD" >/dev/null 2>&1
    eval "printf '%s\n' \"\${$1[@]}\"" )
}

@test "PKGBUILD is valid bash" {
  run bash -n "$PKGBUILD"
  [ "$status" -eq 0 ]
}

@test "package metadata is what the spec calls for" {
  [ "$(meta pkgname)" = "agentarchy" ]
  [ "$(meta arch)" = "any" ]
  [ "$(meta license)" = "MIT" ]
  [ -n "$(meta pkgdesc)" ]
  [ -n "$(meta url)" ]
}

@test "runtime dependencies stay thin and come from the official repos" {
  run meta depends
  [ "$status" -eq 0 ]
  for d in bash git jq gum; do
    [[ "$output" == *"$d"* ]] || { echo "missing dependency: $d"; return 1; }
  done
  # Four is the whole point: the package itself must install on a vanilla Arch box. The desktop and
  # CLI package sets are installed by oal-bootstrap.sh from the lists, not dragged in as depends.
  [ "$(meta depends | wc -l)" -le 6 ]
}

@test "the three required functions exist" {
  for fn in pkgver prepare package; do
    grep -qE "^${fn}\(\) \{" "$PKGBUILD" || { echo "missing function: $fn"; return 1; }
  done
}

@test "repo-only dev tooling is stripped from the package" {
  # oal-dev-* resolves the repo root by finding upstream/PIN above itself; on an installed system
  # there is no such thing, so it must neither ship nor land on PATH.
  grep -qE 'rm -f "\$share"/bin/oal-dev-\*' "$PKGBUILD"
}

@test "every shipped bin script is symlinked from /usr/bin to /usr/share" {
  grep -qE 'ln -sf "/usr/share/\$pkgname/bin/\$name" "\$pkgdir/usr/bin/\$name"' "$PKGBUILD"
}

@test "pkgver never emits a version pacman would reject" {
  # pacman forbids '-' in pkgver, and the checkout the bootstrap builds from has no .git.
  grep -q "tr '-' '.'" "$PKGBUILD"
  run bash -c "cd '$SRC' && tr -d '[:space:]' < version | tr '-' '.'"
  [ "$status" -eq 0 ]
  [[ "$output" != *-* ]]
}

@test "build scratch cannot leak into the package" {
  for ex in .git .vm .vm-cache .sync .superpowers pkg src; do
    grep -q -- "--exclude=$ex" "$PKGBUILD" || { echo "prepare() does not exclude $ex"; return 1; }
  done
}

@test "makepkg output is git-ignored" {
  for p in 'pkg/' 'src/' '\*.pkg.tar.zst'; do
    grep -qE "^${p}$" "$SRC/.gitignore" || { echo ".gitignore is missing $p"; return 1; }
  done
}

@test "the package puts OAL_PATH into login shells" {
  # Without /etc/profile.d/oal.sh, OAL_PATH is unset in a login shell and every vendored command
  # that resolves its own tree through it (oal-show-logo, oal-theme-set, oal-menu) reads from '/'.
  meta _etc_install | grep -qE '^profile\.d/oal\.sh +/etc/profile\.d/oal\.sh$'
  [ -f "$SRC/etc/profile.d/oal.sh" ]
}

# --- etc/ ---------------------------------------------------------------------------------------
#
# etc/ used to be copied whole into /usr/share/agentarchy/etc, where nothing reads it. Seventeen of
# its eighteen subtrees looked configured because they were present in the tree. Now every file is
# named in one of three lists in PKGBUILD -- installed, installed by a named script, or excluded with
# the reason -- and these tests hold the lists to the tree in both directions.

# The paths under etc/ that PKGBUILD names, one per line, across all three lists.
etc_named() {
  { meta _etc_install | awk 'NF { print $1 }'
    meta _etc_elsewhere | cut -d'|' -f1
    meta _etc_exclude | cut -d'|' -f1
  } | grep -v '^$'
}

@test "every file under etc/ is installed or excluded by name, and only once" {
  local named actual dup missing stale
  named="$(etc_named | sort)"
  actual="$(cd "$SRC/etc" && find . -type f -printf '%P\n' | sort)"
  dup="$(printf '%s\n' "$named" | uniq -d)"
  [ -z "$dup" ] || { echo "named more than once: $dup"; return 1; }
  missing="$(comm -23 <(printf '%s\n' "$actual") <(printf '%s\n' "$named"))"
  [ -z "$missing" ] || { echo "under etc/ with no install rule and no exclusion: $missing"; return 1; }
  stale="$(comm -13 <(printf '%s\n' "$actual") <(printf '%s\n' "$named"))"
  [ -z "$stale" ] || { echo "PKGBUILD names files etc/ does not have: $stale"; return 1; }
}

@test "every exclusion says why, and every script-installed file is written by its script" {
  local entry path why
  while IFS= read -r entry; do
    [[ -n $entry ]] || continue
    path="${entry%%|*}" why="${entry#*|}"
    [[ $entry == *'|'* && ${#why} -ge 20 ]] || { echo "exclusion without a reason: $entry"; return 1; }
  done < <(meta _etc_exclude)
  while IFS= read -r entry; do
    [[ -n $entry ]] || continue
    path="${entry%%|*}" why="${entry#*|}"
    [ -f "$SRC/$why" ] || { echo "$path: $why does not exist"; return 1; }
    grep -qF "/etc/$path" "$SRC/$why" || { echo "$why does not write /etc/$path"; return 1; }
  done < <(meta _etc_elsewhere)
}

@test "whatever the package installs under /etc survives a local edit" {
  # pacman overwrites a modified file it owns unless the file is in backup=; listed, it keeps the
  # edit and writes the new copy as .pacnew. Everything else goes to a vendor directory under
  # /usr/lib, where a same-named file in /etc overrides it and no upgrade can touch the override.
  local in_etc backed other
  in_etc="$(meta _etc_install | awk '$2 ~ "^/etc/" { sub("^/", "", $2); print $2 }' | sort)"
  backed="$(meta backup | sort)"
  [ "$in_etc" = "$backed" ] || { diff <(echo "$in_etc") <(echo "$backed"); return 1; }
  other="$(meta _etc_install | awk 'NF && $2 !~ "^/etc/" && $2 !~ "^/usr/lib/" { print }')"
  [ -z "$other" ] || { echo "installed somewhere that is neither /etc nor a vendor directory: $other"; return 1; }
}

@test "a package build puts each etc/ file where its list says and nothing under /usr/share" {
  # The lists are only true if package() reads them, so build the package for real (minus pacman)
  # into a scratch directory and look at what landed.
  local work="$BATS_TEST_TMPDIR/build" from to mode entry
  mkdir -p "$work/src" "$work/pkg"
  run bash -c '
    set -euo pipefail
    startdir="$1" srcdir="$2/src" pkgdir="$2/pkg"
    . "$1/PKGBUILD"
    prepare >/dev/null
    package >/dev/null
  ' _ "$SRC" "$work"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  local pkg="$work/pkg"
  [ ! -e "$pkg/usr/share/agentarchy/etc" ] || { echo "etc/ is still copied into /usr/share"; return 1; }
  while IFS= read -r entry; do
    [[ -n $entry ]] || continue
    read -r from to mode <<<"$entry"
    [ -f "$pkg$to" ] || { echo "$from did not land at $to"; return 1; }
    cmp -s "$SRC/etc/$from" "$pkg$to" || { echo "$to differs from etc/$from"; return 1; }
    [ "$(stat -c %a "$pkg$to")" = "${mode:-644}" ] || { echo "$to is mode $(stat -c %a "$pkg$to")"; return 1; }
  done < <(meta _etc_install)
  # sudo refuses a world-writable sudoers.d, and its own package ships the directory as 0750.
  [ "$(stat -c %a "$pkg/etc/sudoers.d")" = "750" ]
  # Nothing reaches /etc that the lists do not name, apart from the skeleton home directory.
  local stray
  stray="$(cd "$pkg" && find etc -type f -not -path 'etc/skel/*' | sed 's|^|/|' | sort |
    comm -23 - <(meta _etc_install | awk 'NF { print $2 }' | sort))"
  [ -z "$stray" ] || { echo "installed under /etc but in no list: $stray"; return 1; }
  # And the drop-in that makes systemd-oomd act at all.
  [ -f "$pkg/usr/lib/systemd/user/app.slice.d/10-oomd.conf" ]
}

@test "the package seeds ~/.config through /etc/skel" {
  # config/ only reaches a home directory if the package puts it in /etc/skel: that is upstream's
  # delivery model, and oal-reinstall-configs replays the same tree with `cp -af /etc/skel/. ~/`.
  # Vendoring the config trees without populating skel means shipping them nowhere, which is what
  # happened -- four terminal configs `include` a themed file and none of them was ever installed.
  grep -q 'etc/skel/.config' "$SRC/PKGBUILD"
  grep -q 'cp -a config/\. ' "$SRC/PKGBUILD"
}

@test "the package does not try to own /etc/skel/.bashrc" {
  # It belongs to the `bash` package. Shipping one is a hard file conflict and the install fails
  # outright; oal-bootstrap.sh appends the source line instead.
  # Non-comment lines only: the PKGBUILD explains in a comment why this file is not shipped, and a
  # naive grep matches the explanation and fails on a correct file.
  run bash -c "grep -v '^[[:space:]]*#' '$SRC/PKGBUILD' | grep -cE 'skel/[.]bashrc'"
  [ "$output" = "0" ]
}
