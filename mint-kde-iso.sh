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

# ------------------------------------------------------------------ szerkeszthető listák

# E nélkül nincs működő asztal: ha valamelyik hiányzik a tárolóból, a szkript leáll.
KDE_REQUIRED="plasma-desktop plasma-workspace plasma-session-wayland kwin-wayland xwayland plasma-session-x11 kwin-x11
  sddm sddm-theme-breeze systemsettings plasma-nm plasma-pa powerdevil kscreen
  polkit-kde-agent-1 xdg-desktop-portal-kde xdg-desktop-portal-gtk
  kde-config-gtk-style breeze-gtk-theme breeze-cursor-theme dolphin konsole
  dbus-user-session fonts-noto-core fonts-hack"

# Ezek közül csak az kerül be, ami elérhető.
KDE_OPTIONAL="kde-config-sddm kde-config-screenlocker kinfocenter bluedevil plasma-systemmonitor
  plasma-thunderbolt plasma-disks print-manager plasma-browser-integration kwalletmanager
  libpam-kwallet5 kio-extras kdeconnect ksshaskpass plasma-keyboard iio-sensor-proxy
  power-profiles-daemon breeze-wallpaper kf6-breeze-icon-theme qt6-wayland qt6-svg-plugins
  qt6-image-formats-plugins kimageformat6-plugins sonnet6-plugins xsettingsd kdialog
  dolphin-plugins ffmpegthumbs kdegraphics-thumbnailers kde-spectacle kate ark okular gwenview
  kcalc kcharselect partitionmanager filelight skanpage haruna elisa"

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

