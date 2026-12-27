#!/usr/bin/env bash
#
# mint-kde-iso.sh - KDE Plasma-s Linux Mint telepítő készítése a hivatalos Mint ISO-ból
#
#   sudo bash mint-kde-iso.sh                      letölti a Mint 27-et, és elkészíti a KDE-s ISO-t
#   sudo bash mint-kde-iso.sh mint.iso [ki.iso]    egy már letöltött ISO-ból dolgozik
#   sudo bash mint-kde-iso.sh --installed          a már telepített, éppen futó Mintet alakítja át
#
# Marad:   Szoftverkezelő, Frissítéskezelő, Szoftverforrások, Illesztőprogram-kezelő,
#          Timeshift és a többi Mint-eszköz, valamint a Mint saját csomagtárolói.
# Kikerül: Cinnamon, Nemo, LightDM, a Mint GTK-témái és ikoncsomagjai, a naptár, és azok
#          a GNOME/XApp programok, amelyeknek van KDE-s megfelelőjük.
#
# Kell hozzá: x86-64-es Linux vagy WSL2, internet, kb. 25 GB szabad hely.
# A munkakönyvtár helye:  WORKDIR=/nagy/lemez sudo -E bash mint-kde-iso.sh

set -Eeuo pipefail

MIRROR="${MIRROR:-https://mirrors.edge.kernel.org/linuxmint/stable/27}"
ISO_NAME="linuxmint-27-cinnamon-64bit.iso"

# 1: a panelen a klasszikus, füles Kickoff Tabs menü legyen az alapértelmezett.
# 0: a Plasma saját menüje marad; a klasszikus akkor is ott lesz a menü "Alternatívák" listájában.
KICKOFF_TABS=1

# Ez a név jelenik meg a "Linux Mint 27" után a rendszerbetöltőben, az üdvözlőben és a rendszerinfóban.
EDITION="KDE Plasma Edition"

# ------------------------------------------------------------------ szerkeszthető listák

# E nélkül nincs működő asztal: ha valamelyik hiányzik a tárolóból, a szkript leáll.
KDE_REQUIRED="plasma-desktop plasma-workspace plasma-session-wayland kwin-wayland xwayland plasma-session-x11 kwin-x11
  sddm sddm-theme-breeze systemsettings plasma-nm plasma-pa powerdevil kscreen
  polkit-kde-agent-1 xdg-desktop-portal-kde xdg-desktop-portal-gtk
  kde-config-gtk-style breeze-gtk-theme breeze-cursor-theme dolphin konsole
  dbus-user-session fonts-noto-core fonts-hack gir1.2-dbusmenu-gtk3-0.4"

# Ezek közül csak az kerül be, ami elérhető.
KDE_OPTIONAL="kde-config-sddm kde-config-screenlocker kinfocenter bluedevil plasma-systemmonitor
  plasma-thunderbolt plasma-disks print-manager plasma-browser-integration kwalletmanager
  libpam-kwallet5 kio-extras kdeconnect ksshaskpass plasma-keyboard iio-sensor-proxy
  power-profiles-daemon breeze-wallpaper kf6-breeze-icon-theme qt6-wayland qt6-svg-plugins
  qt6-image-formats-plugins kimageformat6-plugins sonnet6-plugins xsettingsd kdialog
  dolphin-plugins ffmpegthumbs kdegraphics-thumbnailers kde-spectacle kate ark okular gwenview
  kcalc kcharselect partitionmanager filelight skanpage haruna elisa
  mint-backgrounds-wallpapers plasma-workspace-wallpapers"

# Amit eltávolítunk (csak azt, ami tényleg fel van telepítve).
PURGE="cinnamon cinnamon-* gir1.2-cinnamondesktop-* muffin muffin-* nemo nemo-* folder-color-switcher
  lightdm lightdm-* slick-greeter mint-meta-cinnamon mint-meta-mate mint-meta-xfce
  mint-themes mint-themes-* mint-x-icons mint-y-icons mint-l-icons mint-l-theme mint-cursor-themes
  bibata-cursor-theme dmz-cursor-theme papirus-icon-theme greybird-gtk-theme arc-theme materia-gtk-theme
  gnome-themes-extra gtk2-engines-* adwaita-qt adwaita-qt6 qt5ct qt6ct qt5-gtk-platformtheme qt5-gtk2-platformtheme
  clockenstein* gnome-calendar gnome-clocks
  velocitty* gnome-terminal gnome-terminal-data superlight* gnome-system-monitor baobab unfold* file-roller
  gnome-screenshot gnome-calculator gnome-font-viewer gucharmap gnome-power-manager
  xed xed-* xviewer xviewer-* xreader xreader-* xepub* pix pix-* celluloid rhythmbox rhythmbox-*
  simple-scan seahorse onboard onboard-* redshift redshift-gtk blueman network-manager-gnome
  gnome-online-accounts-gtk gnome-keyring policykit-1-gnome mate-polkit mate-polkit-* xdg-desktop-portal-xapp
  libreoffice-gtk3 libreoffice-gnome"

# Ezekhez semmi esetre sem nyúlunk: ha egy eltávolítás magával rántaná valamelyiket, az elmarad.
KEEP="mintupdate mintinstall mintsources mintdrivers mintreport mintbackup mintstick mintlocale
  mintwelcome mintsystem mintsysadm mint-common mint-mirrors mint-info mint-info-cinnamon mint-translations
  mint-upgrade-info mint-meta-codecs captain aptkit app-install-data timeshift webapp-manager warpinator
  hypnotix bulky sticky fingwit firefox thunderbird libreoffice-core flatpak ubuntu-system-adjustments
  linuxmint-keyring live-installer casper network-manager cups bluez pipewire wireplumber plymouth
  grub-pc grub2-common gparted gnome-disk-utility gufw transmission-gtk"

# ------------------------------------------------------------------ segédek

