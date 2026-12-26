#!/usr/bin/env bash
# Repackage an already built Linux x64 tarball as a .deb. Nothing is compiled here.
# Usage: make-deb.sh <firefox-*-linux-x86_64.tar.xz> <version, e.g. v162.0.2> <output.deb>
#
# The package is named firefox-unofficial and shares no path with Mozilla's or
# the distribution's firefox package, so they can be installed side by side.
set -euo pipefail

tarball=$1
version=${2#v}
out=$3
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || { echo "bad version: $version"; exit 1; }

name=firefox-unofficial
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
chmod 755 "$work"
root="$work/root"
app="$root/opt/$name"
mkdir -p "$root/opt" "$root/DEBIAN" "$root/usr/bin" "$root/usr/share/applications"

tar -xf "$tarball" -C "$work"
[ -x "$work/firefox/firefox" ] || { echo "no firefox/firefox in $tarball"; exit 1; }
mv "$work/firefox" "$app"
# Mozilla's own .deb has this file too: it tells Firefox that a package manager installed it.
echo "This is a packaged app." > "$app/is-packaged-app"

for s in 16 32 48 64 128; do
  install -Dm644 "$app/browser/chrome/icons/default/default$s.png" \
    "$root/usr/share/icons/hicolor/${s}x$s/apps/$name.png"
done

# The remoting name is the window class: it ties windows to the .desktop file and
# keeps them apart from another installed Firefox.
cat > "$root/usr/bin/$name" <<SH
#!/bin/sh
export MOZ_APP_REMOTINGNAME=$name
exec /opt/$name/firefox "\$@"
SH

cat > "$root/usr/share/applications/$name.desktop" <<DESKTOP
[Desktop Entry]
Version=1.0
Type=Application
Name=Firefox (Unofficial)
GenericName=Web Browser
Comment=Browse the World Wide Web
Exec=/usr/bin/$name %u
Icon=$name
Terminal=false
StartupNotify=true
StartupWMClass=$name
Categories=Network;WebBrowser;
MimeType=text/html;application/xhtml+xml;x-scheme-handler/http;x-scheme-handler/https;
Actions=new-window;new-private-window;

[Desktop Action new-window]
Name=New Window
Exec=/usr/bin/$name --new-window %u

[Desktop Action new-private-window]
Name=New Private Window
Exec=/usr/bin/$name --private-window %u
DESKTOP

# Ubuntu 23.10+ blocks unprivileged user namespaces, which the Firefox sandbox uses, unless
# an AppArmor profile allows them. postinst installs this only where AppArmor can parse it.
cat > "$app/apparmor-profile" <<AA
abi <abi/4.0>,
include <tunables/global>

profile $name /opt/$name/firefox{,-bin} flags=(unconfined) {
  userns,
  include if exists <local/$name>
}
AA

cat > "$root/DEBIAN/postinst" <<'SH'
#!/bin/sh
set -e
name=firefox-unofficial
if [ "$1" = configure ]; then
  if [ -e /etc/apparmor.d/abi/4.0 ] && command -v apparmor_parser >/dev/null 2>&1 &&
     apparmor_parser -Q -K "/opt/$name/apparmor-profile" >/dev/null 2>&1; then
    cp "/opt/$name/apparmor-profile" "/etc/apparmor.d/$name"
    if [ -d /sys/kernel/security/apparmor ]; then
      apparmor_parser -r "/etc/apparmor.d/$name" || true
    fi
  fi
  update-alternatives --install /usr/bin/x-www-browser x-www-browser "/usr/bin/$name" 40
fi
SH

cat > "$root/DEBIAN/prerm" <<'SH'
#!/bin/sh
set -e
name=firefox-unofficial
if [ "$1" = remove ]; then
  update-alternatives --remove x-www-browser "/usr/bin/$name"
  if [ -e "/etc/apparmor.d/$name" ]; then
    if [ -d /sys/kernel/security/apparmor ]; then
      apparmor_parser -R "/etc/apparmor.d/$name" >/dev/null 2>&1 || true
    fi
    rm -f "/etc/apparmor.d/$name"
  fi
fi
SH

chmod -R u=rwX,go=rX "$root"
chmod 755 "$root/usr/bin/$name" "$root/DEBIAN/postinst" "$root/DEBIAN/prerm"

# Dependencies are written by hand: dpkg-shlibdeps on the runner would emit Ubuntu 24.04-only
# "t64" names. Those packages still provide the old names, so the old names work everywhere.
# NSS, NSPR and SQLite come with the build.
cat > "$root/DEBIAN/control" <<CTRL
Package: $name
Version: $version
Architecture: amd64
Maintainer: AcideFluorhydrique <139669368+AcideFluorhydrique@users.noreply.github.com>
Installed-Size: $(du -sk --exclude=DEBIAN "$root" | cut -f1)
Section: web
Priority: optional
Homepage: https://github.com/AcideFluorhydrique/firefox
Provides: www-browser
Depends: libasound2, libatk1.0-0, libc6 (>= 2.31), libcairo-gobject2, libcairo2, libdbus-1-3, libfontconfig1, libfreetype6, libgcc-s1, libgdk-pixbuf-2.0-0, libglib2.0-0, libgtk-3-0, libpango-1.0-0, libpangocairo-1.0-0, libstdc++6 (>= 11), libx11-6, libx11-xcb1, libxcb-shm0, libxcb1, libxcomposite1, libxcursor1, libxdamage1, libxext6, libxfixes3, libxi6, libxrandr2, libxrender1
Recommends: ca-certificates, xdg-utils
Description: Unofficial build of the Firefox web browser
 Built from unmodified mozilla-firefox/firefox source. Not made, signed or
 supported by Mozilla. There is no automatic update: install newer packages
 by hand.
CTRL

mkdir -p "$(dirname "$out")"
dpkg-deb --root-owner-group -Zxz -z6 --build "$root" "$out"
dpkg-deb -I "$out"
ls -lh "$out"
