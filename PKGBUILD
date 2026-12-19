# Maintainer: Adam <https://github.com/RFingAdam>
#
# Packages this checkout as the `agentarchy` package: the whole tree lands in
# /usr/share/agentarchy and every user-facing bin/oal-* script is symlinked onto PATH.
#
# The tree is taken from the directory this PKGBUILD lives in (override with AGENTARCHY_SRC).
# Deliberately not a git+file:// source: oal-bootstrap.sh runs makepkg from a checkout that was
# rsynced onto the target with .git excluded, so a git source would fail in exactly the case that
# matters. Copying the working tree also means what you built is what you are looking at.

pkgname=agentarchy
pkgver=0.1.0
pkgrel=1
pkgdesc="Arch + KDE Plasma 6 desktop with an agent-first oal-* toolchain"
arch=('any')
url="https://github.com/RFingAdam/agentarchy"
license=('MIT')
depends=('bash' 'git' 'jq' 'gum')
makedepends=('git')
options=('!strip')
source=()

# --- etc/ -----------------------------------------------------------------------------------------
# Every file under etc/ is in exactly one of the three lists below, and test/unit/pkgbuild.bats fails
# on a file that is in none of them. The tree used to be copied whole into /usr/share/agentarchy/etc,
# where nothing reads it: seventeen of its eighteen subtrees looked configured because they were
# present, and were in effect not shipped at all.
#
# _etc_install: "<path under etc/> <destination> [mode]". Drop-ins go to the vendor directory the
# consuming system reads (/usr/lib/systemd/*.conf.d, /usr/lib/sysctl.d, ...), not to /etc: /etc is
# the administrator's, a same-named file there overrides ours, and an upgrade can never touch a local
# edit because the local edit is not in a file the package owns. The few that only /etc can hold
# are listed in backup=() below, so pacman keeps a modified copy and writes a .pacnew beside it
# instead of overwriting it.
_etc_install=(
  'profile.d/oal.sh                                   /etc/profile.d/oal.sh'
  'NetworkManager/conf.d/oal-wifi-powersave.conf      /usr/lib/NetworkManager/conf.d/oal-wifi-powersave.conf'
  'modprobe.d/oal-usb-autosuspend.conf                /usr/lib/modprobe.d/oal-usb-autosuspend.conf'
  'sysctl.d/90-oal-file-watchers.conf                 /usr/lib/sysctl.d/90-oal-file-watchers.conf'
  'systemd/logind.conf.d/20-inhibit-delay.conf        /usr/lib/systemd/logind.conf.d/20-inhibit-delay.conf'
  'systemd/oomd.conf.d/10-oal.conf                    /usr/lib/systemd/oomd.conf.d/10-oal.conf'
  'systemd/resolved.conf.d/10-disable-multicast.conf  /usr/lib/systemd/resolved.conf.d/10-disable-multicast.conf'
  'systemd/resolved.conf.d/20-docker-dns.conf         /usr/lib/systemd/resolved.conf.d/20-docker-dns.conf'
  'systemd/system.conf.d/10-faster-shutdown.conf      /usr/lib/systemd/system.conf.d/10-faster-shutdown.conf'
  'systemd/system.conf.d/20-oal-nofile.conf           /usr/lib/systemd/system.conf.d/20-oal-nofile.conf'
  'systemd/user.conf.d/20-oal-nofile.conf             /usr/lib/systemd/user.conf.d/20-oal-nofile.conf'
  'systemd/system/docker.service.d/no-block-boot.conf /usr/lib/systemd/system/docker.service.d/no-block-boot.conf'
  'systemd/system/plocate-updatedb.service.d/ac-only.conf /usr/lib/systemd/system/plocate-updatedb.service.d/ac-only.conf'
  'systemd/system/user@.service.d/10-faster-shutdown.conf /usr/lib/systemd/system/user@.service.d/10-faster-shutdown.conf'
  # Containers resolve through the host: daemon.json points them at 172.17.0.1, 20-docker-dns.conf
  # has resolved listen there, and install/config/firewall.sh already opens port 53 on it.
  'docker/daemon.json                                 /etc/docker/daemon.json'
  # The system-wide option file, which GnuPG 2.3 and later read before the user's own.
  'gnupg/dirmngr.conf                                 /etc/gnupg/dirmngr.conf'
  # sudo reads only /etc/sudoers.d, and refuses a file there that is writable by anyone but root.
  'sudoers.d/oal-dns                                  /etc/sudoers.d/oal-dns            440'
  'sudoers.d/oal-passwd-tries                         /etc/sudoers.d/oal-passwd-tries   440'
)

# _etc_elsewhere: "<path under etc/>|<the native or vendored script that writes it>". Installed, but
# by the named script rather than by this package, because that script already owns the file and a
# second owner would be a pacman file conflict on every machine the script has run on.
_etc_elsewhere=(
  'sddm.conf.d/10-theme.conf|install/desktop/plasma.sh'
)