say()  { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[HIBA]\033[0m %s\n' "$*" >&2; exit 1; }

# ================================================================== 1. rész: átalakítás
# Ez fut a kicsomagolt rendszerben (chroot), illetve --installed esetén a gépen.

installed() { dpkg-query -W -f='${db:Status-Abbrev}\n' "$1" 2>/dev/null | grep -q '^[ih]i'; }
available() { [ -n "$(apt-cache madison "$1" 2>/dev/null)" ]; }
would_remove() { LC_ALL=C apt-get -s "$@" | awk '$1=="Remv"||$1=="Purg"{sub(/:.*/,"",$2); print $2}' | sort -u; }
in_keep() { grep -Fxf <(printf '%s\n' "${keep[@]}") || true; }

# A Mint hátterei a Plasma háttérválasztójában. A Plasma 6 csak a metadata.json-nal ellátott
# mappákat ismeri fel, a Mint csomagjaiban viszont a régi, metadata.desktop fájl van.
add_wallpapers() {
    python3 - "$1" <<'EOF'
import configparser, glob, json, os, shutil, sys
import xml.etree.ElementTree as ET
import gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf

out, count = sys.argv[1], 0

def metadata(folder, ident, name, author, license):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "metadata.json"), "w") as f:
        json.dump({"KPlugin": {"Authors": [{"Name": author}], "Id": ident, "License": license, "Name": name}}, f, indent=4)

# 1. mint-backgrounds-wallpapers: a képek a helyükön vannak, csak a leíró hiányzik.
for path in sorted(glob.glob("/usr/share/wallpapers/*/metadata.desktop")):
    folder = os.path.dirname(path)
    if os.path.exists(os.path.join(folder, "metadata.json")) or not os.path.isdir(folder + "/contents/images"):
        continue
    entry = configparser.RawConfigParser(strict=False)
    entry.optionxform = str
    entry.read(path)
    entry = dict(entry["Desktop Entry"]) if entry.has_section("Desktop Entry") else {}
    base = os.path.basename(folder)
    name = entry.get("Name", base)
    metadata(os.path.join(out, base), base, name[:-11] if name.endswith(" Wallpapers") else name,
             entry.get("X-KDE-PluginInfo-Author", "Linux Mint"), entry.get("X-KDE-PluginInfo-License", ""))
    count += 1

# 2. mint-artwork: az emblémás hátterek. A csomag a témákkal együtt törlődik, ezért másolat kell.
artists = {}
for xml in glob.glob("/usr/share/cinnamon-background-properties/linuxmint.xml"):
    for w in ET.parse(xml).getroot():
        artists[os.path.basename(w.findtext("filename", ""))] = w.findtext("artist", "Linux Mint")
for path in sorted(glob.glob("/usr/share/backgrounds/linuxmint/*")):
    name, ext = os.path.splitext(os.path.basename(path))
    if os.path.islink(path) or ext not in (".jpg", ".png"):
        continue
    _, width, height = GdkPixbuf.Pixbuf.get_file_info(path)
    folder = os.path.join(out, "mint-" + name)
    os.makedirs(folder + "/contents/images", exist_ok=True)
    shutil.copyfile(path, "%s/contents/images/%dx%d%s" % (folder, width, height, ext))
    words = [w for w in name.split("_") if w not in ("sele", "bookwood", "edesigner", "ktee")]
    title = " ".join(w.capitalize() for w in words).replace("Linuxmint", "Leaf")
    artist = artists.get(name + ext, "Linux Mint")
    metadata(folder, "mint-" + name, "Mint %s (%s)" % (title, artist), artist, "")
    count += 1
print("Hátterek a Plasma választójában: %d" % count)
EOF
}