build_metapackage() {
    # Egyetlen kis csomag fogja össze a KDE-t és a beállításokat. Emiatt az apt később sem
    # tekinti fölöslegesnek a Plasmát (a Mint telepítője a végén autoremove-ot futtat).
    local dir=$1 depends=$2
    mkdir -p "$dir/DEBIAN" "$dir/usr/lib/mint-kde" "$dir/usr/lib/sddm/sddm.conf.d" \
        "$dir/usr/share/glib-2.0/schemas" "$dir/usr/lib/systemd/system/sddm.service.d" \
        "$dir/usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates"

    cat > "$dir/DEBIAN/control" <<EOF
Package: mint-kde-desktop
Version: 1.0
Architecture: all
Maintainer: local <root@localhost>
Section: metapackages
Priority: optional
Depends: $depends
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

    # A Frissítéskezelő és a Rendszerjelentések tálcaikonja natív Waylanden nem jelenne meg,
    # Plasma alatt csak X11-es (XWayland) programként.
    local app
    for app in mintupdate mintreport; do
        mkdir -p "$dir/usr/lib/systemd/user/app-$app@autostart.service.d"
        printf '[Service]\nEnvironment=GDK_BACKEND=x11\n' \
            > "$dir/usr/lib/systemd/user/app-$app@autostart.service.d/mint-kde.conf"
    done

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
    # A Mint-programok (üdvözlő, rendszerinfó) emblémája a törlendő ikoncsomagokban van.
    local icon name
    mkdir -p "$dir/usr/share/icons/hicolor/scalable/places"
    while read -r icon; do
        name=$(basename "$icon")
        [ -e "$dir/usr/share/icons/hicolor/scalable/places/$name" ] || cp -L "$icon" "$dir/usr/share/icons/hicolor/scalable/places/$name"
    done < <(find /usr/share/icons -path '*/hicolor' -prune -o -name 'linuxmint-logo*.svg' -print | sort)
    chmod -R u=rwX,go=rX "$dir/usr/share/icons"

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

convert_system() {
    export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
    local APT=(apt-get -y -q -o Dpkg::Options::=--force-confold)
    local p glob tmp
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
        "${APT[@]}" install --no-install-recommends libreoffice-kf6 || warn "a LibreOffice KDE-s felülete kimaradt"
    fi
    rm -rf "$tmp"

    # --- Cinnamon és a fölösleges csomagok eltávolítása
    say "Cinnamon, GTK-témák, ikoncsomagok és kettőződő programok eltávolítása"
    local keep=() purge=() purge_set all
    for p in $KEEP; do if installed "$p"; then keep+=("$p"); fi; done
    keep+=(mint-kde-desktop)
    all=$(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | awk '$1 ~ /^[ih]i/{print $2}' | sort -u)
    set -f
    for glob in $PURGE; do
        while read -r p; do
            # shellcheck disable=SC2053
            if [[ $p == $glob ]]; then purge+=("$p"); fi
        done <<< "$all"
    done
    set +f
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

    # --- Ellenőrzés
    say "Ellenőrzés"
    for p in "${keep[@]}" $KDE_REQUIRED; do installed "$p" || die "Hiányzik az átalakítás után: $p"; done
    [ -z "$(dpkg --audit)" ] || die "Félig telepített csomagok maradtak (dpkg --audit)."
    apt-get check -q >/dev/null || die "Sérült függőségek maradtak."
    [ -e /usr/share/wayland-sessions/plasma.desktop ] || die "Nincs Plasma-munkamenet."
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

    say "Az új ISO összeállítása"
    [ ! -f "$out" ] || mv "$out" "$out.regi"
    local maps=() uuid=() stamp
    for f in filesystem.squashfs filesystem.manifest filesystem.manifest-remove filesystem.size; do
        if [ -f "$casper/$f" ]; then maps+=(-map "$casper/$f" "/casper/$f"); fi
    done
    if [ -f "$work/iso/md5sum.txt" ]; then maps+=(-map "$work/iso/md5sum.txt" /md5sum.txt); fi
    # Az eredeti kötetazonosító megmarad, mert a rendszerbetöltő kereshet rá.
    stamp=$(dd if="$iso" bs=1 skip=$((32768 + 830)) count=16 status=none | tr -dc 0-9)
    if [ ${#stamp} -eq 16 ]; then uuid=(-volume_date uuid "$stamp"); fi
    # A "replay" az eredeti BIOS- és UEFI-indítást (a Secure Bootos aláírt betöltővel együtt) viszi tovább.
    xorriso -indev "$iso" -outdev "$out" -boot_image any replay "${uuid[@]}" "${maps[@]}" \
        2> "$work/xorriso.log" || { tail -15 "$work/xorriso.log" >&2; die "Az ISO összeállítása nem sikerült."; }

    trap - EXIT INT TERM
    # Csak a saját, frissen létrehozott munkakönyvtárat töröljük, és csak ha semmi nincs alá csatolva.
    if [ "${KEEP_WORK:-0}" = 1 ] || grep -q " $work/" /proc/mounts; then warn "A munkakönyvtár megmaradt: $work"
    else rm -rf --one-file-system "$work"; fi
    if [ -n "${SUDO_UID:-}" ]; then chown "$SUDO_UID:${SUDO_GID:-$SUDO_UID}" "$out" "$iso" 2>/dev/null || true; fi
    say "Kész: $out ($(du -h "$out" | cut -f1))"
    sha256sum "$out"
}

# ================================================================== indítás

[ "$(id -u)" -eq 0 ] || die "Rendszergazdaként indítsd: sudo bash $0 $*"
case "${1:-}" in
    --inside-chroot) MODE=iso convert_system ;;
    --installed)
        # Csomagcsere közben ne álljon le a futó munkamenet és a hálózat.
        trap '' HUP
        [ ! -e /usr/sbin/policy-rc.d ] || die "Már van /usr/sbin/policy-rc.d a gépen, nem írom felül."
        trap 'rm -f /usr/sbin/policy-rc.d' EXIT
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
/Td6WFoAAATm1rRGAgAhARYAAAB0L+Wj4gf/WbldABcLvBx9AZXAHUo+eRXCzCajYxn0Zdl9oA2z
kGeF3liwlCVZBs9eYs2Wq2t5Iv1Jp6p73AfMSNWMC9awR/U8oQ5wYOUE5F/c5iPqhYkC+fp7ieRp
7qTtRqhZ5ak0FLbKgdWTcaMbRl5DYNTYNtzcIdRAKLboV17TtLFMEiMBls6ak7X03MlAd7XySLBR
bZOsB4NLK5JlOc9eCgPeDDSeVpzxP1nxLVBbrWWuvi4I3rhvUg8y/IzIdK3YdhdtuPMrUs7uAc/M
bO710JVQ9ibTlTyxF6T4zAwq7TN7cAViwpSULyErVg4pdIcndqtw2wBHzsXjG2vczkZp6I8RxmUm
cSjW4ncyqAWc2VjaSFt9lqjMsdsXJSWE3r8x7wi9ruqu276P361iyXBiGh+eSj+ZA90O1h0jJV3b
iMlkltmuC8CmtIKwiHIJze8xUsnlo368OnadcG6rTysnTiBZ6pEjWtOjZ7QbJ2jkAZxJUFXRQt7g
Lz/dnsi/0mSoRRl44/PwzVyMiOcoKMgjK+x9CWIcz+9RUIXzNo2Yu7IOlWEr4DTE9zLi/fuompfs
W4db8E6s64sGe1INjSPELMHNtd9Z6sDutQtR3Xod7j1+Bt9/DDMcwZ+sNEXI9q8Tw0yiK3oRT8E6
v+mALi2fcb/RawDnS9sOmgJYIePDpYRYOmeY5jhRigPsdCA6GO8JeRZI3U4fM28M3yKv+YFIX3U6
jKw8JPJAplEwsQSfHyTTz63HaWPJCvIU7hVOEfJ9MXc5AneiAACAhMcO/EDYYnzxifvAEuXKso//
2S+CM/PI/S3yoT5KllZdgQpMQgtHxlNSXRCz46Uv9EjPbwn0ZGTbyPOJc+0iuqYqwiudzUnzrEUb
/VX8OF9MujLK9NvjpFb4ScRLx5nvDtCZZmNWRM88vNdkwspXErS4yWfy1w4H6TxyDmBr0pISsZkW
OBRwA6pagzMZvA9l+0sn4NELJaoRLJ3VwtQqCMmrC5vFEzage+5q+V4D8IU/Fng0Zt/Svme5btWN
7b3UnIz2paMC1l70/abpbCViTgauJaL1J/ODx/IiJuwyE6AZG86+zzniD1Qe3G422RPjdMIo11fK
Z4wcTEu6iTWugvVlINYunTd+UAo9h3YwC/M+UJSdlnkwqG6NNb8IgwHSJagW/th2lPXqtJPWCCyD
AGDGVT7piNLr3u500ezdltxsY0tBpCkarsN9JhWqstVq1ZQVSsjK9QKirqy+E98OMVHkduBu2Z3j
51P+JHFf50kSEApbftUql1uuyiqL14vE00deGH1nKyiW+d7JwjTFWGXpfb/UVFBy1Enzgbt7o8fH
nVR2tJL56932JltuG8B4dMo4TkGJODxlKK8wJCnhfNv2UFd9f1COdx5HbZB5CvXxBieoYnmpZsiH
vetZ3uNFUtIVfwBNQX4SkHYMZ6OjMYtqDkrJgqYkZNgZVu6PqEUenxwIu4x6jPVuqp9dDZ52+hZo
Icu4EsE5zoDWAeArxG4w1EOLg4jQO1PuLQEdUjRWadFJl7Vn48Orky3AguIvUfKHpzY2HRfetcT+
bf2qSVlRxftKqeQH9husf9ddDenmK204gXCcyz3ECBUd7sasG+pG+vGBgM+PVIZzig6yXWZHGz/c
OUVn9K3mKeb3xUshN7wU1+ZTgzYwp1F1I81n6HrViImPooTyDD4L15rr3B6GkR49UMele4dKruq8
QvaEnYGeB9baV50XPGKCzRTO4pzckCUu/WOPnteiovoiNh3715oZOLfpjwVMCIHQX13/bXuC1ao4
eTewpDC7G/6YLhjiCExfyjLse1Q5jc+a0sqDYyrwWmwM4o2YPGYkCfwdJvGebDY+qRPnqm3lBRaO
cd2ZU1RjE/HHd9yRudlXXRaPIzfdoYkt5/gbl8CgoUDew22LgRZ+jNEGI0KUFyDKOUDJpkG0iVfA
+RcItqN98OFzGe36v/YNaaHXcW8sM2zhg35GXl7emOZYLCjA3cT9f7GjVi7hs6r+YyiPxRI6iNiP
lF5fxLK7DfRT/BG7vsU/lHC9XhHZEv+M8yMNSIpZmlP8Amg64RQ0rNMYnjDpNVeb/iKnBSFcft2d
Vf5u7rw9+sbl4JCuKCuUzZpzH+aiEDcXcAT7Ukz9hJOnwzQOxbVD4z3ou3R6blepqOdb4u7IgXVN
ir4fqVr+ajHvdRNPN/LBn4VWkLJOw13FkOIQXVzcUIdaVYfKnJ9bm2CAZYNIH2AXsM6vGbx0SQ1I
+ooxbJjvUCJJPdEcW//oN89Se8yy7GWYVWVBfTmH0sj62iIUrMmsDdk/C5MHn6wJEhuBHGSz3Wzq
s8CdcpeAf5Z2Pz9yTGEQPeOGPpvDrJsZVWac/TDbQA1Vwq+sgQZSwVxFhbeEcbeqfual5K8fSIVF
aaTHLi+QTtKd7/PGAlfAv7Cp22KNap08wAAAAMz3Asp34t0rGrPu+SGibv4TVfHldXdaD0r3LY5n
rGU0egVDacq3NKjQcdRFOhQAeni38hxjF7z0N1+DXEigi8p6QpnVZMLltr+Qe2yPWWpFFhBXx6j0
FHVI/zMP0qiMfvp6k40OgNIcFtcThKu3co0B8I2n5GJPbUkGpcPWKLxSNadOgUhY+FgvV/54f0Qp
RE6zouJvix5MksLRaaXSuXWX0dkpS0xr5iRmyzqIp7eCRFnMHCzEAUuPmBSD6m/pYafsh9bf8t0h
uwY+IcUGRaqZcjFoPLdGl92fiBKiSLlwZsQkg8hYpPfUOGGvjVK4YBjuOKwKHPX6Obsg6LqpgUGJ
fpqb6iX15wXFUEyik5srjUWtoymzkAeiJRqBk2g3I8wluAboGnNDXxcfLTmbzO9Bq5CEDja2qtTM
1scIRjH7uU2ZZ/ou5RQNP1gNK79+X5ELs1KFGbb6zJ4ZuHqaQrletZTk5eCYbtHCPAvX0FB1qHAY
E8kEiGl6D4ER2uu+BcrdENgUgQWXjavZ7hEI7leMUiqMivRD8fva1JYRWVDuoCKgcc19quoAoDuH
P6f5oX1iA6mdsmhRkNgXpIZkImFeUY99Tit2KM+zQpOpMASgxUDRIJkvLCCoU5XseSEQiiFPhX1z
qEhtTv0izpPldo+wogIUtRB64FmbGoezPjPNIjDZWWeNnRVoSHdZeMxTVN2Zs1686BsDLMKRJEXU
b7rFMXDyTvxwYl2TFK7fQWriwkVUdpzrPLWLRoB821rz6VQL14Ecmy2z5TyWiEqmTLNeYucZ8apW
FMyv4y+Ebco6IWXoDFl+h/t4VFDxRYyTlr0DFa4c0kbTFJX0q3k1svY1+G2dVI9CBdAGTIeaBcd7
dGDdw69Dv7Jk4/sRU+BzPgu/zaSqVM+VOO6TYr15CO+OkD80ux2JOrlCi7DQ3XSW8lWppt/lmEXC
rsqMczO4cOeW0lSPHTj/8yGlKnDECbDBMJI5XdA3d81cxa6cu0cOnGQNHoE/UfRQhc2Ax9hZcWQm
2eigUCZ+F6N1fFwdCUWTeSXLhLoj5e/dgYpFFGBmpdMaOQbeGT6VX6NObe9NMx7qM32ut7fD5wsl
8eFJzxHG/dmoXwVjClbeKlTX7Xxu67XDuZMMtvwonF39/DTLeEjRn0y198VV29Z+JvX0QTyT1hBF
9KRvw2pF2rVukEjT63EJLcKNPViziMhOz7p3VH7Vum8O36ULPO/y1bwCYiZ28yMxiqhpW6dmZqSv
5TUMtOryKGU6yclEU8XzcG8mZfNz248htUygcC7BhFc3r2AcCprUnhD8koKDvac4EcwOKcC8qjK2
acyuIjy4LR1/ShX1GbAHGAAluiJRwS0DI6iFoZ7rtFCWlmmGUHyXIShkQ9O+azc23bH2KnYwg+DI
NSF3tDEIK6ekh/zkZLDWjYeDhcBN4DTo4l4K6NkfIHMMORNDqwgf1cZx39fn9aRq0sRz/DCYA9Gy
AlvGx4UooM855G0mnWVkgXxQ9xQrQ9IPOA2VZiMhRzcYD8Aq3KysTF5c6gU7dW4DQtLRXbhrenFX
gF6OQ2O1z7PHnWIM2FZzXM0ZSHdUz+hQO7rKv28SRvttBSCcbbmzudHwIRme/ZKJvv/bvo8T5+nN
QWttkxNHXOYvWbB1Jep2DwrgA29WdjxFMsbQkxzUAmF8Hcs+oIZ5UsPByyHeYQmf905k4+Akt7Jn
UIpECFDfEfJn+tpUpNBT/QF+OAY+RLJgH8Uu93MY6ndrddcbHaP3b/PW2w3tfofvFboSkU6xwy7F
SXZ7AwbOWAizqeqJdCRD0qJ0zyjdx0Z4OO/lLYGvhgza0SWZqKXdLd2tmmh51SV7e39GF6Mz6J9q
7mu3U35FFys/RPrraaGtD6Si5JDcNsx8Xsq2bsML1gi/F7ReFsHZysUKcBQ/j3KFxjo6+4nQqIqe
9vAwOlqywZf3ZI/FPf5vcveZQb97goVMlzhE7Ne0MWpnEW/YiMQ48BRT/SJEep6vfanzZ7iWgpPA
aIpZUOF0HuPt6wqpmXpIcnDYhfqqZvmiU11UPRKL+0GKo9GbaVfsLPUZDbmUCzr5XxO8D39MPB00
23YEPg0/hWm9AEML7PY3anayaEAJPNlbfcuYfdva97wjeDJmjQZ3PQ2feL0Qqc4PVWeNzYTRcOVA
WjH5zfCmU4CBMTjwzrnc1OjQIhg8LxXUn0moPAZR8a0iXvKvRKlr2/f3RE+K0E/3UFiyPh73SDm3
uIUQPixdAcCRnley1VlnrSfEytt+Wa5T06SHN6APtTPPqTxr39Rxzi+LH75+BjLt8gY4qGBLROyD
vpAMxZJxsuBd/WFWqffOcY8G5ASjKLOzpczQJAXogMP7v3/oD3jS6MQ2twiMvWPW1tgr1XMXuTRx
E45W4Nr1zOxloK75O7PFbtEOr2rGZoxJcU98avkOiXRcCxtMed2FwpdTQYLFuwOmDl4fRG2mMjTA
BJAlOZQlQKpfom/+qu7BbYhEX0O39LDPNtnOCv9TOPrbm/SXh2gSqJ2OK0yJDu2LzXh4rhC6LPwe
affxK5SaqroYYzhYlit7rOtzgnEQpG+zMunPXeQovHEytkmlqUp3Sapa49hlk4ErgLsN9svIm0Ht
FAhGT8DrXC9olsq3Pne+0xwepZMxgmJYT6gst6s9oQoXyuM8n6GU1sK8eocU4mCbwcKBKidpN85P
7BcNXczccwMqumrmWo13RMdgUmUREScT0G9MR8AwwcoHs9NRk8CBTYJ6Pv6Ydukmw6v4ElaGnm6x
+vR/E1yQ6XSTFwwDaL/aiDFtozTgBpX9f9fUuhZNNN/CdrsZLsjwGcpOhdvc82nlAkmuRA0TYAeN
rlHUbK0gLioYm4gQlVAWfWF8YgB79sk3cKEPPT/hVOilO6jnBuKwaq7ajDvhjoewzPX6RyuojRoE
RWjHWd0pO2RwcF2hhw+tGsKOkjieFomrc0apdJJU18vPG3Glnhx+OAhf3wOSmvUblcoaIeMWKn1F
zP3tBQ2ZgSzVpgqyaNpyJdh3onq2UXAy70wHtLokEMfUglJ8UdSPEs39GjQF0xkEfjcxwtVrNcIs
P5OfI3oFHki/QgmUggNsnAXy/YhjLqLRvHdbiD8Xq3Vp9mfKHke766Qz8OcDAjZeLIlwPuypc+4N
rUf2lLy3K5P9YW1I7qiMda1FiN8pe3SN3rr9M5Mh2sAPHIg4yeDf3kGEgh3C+Gx0DHAXRQwRnMR0
t8DPPUJ4Gd3wj8oMIdiD6JohqlRndSu6jY1AVgzsGkFAUTj4qmUCgwB9cQ5mUAsXu0+ThAdNCGO2
3ysKC8xkSIXsXhmyhh1cAtgAEgzjiYb45LCWXsEUF6E8vugBjvhKPkm8yrPgn4k7mK0sUQ2s58By
5prTbSD2mHC4cHs2oVRe2V/RlaCWlmbpp0o322tp1mELz6mapbqwu088AW/AIn7Wdg8hAQdu1Ib8
dnNKCZQqZdbhavyzxXE9/aqltMAgC0cEn4+O9sK7OHRmgItJb7tOutg6ZCKYqke1c/OXAWmdH3MQ
IsDcFk4EzLIJsNcZEZRwYHT4SUvHLp2+4s0atzYVu9JYsGjfKqFarOTz/n+NmlTHU2flYAceOaK0
eJI5lO0Xx/+MNOJBObdezfBSNn+hgY0k3UyYRqUnVfJfWS5c0FAwaLHXN7sLZcXSeJ/i6zgrOvF6
ca2lNiiZf7FYU5V9tj3pGs9jsuhWJEY+r8uBJpzwzWsIm2gBKON+sNNqsTGYqiF7gv7znjEQ4rMq
b+h92k9cJA2gyBQxz9cvSev6n0ecXXQkMtuUbkYyEBH4Y1jkkImcJ0qVCMuGhP2KQaR3hor+UgPY
r0dKD/84V77MuNEC/gToUB8HqTrq4CG3evFaE70M1lBQ5EhluxcVtmXUPBm16ZFwq57XdMRkbxaw
xs00G7NuK1cGwc7e/hZF/8Smx6/PCoPni70HeLx6hDRVGIk4XPVs+srFbOaSoqXI2m75OWHzMTaL
ACdWGQ9vHx40pJckPRNG1ILfm5CROBFhUw9hIvkMpqoebDYYBky6bohwxx78+kr8lyMMaUj10Kah
BoL6v3eUUlLKGOZz+J3RJd0jvPk1TgcFUj3Z+P2irAAfm5TghtFYF7gO2VdfxDBloLAbFs5jeE0f
Cm6vW2tF0G8XM7cWmnpHlVuYTckutYRsQ9mStqzbRfFBB0RbCJ3/tzmpqzf3i42FuHumU8jK/rxE
rfOzgO0ws1RN/JI7oP/KEV/YPeD5rUwtNaS6UN/JfcQhajA+qgGXC3ginFp0kHoT52yw0kIeWAdx
b1muYcr4rU732g7wRK/hARfzHYxdJ1EhCM7xDicNjRo9yKlWlEMXxXDBGHKmRhVDMf2MVhtc6ubl
MJqmeGAm6rilhry6kWmaBFH0so8MEseMk85MB0qIa6KZ3ElM6tnhCZxsOsaXpj34hjq5Cex0JvK+
a9kNODZ47pD8nf+n2MfhJ9vOn/esEZALdAgLKsa9T/oZRyNFNW8zYAXkTJjyPT+H1fm/mgmV4745
fZIbkMWO0AB8hDb4b1iWR51wlEpZJbvEu1plr+czrgGg4p+JZEUzdhjtE/i+I/72OcrjwAO3FFOi
uwljP7cW/KeZAXhqoXL4N9X/ZKqzmAGChZtGfm9bll7o1uMJqGmCmdNM77XiVtyea0UwQZpmNKN5
2BzDQ5SVVb7O/bbvRTH1eYenooFo/MtPqqUqMt1Xopr6CaO2HMC0UaO3ydOAlxzziLLoj5J28AWc
mXYyqGdSEnqPCMcBi7ph6Ino8TN2qgDSW0K1fbK3RCXJ63b+K6k0f30nvH6J5/WqgG+XyVxeiXQb
sQMIs5I4xXcFbSDuZWyHRk5JVyJnLHEi9eBuH8LVPgdTeqQuF8j+iPQREg/tff7alsuHftqt7yDm
i6MbuthGzSytEQK7hV8oseVK2lXTA1UuTNLJ55VZY6BM2OBwis47NRY6v4nVDKJsK7SKNaSxpQ4+
vTKC6XYYiy1Jv4awp25my5CbGDsRoxsMBpoLUjTbOZbeY8lVgh3ZtikFFuYQi57DHB+7UEEgMF7j
gumjTcB9fFgsWMqf3YCxLKH5qLyxud3ozkhDT8ReUuQ1ta2coKwbLSNHPAO7kLFOd7vSCrmk7YbR
khKI0mOkDOKZ/rIhTm1NrASFwg9TM9L/G6BoKHt1qqZnXxxOwG1wzzNAEe3TC8kwxR0tWGz1Sw2B
sKQ1WcXnXsJnhQ3EcR14n71z1dMEnegNcu2idxCGY7qMdSKfscbml+KCGIriG7eFpcHM2nP7VFyj
vBpyVaT7Z4RP9M2hP4hjO+2F1zLYjdW04vRAD4L2A2IBricyvPrHkhT8QrlyPZ7QjgI0U0YkwQiV
7DRCG8BM8YIvHW/TtJQde4phXpzGnNoOkmmb61nx7LOzBbivmqLV84kRAci09duId/Xqna/4Am1L
w2LLXAlJF+KD1cTGSFWtKli8gjcd9YZLePE7x07UQzjPl3hD3D+pOavzEsx71p+MpJiri2FEeDxy
kaXY0gAtIRGPwZCR4b35qx2KASOccnrYO0C9xJfufu6OshUqmGDOxlOHNWkq8TFsIjatjEb0BjoM
Z/6HqBvwAW1TU3BbeHLv0cJG809J4ETrCYnaI0Imoo+6VZv8q/jITE4ylWrPERo2R32Ml3WU/M2N
APfBAt5JV4RkcEOY212bC6etzafi70uQxvJKHdYAUNK3ZaIN9PNZc8/O+V04+UVDR0ix1ly12c0h
QGimg1Y3lEjeJts6xqEe2y+1VHXKBkJNDRZS7yDnjcdwtrSyd1YomBDVARYMXR6sv0JzNQgVtqvP
K/gt+d1/NX/wOGmzTn9ly855TBd5WOViWuox+J2TA4Npw5TNRP4NorTKCKslYKUfe4AayesFHIie
PhpPIxyCF17EOGmT5rOWCaRWgMmx4KJOpIsVk/OOL1A/vLHyOVq1Jpl9l23qMxT7qJNDUwymD1/l
JCsXWDAjOGPXcVj0/9XBliINdyNPzHCjVbfl1K/18nFNYJEqZDLTXVzOuC47I9/rkQ9rM9DeeMLL
c4iixvN5KKMseJMhGzmorpUv8BJrRW1gJUXlfo0dpylyrzEZaFlc1FCHpgp14f95EUry0kCo9Jox
TqKNkO/h45OiptzGRrVoh4chLjPt5Hqqh5J64xJAGdclMMrar+UPRAf5l8s9QcqsplTQ4eO15mv4
s4IHyA49d6gvZPxHCUa5O3DRVAYSqb3DwqlErAx5j4GCjust6RBsAMBxmjQ5o1nzmmN3k8Q5cFr4
u/egB8kCuZsd4z+POqOpU1OqhBR4ONanTRz/SGUKgCWwVabP2BGLTW0B+hGa+3iBFsqPnM4fKKnU
E7Q2udk9ExsHaMgRyNSrrCNN0WBMfLOtfYzcDAL+YiisXeLc7As5x3BEmtshHhc9SnGKIfK4uL1j
Rf4fnuojWE52/Y8+DM6IH4DMTVVl4Pb7wCQGLxjGZlgY1YaKmgXhl+Xs/QVDBWqQjM9D5ATSBnTd
Fc8dtbaS5bVvxPXOFie8HNwMVkAahx5qnJD9aD6uNB/AexR3flRx0CyGDtYuI1IPA/M3/76ylyZ0
R+Ja0R0qHluvEc1Q0kjdGXNnu99NYY2MfLUBDAYXWtmVjmKCzojjdmPmSXCxv2ddwZx67E/+5BLG
Oslx4cTPO4XWSLoo711A+DQeo9bkznv5eiamArA2u3JoqauhlGHD31rGbkI4wD6zBMAwPmiHhlbE
x/yZRtyqtQ2naLuCJqCmDyHjulsU6UCFFfWd6V0jQKsUUBM7cCD3WJ8Sll+l9gbOCXxMzwmF6X8f
AnO0rE48B/dbp8NRDW7sT94VoNnmu0D6O+0V1lrTE8btr52G4G3aQwQUqcYomDJ1HA2EmcfogjFv
Q3C4ymDR1IU4XFEOTv9tJdJU9vNbajBWQU5BQ65AIKLF4muz9Q2FaKBHLSoekMpqR1uwK1bXL36R
NebT0IdxJs7vT7w5NwZ8hdXT+5r2o69rgiDp5tC9ATc1A64gwDNYUOf9woG5xy594LrrKGV5yFou
VuUdpio7SeMDbecpeUOuCZ4CPaKEdik6b1HIY4V/kWWfriSTqQtxU8iXZ0Zdk6/zVFS4b6XfEn+N
hP87aRI/SAzTdBxwnKyP5/F5Klle9ENr+wjes+wfhgd+NvmDuni4N9YOi3+VF4HCA+ZHVIh5F/i6
sArksUh5lKbtWVnPn4UUPvvL3gnq7kLDHmQrsjtbAM5XYue98+yJ2J3mmfOm04BrsifsDiM8nc2q
zp2cqO3NzerQDTB6+LWSEL+WlgU5pvhEIdq872E/bzsretG74Nm4i2w7RsJQyTjKqra2Y4MXMDDg
iu4yiIAcy5MTt5lF5nNREUxMJwM9PDx7YLPXnkzID5s0b97nTVpm2JwigRAQRQS51oO8sy7M9nYh
oTjYaHvp4uiDDs43WrCKwD9o1tz2jenfoAumutqlJd8sOyBPfbzE6oC7qPpDByyiS8xko8blqWK2
RBCCJtmK90xce2Qd/LLBn0JL8OZnezBV8Gu9JRU4CxMMEynhLfjOoX//bzSU+kLrkfq8cVHoTBVX
5OWJST1A1y1rbYMNgwfEHPDfc99hcdTFKx29E/wguN9yjXUl/0VY+daN9NXWy1xGHn7YRk4BttLt
8WEdgJ4k6aPgAyW0JqNYDQ0zbMMtPkebpmWLT3VyGf32PNtPRDneh/g3SAx51kMTbGOWrDcbhtd1
skSIntt53o3Ppo6DcGrR9Gr22ML/i0uOPK3E5ZGI45Ja8kB+FTaor8VzvYaohAgSStvOLujuVe3N
XMO1GTBRN7KsqDFyNP9LmqhmnVeJQzpAuJGBPbv0xtbWiEgynZCCMRlfjKeWiQhibLNDJM5wl1Qj
XINLsG9/z/whdNM6M46o+ceGXAl3IIOVlskgMYlzsLvdYEa7C7dZraFzPIrguUsmw9yIV9BR+aPn
Z0LirLjuKXlW8k/h834G+hR3g4cu3HSmvAu3UFWOFHklG3aL3z2vnWQ118nOglRbgS2dGsf2Jlaq
sMXECEBKcWm2QjTYdYXFXVAvk6EfobIFgAAgAJyTlhYhhO1iQ6W2nzmdTzAUsYoc25SH+AE+T6Ft
BlpJM5jsCH+T6R7YdnRtkhraS+PtEBIzGhS4Vqg9Rm5wFX6HvalcP1TeThaL1a9yLOva9U0MD3C1
8xcEbp6Y5DDYkG2txrKEn0VdgAoaO/IJukioe5rkFdnGY6VRZmAKnksjA1tuE+b+kSyptK0sMjXj
QvCTCDlj4gwVRIC/Dl023dDyhic0tQZ99aZh8aFEJizw5mT2MBySK2aRTtWLjtaL4hLDGOUzNO7j
4MJayYZc+L16TlcyNeTzgBVB9t0/JZE/Hi5i8wO8TU5GiCAH5OLbiItmG5sskDgVdyaefal3ykzO
922pxusBvAaw88qfYY9P3sEpX9473zi1sLqFwyPypw/vriw4HfKQJ1ZudQWQ+m8rIAwEcnLuEsuX
YwavMlZl6YhdDBwNWv21k/d9i0pomNtFNn2dgbwc8XrLQkxMi1V1WJGA4NsWBEkMVuYsNsn17w7c
3BH2HOUgK4yiUZPvoKl+CO2ivwxWQAhslohOAGs7a/U+Qskd+GKbLsUhQ7Hb2AOQTElVzEcQKBVQ
cX28wRx6DQXUbuyGCiJhmZUh74T/jPkDo2xeSv8NIy1Kxhmqt+DBdTy5qk7AXEh6Uo/+5X99j61s
yTHKnIRVv2YHnWmTF7qXjevGL4yBeCw565M5WWedQgJvRL3uE3oDVB0uQGbDlI3DI2QgxNAgj6pE
gK3Ir+2btZfcab37JIGZR29SM1aI0L5IjUuFfmsfKFcMeHbPFkV8q3ZhCXl3dvM7cOkWhptqtdPn
t6LCpbYjpYGFzo2GZiT/s2cacbpPfPZdQxQP3WWYyjjoTMPrk9PilzhDbP8S0XjmG+erCaWSm7pU
6v4/QPJ3cnai4PQ8kUyvRtghNyIb8DzmCkhemjcQdsEl/aRzixUe6xpGx7zYcabY+H9RQWKwqPRs
HUmWPwrqnrt83WIaJdBU4sqVEDD0XwSLsXu6/dkkoCe3rciFnikSP/+hZ9qrDpNMRracIK+jNhSu
y0p3a/YehBJRYcX5wTQok38i1I/CeP1OEj5EeeUAdYHpG54KSWDcZc7C451UiGFjJhaTMRiBZkwM
CMV2+uUXOBk44+Mwd/tGrHSJgGmM3dFTWKwXzd0FOATgeX4aOhr8O/YvYC8fXm0t/7edyQdk/IvW
LZV+BbmExR+89L5rM2eDv6OzQvSi7IRZRyvGTuVHNUyN2FNf2vhzJqA6kF5BhEiZJDJDRaDYFn25
19P3w3DOjCX4XuW153znaBLTDRujnsUKT2+raqavD+NnUyWrM2ITjn1amsLXcUuy9jJRYQ7gaYfN
1GOXOlvMUaSEEJqOJt5vimb9CN07GCgCWJ8PgubX/gRmbZDJcpPaNrDKzpiWbu9BzzfCJPkMt98r
/My8rtAUdSr3bp9gz154EJyV7zGQcg0y9wSOkJ6HIpssvxEhqTX1YwnWUaLiKklQnY1FK51SECiZ
0PuFpP2AsfTVGT5Yx4JLb9lDckednHEPM3iYjYuseD4IvWT8LzxSMGIv9Lj+Qxa7K1TW6zLDA0ST
+PAxrpMkBDIDi2jqNgSZ74F+SOFtVLlfYOZL49p66BAxIV121p0/KTN45nTDxz1hiay/s2MxYtw0
WwUGp9sZaupU3Sv0MDNNw19yNN0rdqpBKmwRQipFatWi8UWDCh5L+4uHewUIIgiUPAvv0wif9kha
b8NBLMSWzKz/Klv2Fwvz9IuV8X6v3WwYmLO9NfqxHKbZ2lLlpTkbSrMmxdC68ltxLAojMIfr2mD8
pAIg0bLnMbeZhOUOThTLr5zuzkreKiM5Nxokfu1jt7Lq4VibfABjIHTGyNhkEjMtsQQWKEup1W3h
RKxZeSPUKtwWwF4ENHzCV2un6ImEZ25FGEIYn+1zbcsd6WzcMvql6HYYRpAVNsXSiMRRoE6Yt/b3
EObDcRBOO8N5Q4RAJvVJA7V/ArRV1DGixDuY3LSysHgSMqtpGcxohsEODPn0DPdTfI7Z9uYOaqRS
SBev/mgc/nwzJANVIh18JnntGu3NbxCk9QXalHo+AouabRbj5WLvzkgOTEsRx/swxi3kwxMKVixa
Ke2dudaYh2keWizzTnToDUTBGBPzVraUDWed1ppb8y3TN7wKey96zQXvNUQrMl1RNy4W7XEYyzFm
o7FxxuUQNYbG8U9WdNxQlKLNU1lUI1dXcm2YgOlsu4Em6Lfh/PsZxb0ugt59GwY99NNd8oclI3v6
IRuwQuVre06RtIFY4VY02/DUeyJVboASu21DDJodlVN98qpwW+1u8T974Zv0Cdck+RTXsUi+NBrr
zdNpjKeyE29aPXtQchV8dryJ4gCtZeSn9QB1H1BpS8MLugmloQ+7DmxhKrHrliYCDWGlguT6S8VA
7wFcX9B35YO32xs/9k0c7w3QdUEVw37FUsqh8VScBFMeEYRstMWvVWgD+tMkyARhyiVfwiXFySWy
JDckXCB3zrdIIdeKSuEGlard1CDVGCWTqDTJFaUbrWH4KnnS4jXI80MS3C1LMPksY0oCOIFzC4yl
MJN1DyirxgnuA5hIL8doRkiq60V9Ge1vDEr5ivq8K23uZgU1wpWwRd6qn9Tomm9uPgy1aIL6delt
8uXd4oqiE5NsxnqxaYH1YIL8ylJe6zakUGOr2avoD/gBEEFmhEHW317mH1tL15c54mgVI6AwRsIg
G7agKd6kaaqiMSd5tFX6BHx4YvOJ209HXFnuuie1RezPjsGUcNun25BZ3kFDVShS51ssiWYsVm7c
AlBobGcBwakrwJM9ycnO2RuJjoMMXve8cfgN4AgX9DjI+UEpTBze30BTL+of7gnPg4WpE/9wyh5S
ZzdNVmWrKdlhzXBBDNrWVtHkgpsbM8f4Rl1ADA7GuHlrHOT/o8JvuWU+92EqwBm1liLCJVjalcmQ
CVYlKQtHtvIdlIK1tbwsN16yUS/2coy+t3AF5CNuCW4SXxWSCsSkPDChr+EPkE/GX8twBbLhdOHl
4shtv1iKFkmarx3/vCTM82eno6VV55QZbxHnKbvaiZNbcbcrqiYD+8ZqotXUBDT6lfg/fUZpFCdQ
LBPbzRjHBvS/N+w9GboATIGQZC9taNkq0rMehd4iBDcgjvPy2oeWPDFDJgsdDmllkOI9ce9vLzHN
1tnu2oMDkLx63VKos3ZHmjphvg3Ebf+zH88JurWicaJ25ZS+uhDpVxDvSNv0MTbUvE7I3aGMw76M
0ONFsEN8wIoDS8VIzjSPxA4F8RttO90qXvYiZEn4PeQu+OPpNa4XLdGb2KNEVnY5OLiFCLgeK7p8
82anO453l/ijDoBP5L/k7dwhDeAqMi6dwjN0W1FdVbZz+9S3o7YavmJou/6HxCUWIypjKhYEPV8U
mFL/YKX2PSGDJ7rMdwVSiaiaaFc4bDOqfqjBdJKkedgpQDyn9KnPHS3+8ek3iMbZgSX8f07Gp6WR
ZJD1oRzq2EXCrWCexjMMYpVRLjLxz+RrQTL8ana76GyYNFyOaekCHmCuZUBkAuq/EvxwjZTQ38TB
vJ3W9xsU463hW6iHHSethuLU8m0icVz97metWjf0Gd4b3B/0GkFsKjPRkPOk8ePJFdIsAH7mpNg+
mbGNNk+Z8qqEPndBLBT4X/3fnd4Nb1efq+1pC1Yoo86wmWmeMhXgVH5YzscXDFGB95sowGNb/13e
Qz5NpphxuU8T6Qh1k7Ywaw2jhAEvS33HXBBse+AEoNnj+/sevsT5Hk2MAefhz2JhA7YSRQAlgEK3
owiqygwxwhJzOObQgtIVp3jWJgq5Vk2blJZXubYbAyfzNARftLkkgh4ZyMti21lTbs8EiviSUcKy
fIERmXtA62049abdui69luHULgM74NhtEZWENWkLla4oRscpsHNRwgv9k49esKVn4KnKGFIJNm8L
Ib/1DQeYy4yoPe9mKwrAqYs8eeLo2NUSQO/576lhd+VIr0o82xw7YbHesWvEBRG2GtBAHa1BOEO4
7E2ZurtioYOv3fWW95NFVOUjl4JWZDMCqx3YbsH0puygxm4ouc8hQ9IXdcDiVXdN2f0oKva/iBZR
os/h+P2BK59V3XZCrKRAjUhy8mdYnSWCcmIky8y/9djtvBZUqorhM5odk+yzrZyad1AXUgZFb5+7
D9gLTGwKg4jNE7TUAW1da6w8yf0BuEfDmQB9sd5DNdW4O8etX4lDFpo9h87LrT8kfCKds9/CtDzs
x4r+Ffr2uBS9HxBqq+CvlO/WKmpORRFhmnEoWkldklYkzrF2QSrmmOGoKWiIs+dDTn0lTzN56+V0
53vnxBSzxKQCIvpGJlwTqte2UtbGFC1/V+x3lnbJk/zFzZp1CzK9ITZcJDoQf5e1KlfUawFk3HOx
UclN2kChpaJCiKuCNGLC5AimvYI8nCi2LWfgCyJ2lwH6GiSrT16f+KDZ1ow47K0qKFLnzyuScewh
vNSIueVKfLAaixjl7+PEkQsj66NAk8f0d0XCT2y1vuk/hrj23LGBf6RfLmqNz1TZkJ/pjiSNayip
YkeIFf0QZFjKPNRteIwUvOLqz0pav45JtcfOhwZ4Dletedffs6zrTlGwIS29XFWgrUeb6wlUFGMS
zYFi6tvfXA9E/idTjDqPrtSQXMWRJ4ZLLSNWCviGP3KHXzt78fK4vQUHBOx9Gfqht0xLo+uDtYeR
N+oqXr7mk/tsgU+Wb5HTQpP4DCRz8k6Mjwcq6jHdH/AD9zn0V7cwrgpQwqCsk4Sam99vrQwJLrZ0
79aULN/pOWh/FwxehE9GDTHOGDYP9Zuw1/QgVvPwXSI5Q4rlMxYg8RdwAZJ7TNxOlRD6G3bE3Vrl
PY4lilzzAsi9XRFj1dVDVvNDfSmwhbyYFxeL7cntt2q7iti5bWQyadCI21JDGK1pQ6mADHtizb1P
ZevnERiE1w7gKNcZAAOVhJffSvYcJ2ksr/XB/Kdomt5H/74KChtwI7t78us2BzKBR5feTQ4n74YW
2ebTTX/uxE2Va78/u/kXicsS/rlmF8fvPyBq7KN5yA+YEJM5m0XlAkJ7NSvP/Sc0SLkAfCW74dbt
LmqAljbOyEepBDyQxe+Y/wUpMT6E9R1YPOhLz5xTPrxGZGg0ckfjLkd/uAjyVyK4jqmmSxy0QxbB
Q7Q+pP6llD/4wrL+LD0+iW3yXcdqxgcOkB/B+KQ8fjgbZbJuRsW5Mf2i7le/jF1Hvh6ZEh6E9WE1
/DB35SwqUtYIyk40bXnzuERus1ZnBAuCv3wfBJO6wpuZowHV6XxiodkOHRS7/NESqMjDOeuKyGur
O+77m3wxBo2c0A78qdzWrQXBJ4/zaOVu8A7V3tyGyY93YGkEaSMtcuqbpIMPSh8/vQ38vuMvHLiy
WJO+Fn9VgHzcuM9bRI6OtK0Kj7V7ciKxHx29bJgUujRaufY7W9+p1Y5ji7W5Ti++CUs2AhLJqajH
v4ZMyzPGri4tfwYiMalo+85yqDBOtrGidwjBO9BtmHoX9mQsHOqFpeZw9tMCaQ5L2KkPV6EdXEEC
et75b1g+q4avRdI2EwJ+tUzzpxnAgT3ytcl4HupqR28EG3l/M8l8e3+/S7AGOpp83yzNjByb0zXH
mTakI2DJPSQDCOyvDI2jkq8op+nJAZYWJRj1gx5008OogG0VdLLwIVtCmwclz3okwtO8ewCsAWmF
LyDuTNVGi6jvbAESwUF25gsIBRdwCDm6SAyXTIPYDGzWZvw8xrrbZA5teT29lMw31OwkZEbiTih8
2H0PDmjWQOSp2G9Q6gyP4GfRdeOyljB0IamWGkOpqWyc4w1CSJU4//H9EuUWqaPaOCy1ZGPv8Hhd
oJjUc2+pOcc/pBYc1mwCDUTJIuozEDBs8v2sgiz+Jrq6mFVj1W55VYwGCUVgu64tW6SAZLE/o1Hw
26Xjr4yxnU5SiecIm8bsPjaYghR9k7fFFjuwDhzJiNryZ5UT+sW7LCeeqpLRW11eRWxgaOhLTGKz
ib62LgcBKvT5wNDoYPU2ZV5WcrgwHxVlGZ2FWxR5cgacozgpwZrqd+1v8lHFZ2EagqVeo6bdly9m
uNdYJNuxtjYBb6lalGfWJO0bc3NyJBHSV/cpbSbruFSNrSc4Hlo7dj/EnfDtwBlUL2Jmwxwiu3d0
dT3DxItVSe0awIXu2E2dM+ztJmgEkk1HN7tiDk+jLqVQuG2lum7gFWDFTZuIW6b5aoRVlbZUzf6d
B7L/YEWsx18NPKmRtGLX0QlReg+rTGIXRhkMZCjChgqoxnRudTCvvL7YXo+40POKiG8X7kUGOuZD
R7toDwICDyJgP2NFcNp6a4ntQzSnny3qTDCafGGJSeQyBsVbMlVWjfqOOCOAK2FyNwGUMz+kOb18
LA8hn7qdHX4W8j60GEO0OUX8WNkIEVSthoeMSv3iTBaW6SeLisX+wR3OirwdY+t26oUt7/t9vavN
SFU6LQVBm7CKq/dbEoXJP97+JBEgNfpY/jSCivDhEJGrZbLyWGLXTfAk+E0O78N4uit7yTtn4+3b
i+ZogQZjN61zodrKDetVIi0y5IM7L5DA9ewWQFk33HslIYrwxEIcLwS2B/4yVusVBh6zE8wU6bqF
oZXexOOneT9kebMKEZjvX+bhPvs9wt+0FeaVP/LfrKcf65gjbz7MvaQ2PkjMcxC2IKHMe5agj3kA
c2Ie5dqXaQ5vfCxhPbu2UGNU9yV4+WTr6IHnLu3qhBpZz8cqWGN0KCjRE7YQok29LgBjLaHEySyG
pk72om8cMUXt85Cwgu1ATpy79A+EJH/f7Y6ZYyZwW2fvDxXwMCv4kp7zwOZfnvrgFuB5yn27X7hH
ormnsEQZfZYIuSvj8o5eoE6hopHmzCMIZSqGs2JvMtonmrEWkMe6JORBHur805YCP/lHL839rfkM
ea2BcKOqMZupMUwdeHXCvFz0+gIHuNyuAi6l6ZN2t57VRxArD4sl42yrNFgB7JCIgDqze1t/JFLI
bH+eMJ3kX1y7m4PI5RwDH56BJUvZlcIQyj54o0WJAWcd+NhLcJNssTJnaAwHpbglBlXFyhT+A0AM
kUYxxYsBxdog45N7OcVx0+1JjKIl6IHqHKVaW+XFNtBdDXwTFpA+MHZVXnuSJLU4Fes8Ild45JJ9
JIxoPvqaBTnFtGfda/5ICXZ1AI5yXS2voj3SfPmuOPgmho8kfZxD4lCvOp46VFQUeGIZvaEG2izA
fEfgLUBnwjIb0flf/9tx5RNJUAMiDX8SmsM94SFEgQ5v+p2UXVfk2vlbHLvzO4LQ7AVN8bj9khCP
2dYDuEtW4gVEc4ky6DeJQkqsi9QcsN5vdeUf2In//XGRAnLIaGgwVHb3iQtUm6mFLYgzrXwPl9wY
pnWYAVX9MHP4SfwjlMv8zIyPE6iZZ2VpsV949pqPfJiowOBTloaOL3s6vIY7rnjqrXBMNJ87JrEB
Q+S+ZpVAyAarTGcSkCM3LrbkBLCOc/i1mmZl87X20VmOfi6+c7IdDadG6keV1iqwjkFNFuvSqIO4
fa/hOudxyFiWTolDU0uqoiT4JQw9juvyBbnt4kKhXmP/P+k+bfyrH8V0OoGwZYTp9g4hIzJtSd73
qOCLQXxV6I/gr8l54r3qbEcmfevzZHeXVW8Z8T/G6AO044RPLK0nlZWRK5rgv7kBOhj0SFQ7ijcg
btkoUT0D0ndOh/qXOpXvNlLtLuH/sQgXSFsEBmKpv6GvWBDc0JR/XHuTMSIh2satJhry74qmp3aO
DmBf2nk9lMiHuQ9idqUSEktPjv//vmoMU4JRgHipKpvm9gIUG+9bQ13eTSBc4DPwbAUYqMqFYbIA
70y3pBGtoCD/CKs2G9ghsiNpk+wiVtT51R1uSSDpAU0msg/mrJZu3TTBvFw8uFgHvZFBKCP3ccrl
Vx6ZwsFSe13l4gM/ihZx5xV4Ibhv2ccbI5909DV+VbgPTTE6aCJmIeMIziJKLu//AzfUA6vhe5Wm
KlufsntmFRt2WssNyIYif6zwwIOle5PlW7ayMczgoF6OMcRcj5w5XNoeTNNHBqBwyAk/Exc7g3Ho
SyT3gJvBYZ3eQKBlSBRF8UQC0SYBEnFxPsI8WVIjfYcpEm0Z5hoyMNy1XM9SfTkAolntlSPckhi0
AbL5Dc3FQOwpbxCcmI0LN+Qpn2b2n0A5oUIV3eQgmp+yALf//kNgOTEVBgXekxRDYV+ky42fgOJz
92FYmhy9U0i7FmhftHuDHOFM1OC24osQ4F0+/BAWPkhiZJvXaA0F0zNA6XpVKeX0I0fbgh4RW+25
3vcilKa20b2OYkhvTRlhIgx5U7q5T399s5Hhi4zmCeMJ1X0QgNFaA80S4e0FccJBTi1l8VYGCbZA
uwpY9vZGBvGyW9+9wuWTOCsM06gO3UCMO7djNn+BOqlPP9Px5cBk+mE5Utp3m20tglVdk+iA4wOO
5uKds+Fwop3eEWAkskVd8/Wzu3hiSISE2bByVQoWlca4/OqKqt97v0nbEX6ttyZh/eeWfVodwz4+
/paEy1VRBLY5D7cTpwU+EvVVh5hMrQS+35Nd4vZRFqeP6fVsi4FXAz3R3hFqrkZD/wQbna7+NIRu
GqWU8LvAWAkx8Px7nUs4sOS9MWByemvjlXpfXx3/WLsAtIKYYMrGqdQrr4AquT/UQ11cDNw2ylAA
ztm+HtwmxuNwEauZ6R+ducg+zUdtXSzoGYGPoC27JiJcPLmSopRkUWx00KcivJobKDrLfsDumT/j
8ue3P9UnWD0msYW0A4X4BYlH4nCRQF3doe7MMABvxnGugZUo0VmxyiCiL7p9CyYnBTYuibWLgqcx
iU/oJhJrYzU4Eoejturc07beELcKdAw42hb+mZTDkmQjTgtK8F4XfwKGj/wtCrSqA89W5g1Kqggn
IoHp/Elp9nzlIcAbLfgHLQbM9mg2nvflT0emuc52RnNBNdmaC+l0yw1o8M2wUiXBaM11PGbbDCmF
L3cLfRdkDIg76jhPgsfiDiQMB5Tnpochevuv11ENehdU+1r06SxRF2PDJPW6Fy+cmhleHw5emGTC
VY9IjI1Q2wwM956BacDgUTTtL3hS7TUzE6SHGUkR3KFj9dTaHnFhcnmoBRlN66CtRN5VenpZtFH1
d5TS0HH4+rdW8pkBNF/zVsHLipEwD0bQ+dcNkAbfN0l9zmlNInoVfZV9t2reru456riQO3+TdoYI
stv3Z1vbyVMgnOf9n2eLxFLV1RVDoqdDf2KmTx6Nl1xsBFL5a7RwB78nP3D/bzTBFXlI4LO7UTSp
ynsUJq5kRwy7U90v4Z8yWUqCev9OIA7rzERhl+8eQ0mzdx8JdThZUtFYPtLZWlpWQcE6LFdjTgoA
eilh+MuivozWciVhQm2uoAZcmaRxExvfQTnkQ1ViTLBC8/06F/RAdWyNZnmE6wwj3Mm5NuSJdDCt
qet6OVhYKs+XCzMVT06f4/R8+Vti/dUxZQYcKlUq9Dv5Lj8+b4dDg1ExoNSseoBpfPVR2i3ls+Wz
FIwMKQnuEm1+/bJKh0WnSPDv3eaUh90sYaWqI+M2sDj3JnBZLE0UzzRjLF07ducYAgsMkomkyDCI
FVN9s1Ks6OfGAVh4V0izeSXJqbdxWS8VUcDj00juvFtf4T+/r+s02wUF4HhX6k9rTSHZknDafn59
2seYZvykkkCnWSrEWoSUb73MlwktwF7IEKp2eOSLiPSj2GJazEnmIsUrFRLFceTxy97+5tY4Xg88
YACWDRgklsFGIGawtt/Uw82Z9WZwHDMkzeWpSSHPExHg5p3tqRdN4xCwpa5KdE9ftZO2wAzSlR40
mmuPnheLJfwnJj2O52+VrWItWZRNQR9fKyI/sV5vEiHV41oeZor137itYFBtDytlE2mbRJ/vUKi3
GAd874eybRlDEwiMxnJcxn4idld6Iolj+8zEjqz9HqZA9eS4aTfdQST9wtApOI11GlG3lLK113Yo
UoVGGky2mTojY7fK3Jr+vBCQgpN78gXhoJMuk+LuzeizUMYOH9t1W9dmLhDRs4K8QuS4nrVAsvQG
ZATCOQ/RyWU8aCyw/b3RSmmuWkixySMooXxPfsyi+9nGrgduLhVxiWepr78aSDb6AhG7hLKTTC5o
/bYtfxCqkBeGAxEAltzBLhTAiv0lpUU4/BSjgXSNLm7dFLI7cSooX6thHtD7BdOhkeM61WbcQUYY
Q9qy4zsFu6WTxefeyL7WwIg8LdU2EWTkTJYQAcD8VpE4qDMt1w1GwJikXmfm2WAus711Z5hF0HPL
VGtVfgqvqDPaFDX87wua2HB2ykEL500GNWeOAZWFmuuHUW81LZo1vlTmYTt7dhLFDcsIWUYCpDas
8yzeQhZN4pYS1J26lyVjXVQInBwVqqomi26R5HkEdr7fqgksaKAEOizhYKErI3nsCc9j5tRHbMPP
CF8ERvFgqThAFrF9nmdVReFpJDNSbMwt2+FEZz3R9tVopk+a88+t4X3+ctMl0WqeHn+GRkjCvb0f
cP9aGs353XBybxgw4fDCNjCfxrdPyX/pAVFV9KYqGCyf9DSJnrohsU8OYSWpmCBnadorqtxjLP7W
18pKM13wkbSqWNQKFujZXkF5eTuEtcORU88eRL3VxeS6FXtNIvbgO60Rg9jT94/ltbEo+TNx/Kqe
9U0+0MQWnsMJSyqvXUVgLsSvaLBd8iH+JOoN5kV/qpjJewQ8Cjba2+zCFFcS3l255UauotEKkQL7
5BlACngUkU6WzElcV6tnQTWtGvFOvtRrbaX2/+QnEepSWI0V3IlXytL4mUYGTZV/35rgkvOEANkt
SJWSVOl6jTcZHYsNOdVkUEHmRDUZPwl7eMlRVu8tqWd9tAXyyXBBiAlMsFfv4u4I1kGtX9wWLpwR
9cvPGgFbWMtyhqsVwpkkoa7AYmN8NznsZwuF4zsIMuq6NHg/35zKvhAZ9OOt5+Wl2ZuXbazjKnDG
H3xG5EEhVL1XYywZ4pmDnF6uH6gXNBzWXKN81IWr2n30MuF6V5yUMxMUexRUCe8eJfxvkiQOyyZt
rx/Up4c2U8sxs5ZkfR8XabXO7kvBFmDSnfjnohMvXfpqTwe9hh+L3djjyrSLvZYzElQIirdm1f7u
Zb9N+QvIYBtmf+ztN0EEQqnpfm6MAffQkL8el1nJLSPulxdmv6LYxcgLF87I7Ginwk/EJoHEk1k0
hekFUUnP4fgBq/ezETxrYoYuZST+qxdtYzj5/eiJgb1ElcA502YVkzQR2rtcawJHzcF6tKxbc6PI
FyHCk1OEtvcLQ/c5o0rE9Ls1Ie1+UCJqYCYUWH6WTIksgTg410ebybkKIZanSrMsdLVzTPT4IWJW
YlLn4dcoE+7H+9u1xb5UMQDP9Dv+1Y7yXCq1o/grCVFMVfJjpQ5OfPPNGbZ54L3iMpiWx9PI66SV
Pdgaa03eIo6SsrHFfske+IS8reE+rzgnItK6jcG7lR2Q0LYX56IHkaLWHkDlkXqtES2mtqpbRsnv
Zm7hxQH2nWSYG7BeM5RXBpLTRB1AIKSqQvIbtaJaBtkV+a8dAQMbjas4/SkdUu0mvhvPhIdiX9ai
XXnismhMyeki0O3xnz6K5Rt/JxAB+1S2LcZ2vTtQbwODPOS01ITmPGisDLEYSg399Vhqq1X82p8W
HpE1rTKTdpmEOlssriTlYM0TQQYqAm+/BGr4hBgX2CWALdGgCFH3pMdxJ+R95Su1dmaRfazmMEPr
uYYCvQbnLQDaBNb9+0JtRhiXm34gnVt4oLEuAB+gxWzR8k4l65JpB9oWJ80Pj101t+vqBQM61Qn6
mrbSADtsC6MpZaHsH5pTOoE4XTx5MZYeRyo/BG+/q+6ncdsII7YAr/SD1mYITSyS3M178op4nRlQ
meire91p4yp5viQCD2ivD5DCwqH+QOpLDR/6AH3CPGFLd8KCklDhM7C4RqgN7G+4YVjGPPo0oJpt
HHWXt92HzVw1S5ib/nWstuG2TwGKm6UFKxkfvLvXZF5syAr9AIxQFYR3kpTjB7khGFgYAk6j1GDr
g5Ce+KdxM6n7ArxEfohS9t5C6mXhjZEI74JFAgi0/VYoSVTapwZ+eK96t9CK6Zx4b5RkJBEO55KG
fdtXagWVPAs9iZLDAdmmrJUJfruGwYB3vj6FfjQBTUHj6uHMZnjp6MvQSe+ddOeDgxl47h8n6Oks
GxJGFvHsbBYcjBHxILzgT7zBCbPZMBXy09YcK/XUzPBB91wK4TS5ShMfU5SiEe/GKcDXs8OiQyP7
5a4UEJ00OHxFR8x8OHkJJRp5ZM7umqSYPt2jwLW+0E+vhMPlpFs12zvVNctXYHhyHZMP8cJcmwVQ
CdyVRMPkLA+UEkTpeAucyOkmp0C+ev2pQuZtfLAZa86dnDhUndbohdfxOXY30N489Ot1GecYoZSf
g11T5s9YwIcBH7kTxBcHNJuSnSC3rH2tuX7Rkf0FH99h7WDeXjpxZYkowVykPc7vPSfz40cbkYe6
IzIjB46d5yJxsvFKOVnnamIWMcB7vWV9Jc/mmWxRipGzAtSYVafBeS7N+ql8C1LRkA4NBPEplR9s
U/+KnJjK16a8NzdKEm3bLILKaiXGJ5tlu65qGKNxteleN8i2ljdtAsROfRC6mDEGoeykhUaiXAdJ
P0myXsfIERomniLH97edGcGFwebIsAZg5Cj+3uN/YdKjsSOxlcsOua7yiRozqbfqqLuq5HGfA6xu
SbnztGekH1la46UTMW/GqPM6KNImngsObagHKqXI+u2uNVrIUF+3pzVoWbKNfL+Ds1ThNFoBKGHf
Irh7GYY35pkQY0HX99FodiPx+fQRPzeKWyb3dOd7ks1d2kfjijWIlWWhTOdBlV9Y3yJr/pt6YO8I
vaepCDsX93EH+UWEwU9FgnkVe0aJ3d1NMxcuzmOuWYjEyx3PEXn/P2p2Wfmx37ECulE1dgo2qlGd
AEBD/M9/Wy/ZtQM86eAwSkW1pBaFw4S+ME5NOlR1M0kehbmLAUnmZTIofNu82CsO7g/2XYAwjvrH
U+yJuJBVhByw+94pN7XH2Uh20xpX6humLoauVN8JOz9fKSTL5MNec40e4xhuW+OEx6V/3y08t/4r
lgDpEsTh4vjiXTaUxWxPm4B/zb/TYBcVHN6pSZP1t5yCgx0zUe6HljZlKBb1v3t3RWUz5YHW4VKj
/oKIMUJsJYfjp6vzOhUqaqc3vzLES9TrH0GPfkg58BkvcT97bXFjRYu7Eq2vIgwHICQ4aOE+Vafu
6ZXo1W+iJS5hiFgfJOJqE0zFb0hoSaiWZb6vdK8EJqdKdqzAhFIZWBBu5wMbM77tlZN02alu8H1s
u54DqawSVcF5tvbk8JmsXNYt+XfRd+Jh9Yc1mcpTJTvGMx0hEj1Y4B5Ta+ceVQIhdtpeQ4u2EXxr
jBAd1ohOdzl24V9heRkmYii+FWKX/5y9WdavDlMtjmlcKJgaJqaeUTtpduXqR9uF9YQ5h61Hck4v
yctKVb9Ig0CbVnO9Aiq1BsAnT1ubwE9kT3X/QFoRUIET/ALUdfw+YyeAPIh6GTcbcd2tj6EEOzSG
S6ms2tB/WwzmtTccNjDGfr6U87QlfKSvbn/xYBhtMZCsghUw0UL2ErLn2k+8thKH65a2blHe8Y1d
wr9/fr6vXEqaWJMcOyUkVTIM5nqgg2Y3vST7KniQDGR33SKOszlljgJLrNL6SLYa92W9U9gdMN6S
j/a9QX4mqXSr2KwNw49chppkHoH76KIe65AL87eoQ93Jii/UYlHS0ROoplUBW5NRJ7QU1vVmYUI6
AHYqo461GPMjVmX1bxwWjXh9uLcS5szb1P3kJQrqjQxXvowoYlOS9jr2S3byKAN9T1IRkKJ8B9Ji
+/sFrpQ5ZoBGaTdKPJSkut7Fr/QcVMfp7gZpGtnHNkzODFM8QuHOKfOh0oILdECrUV1Tzd2d3jUY
lRxA2QRBcdASe2p1ZZceO0/gfNJiTNWe9nGev7ZllNVgdAlau7MQpvuHD8vf64cdDkLRcySjvH6a
bnN16ht9+KIxCncFm1c3dUA8DsC5KMiVEGHWGf4sHkPpzAEy8TIEU/l8bdpF2cCbDxMDgHuHsm4d
JczvNfGjgOc7U3YF+dODJiEufEMfbBoFpVwKdHBF0PJ8b8x2DOFkWMRybTqoAJIXOvWPPLPMqVOW
3u+mdVIdp3+ujGuwXNwZYlM5hSqLR9Z2NF4UgFcigOlAcnv7P05OoEATQhKfub7knpmwnAiTNfeI
lne3bZLko3raHx7KxxznnsjNnTpd2mbspCDOxToz6yFQKA3q3K6RIvX0vmZ3aQjonjbOqtOySaWJ
W0RD82T2qwIo1jN7ann8Qj48pW/Y9XRiX5YdqU9xYiOvSc3pliaYuahbIiP7el5WDP/AMPphJSVw
v0VQeBQa/H6O5SUoktlxH3IYt3cOGVY4px9u+jPck3HVqiIr0cpOLSMS2wIItxY9bSPPdDLD6k1k
rHQlJRktOp0fAxJjH+lscRIIJe4dF/9WoJTklENrtNHK4yV5xm6sf+p3Id70WlFC5VGGj4YdQwUl
r+uEcWKpnF14fMK4y0hK8Xi7wybXg11uYDdvAk9fTx5rMNXzlBjOBqolum06c52Wbfe2UO4WwOe0
zo6BMVHyouzYs+Gzm9X3BmY2Gfrk8etX+N6n5n0leI3Eu/peHPeCktBP1qUWjqCTZ7ndTqW7Zl2P
0EoOJa+wpnmwqI0/yfvgPZof130GAYAXbgUrVHrZBRtxFI2thbpCKf6HSsB+GoKzSp0r84XBQcRR
1KV8aSUCpS8eaEToPW97T0TWzHURsdcS+T4aK+/L05uo0ps4NaPpwVDkieUfrVScrhAr91h/QOrc
F93C6gPjpVxkT7EFhDTn29u7axRkf8TCNRw8y3aSTrOqyKnNLEr3fOkmKTHGAaQQ3Se+n2lGiqY8
NE+m7j02YIPhXenRTl6WJbNyumqWGRQ7AZLnR6ocJ1L3aE5jQKMg+vZjpSNGtaICeP4FsLDV0qeM
BxFx+/g3xL0AXbliuVUixOMhIYFbOAHT/im6sGYQ+ht7/D/gT1tYFg3XJXpSSj/7PvdgotFk0x9r
isZVdq6ZoegRf7F4Y437f4PRswmmi6Rw5bOvMWAMHcLr89dh5xUmpsncLWCqlDLGk3bl2MeFgLhp
XPCReF5qYXB+rPGfbUjHttvHtRdwvg0yi09LtwpGuBiyymU/zO6V2pwkYB6JNiERN79DGubPrLnf
KGyujS9QyktgdPZeJGsYgJbx63CgU4JTRk+f4R3bktr4C+DlICc1D0c9ywvirxgWIhEHJ4gCI1ov
pr/tllWmigb3a/qYcLjSLuFZFUOhidGAwkMg5uRov8ZJJtnxy+6DfoGWC9uMzlvjniC+VCVjdo3T
BR8LVhJotfwIQAOa8wjkeM3/EQMdP4Nh5h5xCTLuhfZe9o/bo1fOYEIk7eaxPP916cbZ4CkM0u1d
jjHHLy57ZBSdyZ8XH/B+0bD2NMfvisGDpkWgVL+9r3hsWdTXXX1Ur04YWTi/ul+M8r+WyZA1J20x
GIHQm4ygD61aMfLr2zTL136SEtCv3U4cUGvTEA4TLjGCo2+bbfgpG0+0gcO7pQiy/rfw6nf9rIAs
ncvDiMhbfbfFjUt6Pfpsd3cnWEtMj+sDSGEx5ev8fnloLbBUWdfMuHFBu4/XPzlxbmDGss1HqEEg
IwidCIdpu4yCKo67ujPBVkB2ykcXcwNlxujUdcNtQCstmXTHVe/EASqyXhHIWoEfmzi5ttEDloZZ
DSNn3lH3vBOEzculka4Moz1JDsPacwsu0/k23ebI4g52xQUPqMDvmKSSCuoU+YiGpzw6EuL3TQ4t
5abkvEPKDcGc9YhX+Gw0CdyBxp+WzLHGnfdXMVgiOj6peOPk4yGQ98D8o+kZpRR9qNk8qDIRcktJ
QlJIkm8zQf3z7iMRtM34lpMNloiwekeOvqa0lD/tubdKk6OIRrj3piPTUP0jU5QaKWF25YQ544iW
E1HJ4u+V2WrSZu3OWZtxDXbYdN+l7lKFz3dpKXZzhv2Iv0LfRkE5mQ6CRu5HshOqUTBAHK66ehE0
lTWxV6YYncf+Of17Ozln+mFhNojLQr+k/pYQI+lyuuubkj0siyjRrMbjm+ZBFHQ9gRbQHZM765CF
T0Ci40DyU39kHWBP14MaDhbnVssOHP3JogmUPbI2J0w8vMIDW0ypEZ3u+t/Jvbak1lLwxqIMAFnB
m2dmAQcxo2Ob3GcjbAVA9BuM2JyBMtxuuUhQ1u+xAVh6+FN01tWo3s3/lnza6qSR7EhKSLFgb3DW
uzGk9X03uKXyBB0V34ThjExFEZkxS7CfoVCmYSVb9K4ye7UewcOkEv24z/L6U0o1RtlnhQWxiK8s
F3pbs8qvMRVFgdRXtMY7TvtaHATlkXI0nx5+E23nCt1yHAIl4zbE0l/waQtBV5N8QhL7gNeHfsBo
BCnUFL3zTU+Hoe/Ki8I8NVyXC9sKUmUwF/rw9Htmd6lA6oI/AK7708QnwRQdQBKrNudD1PNhIr0l
6SREG17ptCXij1zPKTkgRWsJIMfs2a5U8h7wyeIZcYd6uJCTM2sha4mn/mlUaSCaMKGmv1Cg3cA7
xEtRCMzGRr4+CZLFlPRQPhC28bKWyQaTky82GrMECkLuIHvxMgjcUN2hRosaXcMyQlEO3HK7SUId
IVd1sTZcbD8FV3anMJWie/cL+oetUqoAtapHaVjZaHPKfEdpLoP1qVs8UDS/8o4ZIGP5IV7ZULS6
4MXqX3r173K3Etr+0yanJNJijtmiSo68sOPc0s3GKFsQENoeC+RSzSCIwUd7/Rou3NbVnpqap3fh
K1W8U7JyAV6evpZfFAxPYrUOeqwtuLmxcbURYPsGRyzHuy50NsaafZ02oAMN0dQytppI0oRr63+I
dVuhCfiiWwZn4Bw1NF4az60hsBxLx9KuDJo+i3n/CHgFxeENBjsgpd9d035Yqy9U1M311GGKJZvk
RvM7HSX0KesWRY3zocOHT4Cuw7vK5om5K6dL2JsyZG7CYXOhtWHiQgl4JXpJ0MAXGciF6aiz4h05
d/kQHfT5kGxwouX2omPPwAOfbHzrFXDNUWSw58gFmn4N7OJ88U2cNpJAb7YcxMwZ/z5QAE3bA7BA
EGRyg2aNmsY4ZOUlGbm05Z6YmHN3Ixpvbe542SrtNVmOf8CmaLK5THBB5wzENX9RR+RFtZPbu7bK
7Dmh6wVAjJnOsGLvRL2aQq08h40yqgMeXAd7lUlO7FR+fnUKckjkA4rCFdLu833KSq90NrsTpK/Z
7MskaNNNOG63UcdTjvk9ahHFfpCN7glUVxGDpUKSs7immKQuW6RBJNn3WCENIQ10nR0osQr4ooGt
loj4Ut8EvqkAj09YGrQXT8IyspE51UtC5rKTx9BNTmvGHcJSain3OuDgZ/oCPSZQEmPYVuo7FaMX
U3/lt+9JHzyf1lKH1NQeF/DII0F8KptIRtPJMX92eusQ6nVJWmANDjv4oC9OvXfHoNsrzuXovszk
8/jDg7Tvc2lJ/Hz4QiLxtXepu06LGdTBRY6L19e2nu2DMCIg77CDw+/BHbiem/P1e6gPehFywZki
8qXTtKcuU8DDjf8QYtd1igZ33i20/h2U9X4uTxbSCFuLG46PdBkvgQ9+QdSz+12Nnh5ry7iFGxIF
fjfS4BT4BOqOC4halO17aETikoP2v1B1lPx/YuzVgPDYwbw7zEJ2AhdmbtRSAibKO33Oe+zq/pv1
YV0QN/UDuMlJC59h6gpLIZKCeoiYMcYyU6m1uyVRc4SJLfF3cLuy5hOJ0nri5qKHxgjDpjmxiXoV
hwN0B1ciw0JjwuAD2/9/4L+ouqRsgec9LTFFZMwl+jPm2fe3rKg0RiQ3U+OQ4SIdAcPQl+RyGc9s
EkYc3XrzkCowMTqGKqZ39xcCPozPj5xvgFLYn3rGjvbPWUycmNo5wBwHYTsjONEwaKEmxgJjbmKN
m5nNvThgKcI/IHJC1qHpKB56AaLnDiO1rrobCyKcjsZgDX3QlRrqSowt/y6PQtaapbVaKPYv4M45
4EppaNXARkSeIt0A65UfzTLqaw0ZqVuNyFIRWZQf3mZzNQDAKjdFrrL7Sge+xNnI5CT6/iulcYWs
/GQIYLk0FoIKz32ok+s6tLa4CUIK04GjG2D3sgavyzkgzE3zRsckvcc3lD1Q+uMwWXNiGS+5WQSw
7IDVAzeJv3RBmAMRSHVu0AJTfzUg4gq9dhE/+M0DhbmgyvZashsdzovZkAVm759os8PMjJwofFmH
rYBQ0ihBHqJTuN6xYhFJ/5M92PTBbkpY4c/jGqQHKfgMxZ2HNhiCDfb3dyHQPtV/rfY3HodOY0+r
LrB4w8NRMYCeJ9L5nF4khocGU7/6MZvIeNySeTrMe/hVvEBNEYgqkBzLLDjUV17NZSKyVU9WOS0i
6AZ5bJ5/MAyTu2jVh1KnAFY2ORycK7h2PZNMk5YcG5wkCXpHKEbKYP9tEv7hx0D+P49Bk9W5zEHg
R1ttHPXiFIcBCnui9zfWTRLkG6apLhgXfR4PTSgcojHRZjSKnMlT5T8+rK5Rgs3YG2vyiNbVqRdn
Ow+iPmy+1Tiy4ZA24P7Pm6syGdo4H9ExalzVMfmdCG1RYxW4pAdtTPWEmh6NA7RDnsxat1rQJVvT
5akWv0bIfgezuO3SJnMnV6RiQy+YbpjAaGX4KrCwCLg40KfqpHct+/8NtJDSSHQngHRgDpjk1wfO
1ZUlSqD8RffuXfJH2zHWPtiX5ENgrUveIOPExLeR6PvxuaCqVw90ELM/Cf1qj/lEV5ZNpd29cO4P
8GbPymSAEoA4/QzYj1Py/f5+hb5Mbw/6mg4AmT/2jQGcI/v7kYUsHIcmRKihIyNXKQZvb1wfsNWJ
TPkExABF40G6GgkN8nodseei7C7gm3m8fQ1a0yqyR24k5LN7jokCV3qevNRRp/VvITFq8DyOHFUU
vh5hLyNIrcjg+bcLaFyYpTALv0kFWnDD+vCo9IakHl7TnOwFqOPZrT9JY8PVwctoX0TFmZs0Cs3Y
TT0DCVbBKloT8hvhGaq0zura4/P9nP959LbLEohUigGWXXwxAg8x/Ae+WuihtNUzzRlHigcO1dSE
VYt6YKCOiS95/aHYksgHaZRrouG9XSU3O6Cmse+kEb6CeefOaX/XFLFrMtOX2RLoasHR8n2yYqrk
UDfoKbKykA34lbB8gkJPwRLw4OMZkO/5q7I8hGUaP0q4dAv2pwzWwGX+s9j+L0I5xDNAv0iB49WZ
Bn50XuWVgm61OM/bWyyh2BeGixKfKyH08ArkKAtUti/99AJ8UhRmDBojegn/pao8Vf4kN0Ndsu1d
zB81mW8r3es3q64vnph153wva+EAyJEtfuUDM66GbJpvIg0aQRV6KscplkgrWDzUaqsSAIqqtUED
5QR5tCNRrmV0QQ8eMYo2V1fWabpuqo0iKQvvF/xQ3ZwtfYChAcoCcZ3TIOFuqNAfSAyLRXPEVte2
QxAK8JXIS+yU7rGp4Pjb8C5GGbZSr7F/mf+J8kRAX8eiIvZ1EIdUbi2qIomxKJKeTPsJ449hsqBm
zk/fEMOW6f6r4LjrTTC4NVG8KwvvpxnPgcfIySifG6bf2kHHcJT4NhbpNzI3mpafdFluVFEWck4/
hUUDbJckykhZ8We6liMeWce9GWzIgCyiTVeNT5b2v5KJNgiaQGJ7n/on8DmfSjCgMcofmkfut/9P
wGpDQ/ZjY3THeUDoERlgKjI6EadqZN/SBnlbfUXxhfzYLjIBhaOJBjaYjqR8VEDiYkjW7UX4pgkq
88hnLnBzpSJ82gjhYix22lP2kqExIIH7/jbQrbcgNf1uW/EPqH6B1VsiF2q3xfNZA/GRpc0ZPRWh
z1XDg0QVXVzDNmb/gYFqoWCB2wukflrLq93j4/VrDjDDPza8Eo3Rljj+D5AK5ha0qrOpn+mVMzW8
ankxFA3Df1yNbKcXXwhAWSsu39k20fKfsGloxDs5Jakgej/zumul/tYA/CJG99eD4FOdpp5PE3BO
JBroIzW/2VSkxoUGk82uF893q6TDE731/cndg6/MvlGdEauvcynQUbkVBokMseSyoqkWbH1Q8H+H
z6cvY/nejTHBRMd0hrODzrdb8WA6+aUQ7eovdxnTPH32x7AN3l18uidsLzmTi3M0yK0j1ZHPNBV+
pOtbNPPTG1PoYBM5igZpQTSuQS5EQc3TW/UvhF0AAAAAVn8JEafhrBoAAdWzAYCQCEhV0vCxxGf7
AgAAAAAEWVo=