# _etc_exclude: "<path under etc/>|<why it is not shipped>". Kept in the tree because it is vendored
# (upstream/VENDORED-FILES.txt owns it), deliberately installed nowhere.
_etc_exclude=(
  'cups/cups-browsed.conf|cups-browsed is not installed: install/agentarchy-base.packages leaves it out and avahi does the discovery'
  'fastfetch/config.jsonc|fastfetch is in no package list, and the config calls the channel commands that do not ship (#47)'
  'limine-entry-tool.d/oal-defaults.conf|the bootloader belongs to whoever installed the base system; Agentarchy installs onto existing Arch and ships no Limine'
  'limine-entry-tool.d/oal-uki.conf|same as oal-defaults.conf: no Limine, no UKI builder'
  'mkinitcpio.conf.d/oal_hooks.conf|replaces HOOKS outright with encrypt, plymouth and btrfs-overlayfs, a hook from a package not installed here; the initramfs layout is the base install'"'"'s'
  'mkinitcpio.conf.d/thunderbolt_module.conf|part of the same initramfs layout as oal_hooks.conf, which is the base install'"'"'s to decide'
  'nsswitch.conf|owned by the filesystem package (a hard file conflict), and its hosts line names mdns_minimal from nss-mdns, which is not installed'
  'plymouth/plymouthd.conf|owned by the plymouth package; oal-plymouth-set and oal-refresh-plymouth set the theme with plymouth-set-default-theme, which writes this file'
  'security/faillock.conf|owned by the pam package; install/config/increase-lockout-limit.sh already sets deny=10 on the pam_faillock lines, which override this file'
  'sudoers.d/oal-asdcontrol|a passwordless root grant for asdcontrol, which no package list installs'
  'sudoers.d/oal-tzupdate|a passwordless grant for timedatectl set-timezone; oal-menu-timezone runs it without sudo and polkit asks, so nothing uses it'
  'sysctl.d/99-oal-sysctl.conf|tuned for swap on zram (swappiness=150, page-cluster=0) and zram-generator is not installed; on disk swap those settings hurt'
  'systemd/logind.conf.d/10-ignore-power-button.conf|upstream hands the power key to its own menu; on Plasma, PowerDevil takes the key in a session and the greeter should keep logind'"'"'s default'
  'tmpfiles.d/oal-zswap.conf|turns zswap off, which is only right in front of zram, and zram is not set up here'
)

# pacman keeps a locally modified copy of each of these and writes the package's as .pacnew. Every
# _etc_install destination under /etc has to be listed; test/unit/pkgbuild.bats checks.
backup=(
  'etc/profile.d/oal.sh'
  'etc/docker/daemon.json'
  'etc/gnupg/dirmngr.conf'
  'etc/sudoers.d/oal-dns'
  'etc/sudoers.d/oal-passwd-tries'
)

_src="${AGENTARCHY_SRC:-$startdir}"

pkgver() {
  cd "$_src"
  if git rev-parse --git-dir >/dev/null 2>&1; then
    git describe --long --tags 2>/dev/null | sed 's/^v//; s/\([^-]*-g\)/r\1/; s/-/./g' ||
      printf 'r%s.%s' "$(git rev-list --count HEAD)" "$(git rev-parse --short HEAD)"
  else
    # No git: a bootstrap-time checkout that arrived over rsync. pacman forbids '-' in pkgver.
    tr -d '[:space:]' < version | tr '-' '.'
  fi
}

prepare() {
  rm -rf -- "${srcdir:?}/$pkgname"
  mkdir -p "$srcdir/$pkgname"
  # Scratch that must never reach a package: git metadata, the VM harness's disk images, the sync
  # staging tree, the SDD ledger, and makepkg's own output if someone built in place before.
  tar -C "$_src" -cf - \
    --exclude=.git --exclude=.vm --exclude=.vm-cache --exclude=.sync \
    --exclude=.superpowers --exclude=pkg --exclude=src --exclude='*.pkg.tar.zst' \
    . | tar -C "$srcdir/$pkgname" -xf -
}