build_metapackage() {
    # Egyetlen kis csomag fogja össze a KDE-t és a beállításokat. Emiatt az apt később sem
    # tekinti fölöslegesnek a Plasmát (a Mint telepítője a végén autoremove-ot futtat).
    local dir=$1 depends=$2
    mkdir -p "$dir/DEBIAN" "$dir/usr/lib/mint-kde" "$dir/usr/lib/sddm/sddm.conf.d" \
        "$dir/usr/share/glib-2.0/schemas" "$dir/usr/lib/systemd/system/sddm.service.d" \
        "$dir/usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates"

    cat > "$dir/DEBIAN/control" <<EOF
Package: mint-kde-desktop
Version: 1.1
Architecture: all
Maintainer: local <root@localhost>
Section: metapackages
Priority: optional
Depends: $depends
Conflicts: desktop-base
Description: KDE Plasma desktop for Linux Mint (local build)
 Pulls in KDE Plasma and the glue that makes the Mint tools work in it.
EOF

    printf '[Theme]\nCurrent=breeze\nCursorTheme=breeze_cursors\n' > "$dir/usr/lib/sddm/sddm.conf.d/10-mint-kde.conf"

    cat > "$dir/usr/share/glib-2.0/schemas/zz_mint-kde.gschema.override" <<'EOF'
[org.gnome.desktop.interface]
gtk-theme='Breeze'
icon-theme='breeze'
cursor-theme='breeze_cursors'
EOF

    # A Frissítéskezelő és a Rendszerjelentések X11-es (XWayland) programként fut: így tud a tálcáról
    # előtérbe jönni, és ha a lenti modul nem töltődne be, az eredeti ikonja is csak így látszik.
    local app
    for app in mintupdate mintreport; do
        mkdir -p "$dir/usr/lib/systemd/user/app-$app@autostart.service.d"
        printf '[Service]\nEnvironment=GDK_BACKEND=x11\n' \
            > "$dir/usr/lib/systemd/user/app-$app@autostart.service.d/mint-kde.conf"
    done

    # A két program tálcaikonját a Plasma rajzolja ki, a panelhez illő színnel és menüvel.
    mkdir -p "$dir/usr/lib/python3/dist-packages"
    cat > "$dir/usr/lib/python3/dist-packages/mint-kde-tray.pth" <<'EOF'
import sys; any(a.endswith(("/mintUpdate.py", "/mintreport/tray.py", "/mintreport/app.py")) for a in getattr(sys, "orig_argv", [])[:3]) and __import__("mint_kde_tray")
EOF
    cat > "$dir/usr/lib/python3/dist-packages/mint_kde_tray.py" <<'EOF'
"""Plasma-stílusú tálcaikon a Mint Frissítéskezelőjének és Rendszerjelentéseinek.

Ezek a programok az XApp tálcaikonját használják. Plasma alatt ez csak egy X11-es, kész képként
átadott ikon lenne, amely nem követi a panel színét. Ez a modul ugyanazt a felületet adja nekik, de az
ikont a szabványos StatusNotifierItem protokollon, név szerint adja át, így a Plasma rajzolja ki a
saját (Breeze) ikonját, a panelhez illő színnel, saját menüvel.

A mint-kde-tray.pth tölti be, csak a két program folyamataiban. Ha bármi hiányzik, a program az
eredeti ikonjával működik tovább. A Mint fájljait nem módosítja.
"""
import os
import sys


def _install():
    import gi
    for name, version in (("Gtk", "3.0"), ("Gdk", "3.0"), ("XApp", "1.0"),
                          ("Dbusmenu", "0.4"), ("DbusmenuGtk3", "0.4")):
        gi.require_version(name, version)
    from gi.repository import Dbusmenu, DbusmenuGtk3, Gdk, Gio, GLib, GObject, Gtk, XApp

    icons = {
        "mintupdate-up-to-date-symbolic": "update-none-symbolic",
        "mintupdate-updates-available-symbolic": "update-low-symbolic",
        "mintupdate-checking-symbolic": "update-busy-symbolic",
        "mintupdate-installing-symbolic": "update-busy-symbolic",
        "mintupdate-error-symbolic": "update-high-symbolic",
        "mintupdate-warning-symbolic": "system-reboot-symbolic",
        "mintreport-symbolic": "help-about-symbolic",
        "xsi-run-symbolic": "process-working-symbolic",
        "xsi-view-refresh-symbolic": "view-refresh",
        "xsi-dialog-information-symbolic": "help-about",
        "xsi-toolbox-symbolic": "configure",
        "xsi-exit-symbolic": "application-exit",
    }

    interface = Gio.DBusNodeInfo.new_for_xml("""
    <node><interface name="org.kde.StatusNotifierItem">
      <property name="Category" type="s" access="read"/>
      <property name="Id" type="s" access="read"/>
      <property name="Title" type="s" access="read"/>
      <property name="Status" type="s" access="read"/>
      <property name="WindowId" type="i" access="read"/>
      <property name="IconName" type="s" access="read"/>
      <property name="IconThemePath" type="s" access="read"/>
      <property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
      <property name="ItemIsMenu" type="b" access="read"/>
      <property name="Menu" type="o" access="read"/>
      <method name="ProvideXdgActivationToken"><arg type="s" direction="in"/></method>
      <method name="ContextMenu"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
      <method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
      <method name="SecondaryActivate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
      <method name="Scroll"><arg type="i" direction="in"/><arg type="s" direction="in"/></method>
      <signal name="NewTitle"/>
      <signal name="NewIcon"/>
      <signal name="NewToolTip"/>
      <signal name="NewStatus"><arg type="s"/></signal>
    </interface></node>""").interfaces[0]

    clock = []

    def event_time():
        # Friss X11-időbélyeg nélkül a KWin nem hozná előtérbe a megnyitott ablakot.
        try:
            gi.require_version("GdkX11", "3.0")
            from gi.repository import GdkX11
            if not isinstance(Gdk.Display.get_default(), GdkX11.X11Display):
                return 0
            if not clock:
                # A lekérdezés csak olyan ablakkal tér vissza, amely figyeli a tulajdonságait.
                window = Gtk.Window(type=Gtk.WindowType.POPUP)
                window.add_events(Gdk.EventMask.PROPERTY_CHANGE_MASK)
                window.realize()
                clock.append(window)
            return GdkX11.x11_get_server_time(clock[0].get_window())
        except Exception:
            return 0

    class StatusIcon(GObject.Object):
        __gsignals__ = {
            "activate": (GObject.SignalFlags.RUN_LAST, None, (GObject.TYPE_UINT, GObject.TYPE_UINT)),
            "button-press-event": (GObject.SignalFlags.RUN_LAST, None, (int, int, GObject.TYPE_UINT, GObject.TYPE_UINT, int)),
            "button-release-event": (GObject.SignalFlags.RUN_LAST, None, (int, int, GObject.TYPE_UINT, GObject.TYPE_UINT, int)),
            "scroll-event": (GObject.SignalFlags.RUN_LAST, None, (int, int, GObject.TYPE_UINT)),
        }
        count = 0

        def __init__(self, name=None):
            super().__init__()
            StatusIcon.count += 1
            self._number = StatusIcon.count
            self._name = name or os.path.basename(sys.argv[0])
            self._icon = ""
            self._tooltip = ("", "")
            self._visible = True
            self._menu = self._server = None
            self._bus = self._owner = None
            self._watcher = False
            self._registered = False
            # Az objektum útvonala kötött, ezért ikononként külön kapcsolat kell. A menüt viszont a
            # Dbusmenu csak a közös kapcsolaton tudja közzétenni: az első ikon ezt kapja. (Egyedül a
            # Rendszerjelentéseknek van második ikonja, annak nincs menüje.)
            if self._number == 1:
                self._bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            else:
                address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
                self._bus = Gio.DBusConnection.new_for_address_sync(
                    address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
                    | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
                self._bus.set_exit_on_close(False)
            self._bus.register_object("/StatusNotifierItem", interface, self._call, self._get, None)
            Gio.bus_watch_name_on_connection(
                self._bus, "org.kde.StatusNotifierWatcher", Gio.BusNameWatcherFlags.NONE,
                lambda *_: self._set_watcher(True), lambda *_: self._set_watcher(False))

        # --- a XApp.StatusIcon felülete

        @staticmethod
        def any_monitors():
            return True

        def set_name(self, name):
            self._name = name

        def set_icon_name(self, icon):
            self._icon = icons.get(icon, icon) or ""
            self._emit("NewIcon")
            self._update()

        def set_tooltip_text(self, text):
            title, _, rest = (text or "").replace("<b>", "").replace("</b>", "").partition("\n")
            self._tooltip = (title, rest.strip())
            self._emit("NewToolTip")
            self._emit("NewTitle")

        def set_label(self, _label):
            pass

        def set_metadata(self, _metadata):
            pass

        def get_visible(self):
            return self._visible

        def set_visible(self, visible):
            self._visible = bool(visible)
            self._update()

        def get_icon_size(self):
            return 22

        def set_primary_menu(self, _menu):
            pass

        def get_secondary_menu(self):
            return self._menu

        def set_secondary_menu(self, menu):
            self._menu = menu
            if self._number != 1:
                return
            root = DbusmenuGtk3.gtk_parse_menu_structure(menu)
            self._breeze_icons(root)
            if self._server is None:
                self._server = Dbusmenu.Server.new("/MenuBar")
            self._server.set_root(root)

        # --- D-Bus

        def _breeze_icons(self, item):
            for child in item.get_children():
                name = child.property_get("icon-name")
                if name in icons:
                    child.property_set("icon-name", icons[name])
                self._breeze_icons(child)

        def _set_watcher(self, present):
            self._watcher = present
            self._registered = False
            self._update()

        def _update(self):
            # Rejtett ikonnál a kapcsolat neve szűnik meg: a "Passive" állapot csak a lenyitható
            # részbe tenné az ikont, az eredeti viselkedés viszont az, hogy nem látszik.
            show = self._visible and bool(self._icon)
            if show and self._watcher and not self._registered:
                self._registered = True
                self._bus.call(
                    "org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher",
                    "org.kde.StatusNotifierWatcher", "RegisterStatusNotifierItem",
                    GLib.Variant("(s)", (self._bus_name(),)), None, Gio.DBusCallFlags.NONE, -1, None,
                    self._on_registered)
            elif not show and self._registered:
                self._registered = False
                self._release()

        def _on_registered(self, bus, result):
            # A figyelő neve egy pillanattal előbb jelenik meg, mint maga a szolgáltatás.
            try:
                bus.call_finish(result)
            except GLib.Error:
                self._registered = False
                GLib.timeout_add_seconds(2, lambda: self._update() or GLib.SOURCE_REMOVE)

        def _bus_name(self):
            name = "org.kde.StatusNotifierItem-%d-%d" % (os.getpid(), self._number)
            if self._owner is None:
                self._bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                    "RequestName", GLib.Variant("(su)", (name, 4)), None,
                                    Gio.DBusCallFlags.NONE, 2000, None)
                self._owner = name
            return name

        def _release(self):
            if self._owner:
                self._bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                    "ReleaseName", GLib.Variant("(s)", (self._owner,)), None,
                                    Gio.DBusCallFlags.NONE, 2000, None)
                self._owner = None

        def _emit(self, signal, *values):
            if self._registered:
                self._bus.emit_signal(None, "/StatusNotifierItem", "org.kde.StatusNotifierItem", signal,
                                      GLib.Variant("(%s)" % ("s" * len(values)), values) if values else None)

        def _get(self, _bus, _sender, _path, _interface, prop):
            title = self._tooltip[0] or self._name
            return {
                "Category": lambda: GLib.Variant("s", "SystemServices"),
                "Id": lambda: GLib.Variant("s", self._name),
                "Title": lambda: GLib.Variant("s", title),
                "Status": lambda: GLib.Variant("s", "Active"),
                "WindowId": lambda: GLib.Variant("i", 0),
                "IconName": lambda: GLib.Variant("s", self._icon),
                "IconThemePath": lambda: GLib.Variant("s", ""),
                "ToolTip": lambda: GLib.Variant("(sa(iiay)ss)", ("", [], title, self._tooltip[1])),
                "ItemIsMenu": lambda: GLib.Variant("b", False),
                "Menu": lambda: GLib.Variant("o", "/MenuBar" if self._server else "/NO_DBUSMENU"),
            }[prop]()

        def _call(self, _bus, _sender, _path, _interface, method, args, invocation):
            invocation.return_value(None)
            button = {"Activate": 1, "SecondaryActivate": 2}.get(method)
            if button:
                x, y = args.unpack()
                time = event_time()
                self.emit("button-press-event", x, y, button, time, 0)
                self.emit("button-release-event", x, y, button, time, 0)
                self.emit("activate", button, time)

    XApp.StatusIcon = StatusIcon


