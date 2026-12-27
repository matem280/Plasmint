#!/bin/bash
# A virtuális gép live rendszerében fut, rootként. Kimenet: soros port. A "MARK név" sorokra képernyőkép készül.
exec > /dev/ttyS0 2>&1
D=$(dirname "$(readlink -f "$0")")
mark() { echo "MARK $1"; sleep "${2:-4}"; }
U=$(id -nu 1000 2>/dev/null || id -nu 999)
P=$(pgrep -u "$U" -x 'plasmashell|cinnamon' | head -1)
as_user() {
    local e=()
    mapfile -d '' e < "/proc/$P/environ"
    runuser -u "$U" -- env -i "${e[@]}" "$@"
}

echo "== LIVE user=$U plasmashell=$P secureboot=$(mokutil --sb-state 2>&1 | head -1)"
grep -E '^(User|Session)' /etc/sddm.conf
tr '\0' '\n' < "/proc/$P/environ" | grep -E '^(XDG_SESSION_TYPE|XDG_CURRENT_DESKTOP)'
echo "== hibás szolgáltatások"; systemctl --failed --no-legend --plain
as_user systemctl --user --failed --no-legend --plain
echo "== összeomlások"; journalctl -b --no-pager | grep -iE 'segfault|dumped core|traps:' | head -20
echo "== dpkg"; dpkg --audit; ls /home/"$U"/Desktop
for f in /home/"$U"/Desktop/*.desktop; do echo "-- $f"; ls -l "$f"; grep -E "^(Exec|Icon|Name)=" "$f"; done
grep -rlE "Desktop.*live-installer|live-installer.desktop" /usr/share/initramfs-tools /etc/xdg /usr/lib/linuxmint /usr/bin /etc/skel 2>/dev/null
df -h / /cdrom; free -m
mark live-asztal

{ [ -e "$D/mint-kde-desktop.deb" ] || [ -e "$D/atalakit.sh" ]; } && GYORS=1
for app in ${GYORS:+mintwelcome} ${GYORS:-mintupdate mintinstall mintdrivers mintwelcome mintreport webapp-manager timeshift-launcher}; do
    [ "$app" = 1 ] && continue
    command -v "$app" > /dev/null || { echo "NINCS: $app"; continue; }
    as_user setsid "$app" > "/tmp/app-$app.log" 2>&1 < /dev/null &
    sleep 14
    mark "live-$app"
    echo "-- $app kimenete"; grep -vE 'dconf|Gtk-WARNING' "/tmp/app-$app.log" | tail -8
    pkill -u "$U" -f 'mintUpdate|mintinstall|mintdrivers|mintDrivers|mintwelcome|mintreport|mintReport|webapp-manager|timeshift' ; sleep 2
done
as_user setsid sudo live-installer > /tmp/li.log 2>&1 < /dev/null &
sleep 12; mark live-telepito
pkill -f live-installer/main.py; sleep 2

echo "== TELEPÍTÉS"
export LC_CTYPE=en_US.UTF-8
python3 -u -tt -OO "$D/telepit.py" > /tmp/telepit.log 2>&1
echo "telepítő rc=$?"
grep -vE '^(\(Reading|Unpacking|Preparing|Selecting|Processing)' /tmp/telepit.log | tail -150

echo "== az apt döntései"; grep -nE 'packages will be|packages were|upgraded, |^E:|^W:|^dpkg: error' /tmp/telepit.log
awk '/NEW packages will be installed|will be upgraded/{f=1} /upgraded, .*to remove/{f=0} f' /tmp/telepit.log | head -40
echo "== UTÓELLENŐRZÉS"
mkdir -p /m; mount /dev/vda2 /m && {
    ls /m/boot /m/home; cat /m/etc/default/keyboard /m/etc/default/locale; cat /m/etc/lightdm/lightdm.conf
    readlink /m/etc/systemd/system/display-manager.service
    for p in live-installer casper mint-kde-desktop plasma-desktop sddm mintinstall mintupdate cinnamon mint-y-icons mint-themes desktop-base mint-backgrounds-wallpapers plasma-workspace-wallpapers; do
        printf '%s: ' $p; chroot /m dpkg-query -W -f='${db:Status-Abbrev}\n' $p 2>/dev/null || echo nincs
    done
    chroot /m dpkg --audit
    echo "i386 csomagok: $(chroot /m dpkg-query -W -f='${Package}:${Architecture} ' | tr ' ' '\n' | grep -c ':i386')"
    install -d -o 1000 -g 1000 /m/home/proba/.config /m/home/proba/.config/autostart
    install -m 755 "$D/telepitett.sh" /m/opt/telepitett.sh
    printf '[Desktop Entry]\nType=Application\nName=proba\nExec=/opt/telepitett.sh\n' > /m/home/proba/.config/autostart/proba.desktop
    chown 1000:1000 /m/home/proba/.config/autostart/proba.desktop
    cp "$D/mint-kde-desktop.deb" "$D/atalakit.sh" /m/opt/ 2>/dev/null
    echo "== GRUB"; grep -E "^(menuentry|submenu)" /m/boot/grub/grub.cfg | cut -c1-90
    umount /m
}
sync
echo "MARK live-kesz"
sleep 3
systemctl poweroff