package() {
  cd "$srcdir/$pkgname"
  local share="$pkgdir/usr/share/$pkgname"

  install -d "$share"
  # etc/ is not in this list: each of its files is installed or excluded by name, below.
  for d in agent bin config default themes applications agents install migrations; do
    [[ -d $d ]] || continue
    cp -a "$d" "$share/"
  done

  install -Dm644 version "$share/version"
  # Shipped so an installed system can still tell vendored files from native ones.
  install -Dm644 upstream/VENDORED-FILES.txt "$share/upstream/VENDORED-FILES.txt"
  # etc/, file by file, from the lists at the top. profile.d/oal.sh is the one an installed system
  # cannot work without: it is what puts OAL_PATH into a login shell, and vendored commands read it
  # to find their own tree.
  local entry from to mode
  for entry in "${_etc_install[@]}"; do
    read -r from to mode <<<"$entry"
    install -Dm"${mode:-644}" "etc/$from" "$pkgdir$to"
  done
  # sudo ships /etc/sudoers.d as 0750; install -D made it 0755, and pacman would warn on every
  # install that the two packages disagree about the directory.
  [[ ! -d $pkgdir/etc/sudoers.d ]] || chmod 750 "$pkgdir/etc/sudoers.d"

  # config/ is ~/.config, seeded through /etc/skel -- which is upstream's whole delivery model for
  # per-user defaults: useradd -m copies it for a new user, and oal-reinstall-configs replays it over
  # an existing one with `cp -af /etc/skel/. ~/`. Agentarchy vendored the config trees and never
  # populated skel, so none of it reached a home directory: ghostty, kitty, alacritty and foot each
  # `include` a file the theme engine renders on every theme change, and those includes were in
  # configs nobody had.
  #
  # .bashrc is deliberately not here. /etc/skel/.bashrc belongs to the `bash` package and shipping
  # one is a hard file conflict; oal-bootstrap.sh appends the source line instead.
  install -d "$pkgdir/etc/skel/.config"
  cp -a config/. "$pkgdir/etc/skel/.config/"

  # Our own desktop entries go where a desktop environment actually looks. applications/ is copied
  # into /usr/share/agentarchy above, which is where the vendored web-app shortcuts belong -- they
  # name browsers and services this distribution does not install, and putting them in the launcher
  # would advertise applications that are not there. oal-menu.desktop is different: the dock pins it
  # by id, so a copy only under /usr/share/agentarchy is a launcher that draws a blank icon and does
  # nothing when clicked.
  install -Dm644 applications/oal-menu.desktop "$pkgdir/usr/share/applications/oal-menu.desktop"
  install -Dm644 applications/oal-ask.desktop "$pkgdir/usr/share/applications/oal-ask.desktop"
  # Hermes already has a dashboard. The OS's job is to put it one click away, not to build a second.
  install -Dm644 applications/hermes-dashboard.desktop "$pkgdir/usr/share/applications/hermes-dashboard.desktop"

  # User units go where systemd --user looks. default/systemd/user is copied into
  # /usr/share/agentarchy above, which systemd never reads, so oal-brain.service was shipped,
  # documented, and impossible to enable: `systemctl --user enable oal-brain.service` answered
  # "not-found". Installed here it stays disabled by default and becomes something a person can
  # actually turn on.
  if [[ -d default/systemd/user ]]; then
    install -d "$pkgdir/usr/lib/systemd/user"
    # .timer as well as .service. The glob was .service only, so the first timer added to this
    # directory would have shipped to /usr/share/agentarchy and been impossible to enable -- the
    # same failure this block exists to fix, one file extension later.
    install -m644 default/systemd/user/*.service "$pkgdir/usr/lib/systemd/user/"
    compgen -G 'default/systemd/user/*.timer' >/dev/null &&
      install -m644 default/systemd/user/*.timer "$pkgdir/usr/lib/systemd/user/"
  fi
  # What makes systemd-oomd act. install/config/enable-services.sh enables the daemon and
  # etc/systemd/oomd.conf.d/10-oal.conf sets its thresholds, but oomd only kills in a cgroup marked
  # as a candidate, and this drop-in is the mark: app.slice, where Plasma starts applications, and
  # not session.slice, where plasmashell and kwin run.
  install -Dm644 default/systemd/user/app.slice.d/10-oomd.conf \
    "$pkgdir/usr/lib/systemd/user/app.slice.d/10-oomd.conf"

  # The panel applet. Plasma reads applets from /usr/share/plasma/plasmoids by package id, so a copy
  # under /usr/share/agentarchy would be a widget the layouts name and Plasma cannot find -- the same
  # shape as the desktop entry that left the dock's first icon dead.
  install -d "$pkgdir/usr/share/plasma/plasmoids"
  for d in default/plasmoids/*/; do
    [[ -d $d ]] || continue
    cp -a "$d" "$pkgdir/usr/share/plasma/plasmoids/"
  done

  # The mark is drawn with stroke="currentColor" so it takes its colour from whatever embeds it. A
  # desktop icon has nothing to inherit from and resolves that to black, which is invisible on a
  # dark dock, so the packaged copy is pinned to the brand amber. Generated rather than committed
  # twice: default/branding/mark.svg stays the one source, and bin/oal-dev-make-branding stays the
  # one place its geometry lives.
  sed 's/currentColor/#f0a04b/g' default/branding/mark.svg |
    install -Dm644 /dev/stdin "$pkgdir/usr/share/icons/hicolor/scalable/apps/agentarchy.svg"

  install -Dm644 LICENSE "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
  install -Dm644 NOTICE "$pkgdir/usr/share/licenses/$pkgname/NOTICE"

  # oal-dev-* is repo tooling: it resolves the repo root by looking for upstream/PIN above itself,
  # which does not exist on an installed system. It is dropped from the package entirely, not just
  # left off PATH, so nobody finds it in /usr/share and wonders why it fails.
  rm -f "$share"/bin/oal-dev-*

  install -d "$pkgdir/usr/bin"
  local f name
  for f in "$share"/bin/*; do
    [[ -f $f ]] || continue
    name="${f##*/}"
    ln -sf "/usr/share/$pkgname/bin/$name" "$pkgdir/usr/bin/$name"
  done
}