if "KDE" in os.environ.get("XDG_CURRENT_DESKTOP", "").split(":"):
    try:
        _install()
    except Exception as error:
        print("mint-kde: marad az eredeti tálcaikon: %s" % error, file=sys.stderr)
EOF

    # A kiadás neve. A Mint saját igazítóprogramja (mintsystem) futtatja minden indításkor és a
    # rendszernév fájljainak frissülésekor, ezért csomagfrissítés után is megmarad.
    mkdir -p "$dir/usr/share/linuxmint/adjustments"
    cat > "$dir/usr/share/linuxmint/adjustments/90-mint-kde-edition.execute" <<EOF
#!/bin/sh
edition="$EDITION"
EOF
    cat >> "$dir/usr/share/linuxmint/adjustments/90-mint-kde-edition.execute" <<'EOF'
src=/etc/linuxmint/info.cinnamon
[ -s "$src" ] || exit 0
# Csak akkor ír, ha tényleg változik valami.
update() { if ! cmp -s "$1" "$2"; then cat "$1" > "$2"; chmod 644 "$2"; fi; }
tmp=$(mktemp) || exit 0
trap 'rm -f "$tmp"' EXIT
sed -e "s/^EDITION=.*/EDITION=\"$edition\"/" -e "s/^\(GRUB_TITLE=.*\) Cinnamon\(.*\)/\1 $edition\2/" "$src" > "$tmp"
update "$tmp" /etc/linuxmint/info
os=/usr/lib/os-release
sed -e "s/^PRETTY_NAME=\"\(Linux Mint [0-9.]*\)\"/PRETTY_NAME=\"\1 $edition\"/" \
    -e 's/^LOGO=.*/LOGO=linuxmint-logo-ring/' -e '/^VARIANT=/d' "$os" > "$tmp"
echo "VARIANT=\"$edition\"" >> "$tmp"
update "$tmp" "$os"
sed "s/^DISTRIB_DESCRIPTION=\"\(Linux Mint [0-9.]*\)\"/DISTRIB_DESCRIPTION=\"\1 $edition\"/" /etc/lsb-release > "$tmp"
update "$tmp" /etc/lsb-release
for f in /etc/issue /etc/issue.net; do
    [ -f "$f" ] || continue
    sed "/$edition/!s/^\(Linux Mint [0-9.]*\)/\1 $edition/" "$f" > "$tmp"
    update "$tmp" "$f"
done
# A Rendszerinformációk (KInfoCenter) névjegye
printf '[General]\nLogoPath=/usr/share/icons/hicolor/scalable/places/linuxmint-logo-ring.svg\nWebsite=https://www.linuxmint.com\nVariant=%s\n' "$edition" > "$tmp"
update "$tmp" /etc/xdg/kcm-about-distrorc
exit 0
EOF
    chmod 755 "$dir/usr/share/linuxmint/adjustments/90-mint-kde-edition.execute"
    cat > "$dir/DEBIAN/preinst" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = install ] || [ "$1" = upgrade ]; then
    dpkg-divert --package mint-kde-desktop --add --rename --divert /etc/linuxmint/info.cinnamon /etc/linuxmint/info
fi
EOF
    cat > "$dir/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = configure ]; then
    touch /etc/linuxmint/info /etc/xdg/kcm-about-distrorc
    /usr/share/linuxmint/adjustments/90-mint-kde-edition.execute
    # A mint-artwork törlése az indítóképet is kiveszi a választékból, pedig a fájljai megmaradnak.
    splash=/usr/share/plymouth/themes/mint-logo/mint-logo.plymouth
    if [ -e "$splash" ] && ! update-alternatives --query default.plymouth 2>/dev/null | grep -qx "Value: $splash"; then
        update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth "$splash" 200
        update-alternatives --set default.plymouth "$splash"
        if [ -n "$2" ]; then update-initramfs -u || true; fi
    fi
    # Már telepített rendszeren az indítómenü felirata is frissüljön.
    if [ -n "$2" ] && [ -s /boot/grub/grub.cfg ]; then update-grub || true; fi
fi
EOF
    cat > "$dir/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = remove ]; then
    rm -f /etc/linuxmint/info
    dpkg-divert --package mint-kde-desktop --remove --rename /etc/linuxmint/info
fi
EOF
    chmod 755 "$dir/DEBIAN/preinst" "$dir/DEBIAN/postinst" "$dir/DEBIAN/postrm"

    # A Mint telepítője csak a LightDM-hez tudja beírni az automatikus bejelentkezést.
    # Az első induláskor ez viszi át az SDDM beállításai közé.
    # Live módban pedig kikapcsolja a képernyőzárat és az altatást, hogy telepítés közben ne zavarjon.
    printf '[Service]\nExecStartPre=-/usr/lib/mint-kde/session-setup\n' \
        > "$dir/usr/lib/systemd/system/sddm.service.d/mint-kde.conf"
    cat > "$dir/usr/lib/mint-kde/session-setup" <<'EOF'
#!/bin/sh
if grep -qw 'boot=casper' /proc/cmdline; then
    printf '[Daemon]\nAutolock=false\nLockOnResume=false\n' > /etc/xdg/kscreenlockerrc
    printf '[AC][SuspendAndShutdown]\nAutoSuspendAction=0\n\n[AC][Display]\nTurnOffDisplayWhenIdle=false\n\n[Battery][SuspendAndShutdown]\nAutoSuspendAction=0\n' > /etc/xdg/powerdevilrc
    printf '[Basic Settings]\nIndexing-Enabled=false\n' > /etc/xdg/baloofilerc
    printf '[Wallet]\nEnabled=false\n' > /etc/xdg/kwalletrc
    # A telepítő setxkbmap-pel vált billentyűzetet, ami csak X11 alatt hat. Waylanden más kiosztással
    # íródna be a jelszó, mint amit a telepített rendszer használ.
    if [ -e /usr/share/xsessions/plasmax11.desktop ] && [ -f /etc/sddm.conf ]; then
        sed -i 's/^Session=.*/Session=plasmax11.desktop/' /etc/sddm.conf
    fi
    exit 0
fi
# Első belépéskor a Wayland-munkamenet legyen kiválasztva.
if [ ! -e /var/lib/sddm/state.conf ] && [ -d /var/lib/sddm ]; then
    printf '[Last]\nSession=/usr/share/wayland-sessions/plasma.desktop\n' > /var/lib/sddm/state.conf
    chown sddm:sddm /var/lib/sddm/state.conf
