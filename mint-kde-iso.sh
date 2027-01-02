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