fi
src=/etc/lightdm/lightdm.conf
dst=/etc/sddm.conf.d/kde_settings.conf
[ -f "$src" ] && [ ! -e /usr/sbin/lightdm ] || exit 0
user=$(sed -n 's/^autologin-user[[:space:]]*=[[:space:]]*//p' "$src" | head -n1)
if [ -n "$user" ] && id "$user" >/dev/null 2>&1 && [ ! -e "$dst" ]; then
    mkdir -p /etc/sddm.conf.d
    printf '[Autologin]\nUser=%s\nSession=plasma\n' "$user" > "$dst"
fi
rm -f "$src"
rmdir /etc/lightdm 2>/dev/null
exit 0
EOF
    chmod 755 "$dir/usr/lib/mint-kde/session-setup"

    # A Discover helyére a Mint Szoftverkezelője kerül a tálcán (felhasználónként egyszer fut le).
    cat > "$dir/usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/mint-kde-launchers.js" <<'EOF'
panels().forEach(function (panel) {
    panel.widgets("org.kde.plasma.icontasks").forEach(function (tasks) {
        tasks.currentConfigGroup = ["General"];
        tasks.writeConfig("launchers", [
            "applications:systemsettings.desktop",
            "applications:mintinstall-kde.desktop",
            "preferred://filemanager",
            "preferred://browser"
        ]);
        tasks.reloadConfig();
    });
});
EOF
    # A Mint-programok (üdvözlő, rendszerinfó) emblémája a mint-artwork csomagban van, ami a témákkal
    # együtt törlődik. Más mappába kerül, mint az eredeti, így nem ütközik vele.
    local icon icons="$dir/usr/share/icons/hicolor/scalable/places"
    mkdir -p "$icons"
    for icon in /usr/share/icons/hicolor/scalable/apps/linuxmint-logo*.svg; do
        if [ -e "$icon" ]; then cp -L "$icon" "$icons/"; fi
    done
    if [ ! -e "$icons/linuxmint-logo-ring-symbolic.svg" ]; then warn "Nem találom a Mint emblémáját."; fi
    chmod -R u=rwX,go=rX "$dir/usr/share/icons"
    add_wallpapers "$dir/usr/share/wallpapers"

    # A Kickoff Tabs widget a szkript végén, a jelölősor után van becsomagolva.
    local applet="$dir/usr/share/plasma/plasmoids/studio.hassel.kickofftabs"
    mkdir -p "$applet"
    sed '1,/^__KICKOFF_TABS__$/d' "$(readlink -f "$0")" | base64 -d | tar -xJ --no-same-owner -C "$applet"
    [ -f "$applet/metadata.json" ] || die "Hiányos a szkript: nincs benne a Kickoff widget. Töltsd le újra."
    find "$dir" -type d -exec chmod 755 {} +
}

# A Mint telepítője a másolás után egyetlen apt-paranccsal törli a "live" csomagokat. Ami közülük a
# KDE-nek kell (pl. a partíciókezelőnek az fdisk), azt ki kell venni a listából: különben az apt
# i386-os pótlékot telepítene, vagy a KDE egy részét is törölné.
filter_live_packages() {
    local file=$1 p list=() ok=() protect out bad
    while read -r p; do if installed "$p"; then list+=("$p"); fi; done < <(tr -s ' \t' '\n\n' < "$file" | sort -u)
    protect=$(printf '%s\n' "${keep[@]}" $KDE_REQUIRED | sort -u | comm -23 - <(printf '%s\n' "${list[@]%%:*}" | sort -u))
    harmful() {
        out=$(LC_ALL=C apt-get -s remove --purge "$@") || return 0
        if grep -q '^Inst ' <<< "$out"; then return 0; fi
        bad=$(awk '$1=="Remv"||$1=="Purg"{sub(/:.*/,"",$2); print $2}' <<< "$out" | grep -Fxf <(echo "$protect") || true)
        [ -n "$bad" ]
    }
    if harmful "${list[@]}"; then
        for p in "${list[@]}"; do
            if harmful "$p"; then warn "a telepítő nem törli, mert szükséges: $p"; else ok+=("$p"); fi
        done
        list=("${ok[@]}")
        if harmful "${list[@]}"; then die "A live csomagok listája a KDE-t is érintené, leálltam."; fi
    fi
    printf '%s\n' "${list[@]}" > "$file"
    echo "A telepítő ${#list[@]} live csomagot fog törölni."
}

# A megadott csomaglistából azok, amelyek a PURGE listára illenek.
purge_candidates() {
    local glob p
    set -f
    for glob in $PURGE; do
        # Telepített rendszeren a programok (böngésző, levelező) ebben tarthatják a mentett jelszavakat.
        if [ "${MODE:-iso}" = installed ] && [ "$glob" = gnome-keyring ]; then continue; fi
        while read -r p; do
            # shellcheck disable=SC2053
            if [[ $p == $glob ]]; then echo "$p"; fi
        done <<< "$1"
    done | sort -u
    set +f
}

convert_system() {
    export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
    local APT=(apt-get -y -q -o Dpkg::Options::=--force-confold)
    local p tmp
    [ -e /etc/linuxmint/info ] || die "Ez nem Linux Mint rendszer (nincs /etc/linuxmint/info)."

    say "Csomaglisták frissítése"
    apt-get update -q -o APT::Update::Error-Mode=any || die "Az apt update nem sikerült. Van internet?"

    # --- KDE telepítése
    local want=() missing=()
    for p in $KDE_REQUIRED; do if available "$p"; then want+=("$p"); else missing+=("$p"); fi; done
    [ ${#missing[@]} -eq 0 ] || die "Hiányzó csomagok a tárolóban: ${missing[*]}"
    for p in $KDE_OPTIONAL; do if available "$p"; then want+=("$p"); else warn "nem elérhető, kihagyva: $p"; fi; done

    say "KDE Plasma telepítése (${#want[@]} fő csomag és függőségeik)"
    tmp=$(mktemp -d)
    chmod 755 "$tmp"
    local depends; depends=$(printf '%s, ' "${want[@]}")
    build_metapackage "$tmp/pkg" "${depends%, }"
    dpkg-deb --root-owner-group -b "$tmp/pkg" "$tmp/mint-kde-desktop.deb" >/dev/null
    for p in sddm lightdm; do echo "$p shared/default-x-display-manager select sddm" | debconf-set-selections; done
    # Az ajánlott csomagok behoznák a Discovert, a snapd-t és az unattended-upgradest.
    "${APT[@]}" install --no-install-recommends "$tmp/mint-kde-desktop.deb"
    if installed libreoffice-core && available libreoffice-kf6; then
        "${APT[@]}" install --no-install-recommends libreoffice-kf6 libreoffice-style-breeze || warn "a LibreOffice KDE-s felülete kimaradt"
    fi
    # Ezzel egy korábban telepített KDE-s Mint is frissíthető: sudo apt install ./mint-kde-desktop.deb
    if [ "${MODE:-iso}" = iso ]; then cp "$tmp/mint-kde-desktop.deb" /root/; fi
    rm -rf "$tmp"

    # --- Cinnamon és a fölösleges csomagok eltávolítása
    say "Cinnamon, GTK-témák, ikoncsomagok és kettőződő programok eltávolítása"
    local keep=() purge=() purge_set all
    for p in $KEEP; do if installed "$p"; then keep+=("$p"); fi; done
    keep+=(mint-kde-desktop)
    all=$(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | awk '$1 ~ /^[ih]i/{print $2}' | sort -u)
    mapfile -t purge < <(purge_candidates "$all")
    [ ${#purge[@]} -gt 0 ] || { warn "Nincs mit eltávolítani."; return 0; }
    purge_set=$(printf '%s\n' "${purge[@]}" | sort -u)

    # Amit a Mint gyűjtőcsomagjai húztak be, és nem töröljük, az maradjon is meg.
    local metas; metas=$(grep -E '^(mint-meta-|cinnamon-desktop-environment$|cinnamon-core$)' <<< "$all" || true)
    if [ -n "$metas" ]; then
        # shellcheck disable=SC2086
        dpkg-query -W -f='${Depends}, ${Recommends}\n' $metas | tr ',|' '\n\n' \
            | sed 's/([^)]*)//; s/:any//; s/[[:space:]]//g' | sort -u | comm -12 - <(echo "$all") \
            | comm -23 - <(echo "$purge_set") | grep -v '^mint-meta-' \
            | xargs -r apt-mark manual >/dev/null
    fi
    apt-mark manual "${keep[@]}" >/dev/null

    # Próbafutás: elvinne-e valamit, amit meg akarunk tartani?
    mapfile -t purge <<< "$purge_set"
    if [ -n "$(would_remove purge "${purge[@]}" | in_keep)" ]; then
        local ok=() hit
        for p in "${purge[@]}"; do
            hit=$(would_remove purge "$p" | in_keep | tr '\n' ' ')
            if [ -n "$hit" ]; then warn "$p marad, mert szükséges ehhez: $hit"; else ok+=("$p"); fi
        done
        purge=("${ok[@]}")
        [ -z "$(would_remove purge "${purge[@]}" | in_keep)" ] || die "Az eltávolítás védett csomagot is érintene, leálltam."
    fi
    "${APT[@]}" purge "${purge[@]}"
    [ -z "$(would_remove autoremove | in_keep)" ] || die "Az autoremove védett csomagot is érintene, leálltam."
    "${APT[@]}" autoremove --purge

    # A Debian hátterei és arculata (desktop-base) nem kell. A maradék beállításfájljával együtt a
    # névjegy és az indítókép beállítása is elveszhet, ezért a csomagunk még egyszer elvégzi.
    dpkg --purge desktop-base 2>/dev/null || true
    dpkg-reconfigure -f noninteractive mint-kde-desktop

    # --- Bejelentkezőképernyő és alapértelmezett program
    echo /usr/bin/sddm > /etc/X11/default-display-manager
    ln -sf /usr/lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service
    if [ "${MODE:-iso}" = iso ]; then
        mkdir -p /etc/lightdm
        printf '[Seat:*]\n#autologin-user=\n#greeter-hide-users=false\n' > /etc/lightdm/lightdm.conf
    fi
    update-alternatives --set x-terminal-emulator /usr/bin/konsole >/dev/null 2>&1 || true
    glib-compile-schemas /usr/share/glib-2.0/schemas 2>/dev/null || true

    # --- Klasszikus Kickoff az alapértelmezett panelen
    # A gyári panelsablon másolata a /usr/local alatt, ami elsőbbséget élvez. (Utólag, induláskor
    # kicserélni a menüt nem jó: attól a panel meg sem jelenik.)
    if [ "$KICKOFF_TABS" = 1 ]; then
        local tpl=plasma/layout-templates/org.kde.plasma.desktop.defaultPanel
        if grep -q '^panel.addWidget("org.kde.plasma.kickoff")' "/usr/share/$tpl/contents/layout.js" 2>/dev/null; then
            mkdir -p /usr/local/share/plasma/layout-templates
            cp -rT "/usr/share/$tpl" "/usr/local/share/$tpl"
            cat > /tmp/mint-kde-menu.js <<'EOF'
var menu = panel.addWidget("studio.hassel.kickofftabs")
menu.currentConfigGroup = ["General"]
menu.writeConfig("favorites", ["preferred://browser", "org.kde.dolphin.desktop", "mintinstall-kde.desktop", "systemsettings.desktop", "org.kde.konsole.desktop"])
menu.writeConfig("systemApplications", ["systemsettings.desktop", "org.kde.kinfocenter.desktop", "mintinstall-kde.desktop", "mintupdate-kde.desktop"])
EOF
            sed -i -e '/^panel.addWidget("org.kde.plasma.kickoff")/{r /tmp/mint-kde-menu.js' -e 'd}' "/usr/local/share/$tpl/contents/layout.js"
            rm -f /tmp/mint-kde-menu.js
        else
            warn "Az alap panelsablon megváltozott, a Plasma saját menüje marad. A klasszikus az Alternatívák között választható."
        fi
    fi

    # --- A LibreOffice Breeze-stílusú indítóikonjai
    # A régebbi Breeze-ben benne voltak ezek a lapos ikonok, az újabból kikerültek. Változatlanul a
    # breeze-icons 5.115-ből (LGPL-3.0-or-later). A /usr/local alatt nem ütköznek egyetlen csomaggal sem.
    mkdir -p /usr/local/share/icons
    base64 -d <<'EOF' | tar xJ --no-same-owner --no-overwrite-dir -C /usr/local/share/icons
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
EOF
    chmod -R a+rX /usr/local/share/icons

    # --- Ellenőrzés
    say "Ellenőrzés"
    for p in "${keep[@]}" $KDE_REQUIRED; do installed "$p" || die "Hiányzik az átalakítás után: $p"; done
    [ -z "$(dpkg --audit)" ] || die "Félig telepített csomagok maradtak (dpkg --audit)."
    apt-get check -q >/dev/null || die "Sérült függőségek maradtak."
    [ -e /usr/share/wayland-sessions/plasma.desktop ] || die "Nincs Plasma-munkamenet."
    if installed desktop-base; then die "A desktop-base csomag bent maradt."; fi
    grep -qx "EDITION=\"$EDITION\"" /etc/linuxmint/info || die "A kiadás neve nem íródott át."
    if [ -f /root/manifest-remove ]; then filter_live_packages /root/manifest-remove; fi
    echo "Megmaradt Mint-eszközök: $(printf '%s ' "${keep[@]}")"
    apt-get clean
}

# ================================================================== 2. rész: ISO

ensure_tools() {
    local t miss=0
    for t in unsquashfs mksquashfs xorriso curl; do command -v "$t" >/dev/null || miss=1; done
    [ $miss -eq 1 ] || return 0
    say "Hiányzó eszközök telepítése"
    if command -v apt-get >/dev/null; then apt-get update -q && apt-get install -y -q squashfs-tools xorriso curl
    elif command -v dnf >/dev/null; then dnf install -y squashfs-tools xorriso curl
    elif command -v pacman >/dev/null; then pacman -Sy --noconfirm squashfs-tools libisoburn curl
    else die "Telepítsd ezeket: squashfs-tools, xorriso, curl"; fi
}

ROOT="" WORK=""
unmount_all() {
    [ -n "$ROOT" ] || return 0
    local m
    for m in dev/pts dev/shm dev run sys proc; do
        if mountpoint -q "$ROOT/$m"; then umount "$ROOT/$m" 2>/dev/null || umount -l "$ROOT/$m"; fi
    done
}

check_iso() {
    local iso=$1 sums expected actual
    say "Az ISO ellenőrzőösszege"
    sums=$(curl -fsSL -m 30 "$MIRROR/sha256sum.txt" 2>/dev/null || true)
    expected=$(awk -v n="$ISO_NAME" '{sub(/^\*/,"",$2)} $2==n{print $1}' <<< "$sums")
    actual=$(sha256sum "$iso" | cut -d' ' -f1)
    if [ -n "$expected" ] && [ "$actual" = "$expected" ]; then echo "Egyezik a hivatalossal."
    elif [ "$(basename "$iso")" = "$ISO_NAME" ] && [ -n "$expected" ]; then
        die "Az ISO sérült vagy módosított (sha256: $actual). Töröld, és töltsd le újra."
    else warn "Nem tudtam összevetni a hivatalossal. sha256: $actual"; fi
}

build_iso() {
    local iso=${1:-} out=${2:-} self free
    self=$(readlink -f "$0")
    [ "$(uname -m)" = x86_64 ] || die "x86-64-es gép kell hozzá (ez: $(uname -m)). Apple Silicon Macen nem fut."
    ensure_tools

    local base=${WORKDIR:-$PWD}
    mkdir -p "$base"
    case "$(stat -f -c %T "$base")" in
        v9fs|9p|drvfs|fuseblk|msdos|exfat|vfat|ntfs*) die "A munkakönyvtár ($base) Windows-os meghajtón van. Indítsd a Linux saját mappájából: cd ~";;
    esac
    free=$(df -BG --output=avail "$base" | tail -1 | tr -dc 0-9)
    [ "$free" -ge "${MIN_FREE_GB:-25}" ] || die "Kb. 25 GB szabad hely kell itt: $base (most $free GB van)."

    if [ -z "$iso" ]; then
        iso="$base/$ISO_NAME"
        say "Linux Mint 27 letöltése (kb. 3 GB)"
        curl -fL -C - --retry 5 -o "$iso" "$MIRROR/$ISO_NAME" || [ -s "$iso" ] || die "A letöltés nem sikerült."
    fi
    [ -f "$iso" ] || die "Nincs ilyen fájl: $iso"
    iso=$(readlink -f "$iso")
    out=${out:-$base/linuxmint-kde-64bit.iso}
    [ "$(readlink -f "$out")" != "$iso" ] || die "A kimenet nem lehet ugyanaz, mint a bemenet."
    check_iso "$iso"

    local work; work=$(mktemp -d "$base/mint-kde-work.XXXXXX")
    ROOT="$work/root"
    WORK=$work
    trap 'unmount_all; warn "Félbeszakadt. Ez a munkakönyvtár törölhető: $WORK"' EXIT
    trap 'exit 130' INT TERM

    say "Az ISO kicsomagolása"
    mkdir "$work/iso"
    xorriso -osirrox on -indev "$iso" -extract /casper "$work/iso/casper" \
        2> "$work/xorriso.log" || { tail -5 "$work/xorriso.log" >&2; die "Az ISO nem olvasható."; }
    xorriso -osirrox on -indev "$iso" -extract /md5sum.txt "$work/iso/md5sum.txt" 2>/dev/null || warn "nincs md5sum.txt az ISO-n"
    chmod -R u+w "$work/iso"
    local sq="$work/iso/casper/filesystem.squashfs" comp
    [ -f "$sq" ] || die "Ismeretlen ISO-felépítés (nincs casper/filesystem.squashfs)."
    comp=$(unsquashfs -s "$sq" | awk '/^Compression/{print $2}')
    unsquashfs -no-progress -d "$ROOT" "$sq" >/dev/null
    rm "$sq"

    say "Átalakítás a kicsomagolt rendszerben"
    local had_lists=0 boot_before machine_id=""
    if compgen -G "$ROOT/var/lib/apt/lists/*Packages*" >/dev/null; then had_lists=1; fi
    boot_before=$(ls -A "$ROOT/boot")
    if [ -f "$ROOT/etc/machine-id" ]; then machine_id=$(cat "$ROOT/etc/machine-id"); fi
    mount -t proc proc "$ROOT/proc"
    mount -t sysfs sys "$ROOT/sys"
    mount --bind /dev "$ROOT/dev"
    mount -t devpts -o gid=5,mode=620 devpts "$ROOT/dev/pts"
    mount -t tmpfs tmpfs "$ROOT/run"
    if [ -e "$ROOT/etc/resolv.conf" ] || [ -L "$ROOT/etc/resolv.conf" ]; then mv "$ROOT/etc/resolv.conf" "$ROOT/etc/resolv.conf.mint-kde"; fi
    cat /etc/resolv.conf > "$ROOT/etc/resolv.conf"
    printf '#!/bin/sh\nexit 101\n' > "$ROOT/usr/sbin/policy-rc.d"
    chmod 755 "$ROOT/usr/sbin/policy-rc.d"
    cp "$self" "$ROOT/root/mint-kde.sh"
    local remove_list="$work/iso/casper/filesystem.manifest-remove"
    if [ -f "$remove_list" ]; then cp "$remove_list" "$ROOT/root/manifest-remove"; fi

    chroot "$ROOT" /usr/bin/env -i HOME=/root TERM="${TERM:-dumb}" PATH=/usr/sbin:/usr/bin:/sbin:/bin \
        http_proxy="${http_proxy:-}" https_proxy="${https_proxy:-}" bash /root/mint-kde.sh --inside-chroot

    if [ -f "$ROOT/root/manifest-remove" ]; then
        cat "$ROOT/root/manifest-remove" > "$remove_list"
        rm -f "$ROOT/root/manifest-remove"
    fi

    mv "$ROOT/root/mint-kde-desktop.deb" "$(dirname "$out")/mint-kde-desktop.deb"

    # --- takarítás a rendszerképben
    rm -f "$ROOT/root/mint-kde.sh" "$ROOT/usr/sbin/policy-rc.d" "$ROOT/etc/resolv.conf"
    if [ -e "$ROOT/etc/resolv.conf.mint-kde" ] || [ -L "$ROOT/etc/resolv.conf.mint-kde" ]; then mv "$ROOT/etc/resolv.conf.mint-kde" "$ROOT/etc/resolv.conf"; fi
    unmount_all
    if [ -f "$ROOT/etc/machine-id" ]; then
        if [ -n "$machine_id" ]; then echo "$machine_id" > "$ROOT/etc/machine-id"; else : > "$ROOT/etc/machine-id"; fi
    fi
    if [ $had_lists -eq 0 ]; then find "$ROOT/var/lib/apt/lists" -type f -delete; fi
    local f
    while read -r f; do [ -z "$f" ] || rm -f "${ROOT:?}/boot/$f"; done < <(comm -13 <(sort <<< "$boot_before") <(ls -A "$ROOT/boot" | sort))

    say "Csomaglisták frissítése az ISO-n"
    local casper="$work/iso/casper"
    chroot "$ROOT" dpkg-query -W --showformat='${Package} ${Version}\n' > "$casper/filesystem.manifest"
    if [ -f "$casper/filesystem.size" ]; then du -sx --block-size=1 "$ROOT" | cut -f1 > "$casper/filesystem.size"; fi

    say "Tömörítés ($comp) - ez a leghosszabb lépés"
    mksquashfs "$ROOT" "$sq" -comp "$comp" -b 1M -noappend -no-progress >/dev/null

    # --- md5sum.txt: a megváltozott fájlok sorai
    [ ! -f "$work/iso/md5sum.txt" ] || while read -r f; do
        local rel="./casper/${f#"$casper"/}" sum
        sum=$(md5sum "$f" | cut -d' ' -f1)
        sed -i -E "s|^[0-9a-f]{32}( [ *])$rel\$|$sum\1$rel|" "$work/iso/md5sum.txt"
    done < <(find "$casper" -maxdepth 1 -type f)

    say "A kiadás neve az indítómenükben"
    local boot
    for boot in boot/grub/grub.cfg boot/grub/loopback.cfg isolinux/live.cfg isolinux/menu.cfg; do
        mkdir -p "$work/iso/$(dirname "$boot")"
        xorriso -osirrox on -indev "$iso" -extract "/$boot" "$work/iso/$boot" 2>/dev/null || continue
        chmod u+w "$work/iso/$boot"
        if ! grep -q Cinnamon "$work/iso/$boot"; then rm -f "$work/iso/$boot"; continue; fi
        sed -i "s/Cinnamon/$EDITION/g" "$work/iso/$boot"
        if [ -f "$work/iso/md5sum.txt" ]; then
            sum=$(md5sum "$work/iso/$boot" | cut -d' ' -f1)
            sed -i -E "s|^[0-9a-f]{32}( [ *])\./$boot\$|$sum\1./$boot|" "$work/iso/md5sum.txt"
        fi
        echo "$boot"
    done

    say "Az új ISO összeállítása"
    [ ! -f "$out" ] || mv "$out" "$out.regi"
    local maps=() uuid=() stamp volid
    for f in filesystem.squashfs filesystem.manifest filesystem.manifest-remove filesystem.size; do
        if [ -f "$casper/$f" ]; then maps+=(-map "$casper/$f" "/casper/$f"); fi
    done
    for boot in boot/grub/grub.cfg boot/grub/loopback.cfg isolinux/live.cfg isolinux/menu.cfg; do
        if [ -f "$work/iso/$boot" ]; then maps+=(-map "$work/iso/$boot" "/$boot"); fi
    done
    if [ -f "$work/iso/md5sum.txt" ]; then maps+=(-map "$work/iso/md5sum.txt" /md5sum.txt); fi
    # Az eredeti kötetazonosító megmarad, mert a rendszerbetöltő kereshet rá.
    stamp=$(dd if="$iso" bs=1 skip=$((32768 + 830)) count=16 status=none | tr -dc 0-9)
    if [ ${#stamp} -eq 16 ]; then uuid=(-volume_date uuid "$stamp"); fi
    volid=$(dd if="$iso" bs=1 skip=$((32768 + 40)) count=32 status=none | sed 's/ *$//; s/Cinnamon/KDE Plasma/')
    # A "replay" az eredeti BIOS- és UEFI-indítást (a Secure Bootos aláírt betöltővel együtt) viszi tovább.
    xorriso -indev "$iso" -outdev "$out" -boot_image any replay -volid "${volid:0:32}" "${uuid[@]}" "${maps[@]}" \
        2> "$work/xorriso.log" || { tail -15 "$work/xorriso.log" >&2; die "Az ISO összeállítása nem sikerült."; }

    trap - EXIT INT TERM
    # Csak a saját, frissen létrehozott munkakönyvtárat töröljük, és csak ha semmi nincs alá csatolva.
    if [ "${KEEP_WORK:-0}" = 1 ] || grep -q " $work/" /proc/mounts; then warn "A munkakönyvtár megmaradt: $work"
    else rm -rf --one-file-system "$work"; fi
    if [ -n "${SUDO_UID:-}" ]; then chown "$SUDO_UID:${SUDO_GID:-$SUDO_UID}" "$out" "$iso" 2>/dev/null || true; fi
    if [ -n "${SUDO_UID:-}" ]; then chown "$SUDO_UID" "$(dirname "$out")/mint-kde-desktop.deb" || true; fi
    say "Kész: $out ($(du -h "$out" | cut -f1))"
    sha256sum "$out"
}

# ================================================================== 3. rész: telepített rendszer

convert_installed() {
    local self free all answer unit=mint-kde-convert log=/var/log/mint-kde.log client
    MODE=installed
    self=$(readlink -f "$0")
    grep -qx 'RELEASE=27' /etc/linuxmint/info 2>/dev/null || die "Ez csak Linux Mint 27-en próbált, itt nem indulok el."
    [ ! -d /run/live ] && ! grep -q 'boot=casper' /proc/cmdline || die "Ez egy pendrive-ról futó rendszer, nem telepített."
    if systemctl is-active -q "$unit"; then die "Az átalakítás már fut. Napló: $log"; fi
    free=$(df -BM --output=avail / | tail -1 | tr -dc 0-9)
    [ "$free" -ge 6000 ] || die "Legalább 6 GB szabad hely kell (most $free MB van)."

    all=$(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | awk '$1 ~ /^[ih]i/{print $2}' | sort -u)
    say "Ezek a csomagok el lesznek távolítva"
    purge_candidates "$all" | tr '\n' ' ' | fold -s -w 100
    printf '\n\nA helyükre a KDE Plasma és a KDE programjai kerülnek. A saját fájljaid megmaradnak.\n'
    printf 'Előtte készíts pillanatképet a Timeshifttel: az a visszaút, ha valami nem tetszik.\n'
    if [ "$1" != --yes ]; then
        printf 'Mehet? Írd be, hogy igen: '
        read -r answer || answer=""
        [ "$answer" = igen ] || die "Nem történt semmi."
    fi

    # Külön szolgáltatásként fut, így akkor is végigmegy, ha közben a Cinnamon vagy a terminál bezárul.
    : > "$log"
    systemd-run --quiet --wait --collect --unit="$unit" --service-type=exec \
        -p StandardOutput="append:$log" -p StandardError="append:$log" -E HOME=/root -E TERM=dumb \
        -E http_proxy="${http_proxy:-}" -E https_proxy="${https_proxy:-}" \
        systemd-inhibit --what=sleep:idle:shutdown --who=mint-kde --why="KDE Plasma telepítése" \
        bash "$self" --installed-service &
    client=$!
    tail -n +1 -f --pid="$client" "$log" || true
    wait "$client" || die "Az átalakítás hibával leállt. Napló: $log"
}

# ================================================================== indítás

[ "$(id -u)" -eq 0 ] || die "Rendszergazdaként indítsd: sudo bash $0 $*"
case "${1:-}" in
    --inside-chroot) MODE=iso convert_system ;;
    --installed) convert_installed "${2:-}" ;;
    --installed-service)
        [ ! -e /usr/sbin/policy-rc.d ] || die "Már van /usr/sbin/policy-rc.d a gépen, nem írom felül."
        trap 'rm -f /usr/sbin/policy-rc.d' EXIT
        # Csomagcsere közben ne álljon le a futó munkamenet és a hálózat.
        printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
        chmod 755 /usr/sbin/policy-rc.d
        MODE=installed convert_system
        say "Kész. Indítsd újra a gépet, és a KDE Plasma fogad." ;;
    -h|--help) sed -n '3,15p' "$0" | sed 's/^# \{0,1\}//' ;;
    -*) die "Ismeretlen kapcsoló: $1" ;;
    *) build_iso "$@" ;;
esac
exit 0

__KICKOFF_TABS__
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
