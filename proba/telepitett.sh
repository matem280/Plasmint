#!/bin/bash
# A telepített rendszerben fut, belépés után, a felhasználó nevében.
exec > /dev/ttyS0 2>&1
mark() { echo "MARK $1"; sleep "${2:-4}"; }
sleep 25
if [ -e /opt/mint-kde-desktop.deb ] && [ ! -e /opt/frissitve ]; then
    mark regi-asztal
    grep -E '^(EDITION|GRUB_TITLE)' /etc/linuxmint/info; dpkg -l desktop-base mint-kde-desktop | tail -2
    echo "== FRISSÍTÉS"
    echo zebra | sudo -S sh -c 'DEBIAN_FRONTEND=noninteractive apt-get install -y /opt/mint-kde-desktop.deb; echo "apt rc=$?"; touch /opt/frissitve' 2>&1 | grep -vE '^(\(Reading|Get:)' | tail -60
    mark frissites-kesz 6
    echo zebra | sudo -S systemctl poweroff
    exit
fi
if [ -e /opt/atalakit.sh ] && [ ! -e /opt/atalakitva ]; then
    mark regi-asztal
    echo "asztal=$XDG_CURRENT_DESKTOP munkamenet=$XDG_SESSION_TYPE terminál=$(readlink -f /etc/alternatives/x-terminal-emulator)"
    echo "== NEMLEGES VÁLASZ"; { echo zebra; echo nem; } | sudo -S bash /opt/atalakit.sh --installed 2>&1 | tail -8
    echo zebra | sudo -S touch /opt/atalakitva
    echo zebra | sudo -S chmod 666 /dev/ttyS0
    echo "== ÁTALAKÍTÁS"; date
    setsid x-terminal-emulator -e bash -c 'echo zebra | sudo -S bash /opt/atalakit.sh --installed --yes; sleep 600' > /tmp/term.log 2>&1 < /dev/null &
    sleep 45; mark atalakitas-kozben
    # Közben "véletlenül" bezárul a terminál.
    pkill -f 'atalakit.sh --installed --yes'; pkill -x 'gnome-terminal-.*|velocitty'; sleep 5
    systemctl is-active mint-kde-convert
    for i in $(seq 240); do systemctl is-active -q mint-kde-convert || break; sleep 5; done
    date; ls -la /etc/sudoers.d /usr/sbin/policy-rc.d 2>&1 | tail -3
    grep -E '^==>|\[!\]|HIBA|^E:|^W:|dpkg: |upgraded, |rror' /var/log/mint-kde.log | cut -c1-300
    echo "-- a napló vége"; tail -25 /var/log/mint-kde.log | cut -c1-400
    mark atalakitas-utan 6
    mark atalakitas-kesz 5
    echo zebra | sudo -S systemctl poweroff || systemctl poweroff
    exit
fi
echo "== TELEPÍTETT RENDSZER"
env | grep -E '^(QT_|GTK_|XCURSOR|XDG_DATA|XDG_CONFIG)'; grep -hE 'theme' ~/.config/gtk-3.0/settings.ini ~/.gtkrc-2.0 2>/dev/null; gsettings get org.gnome.desktop.interface gtk-theme; gsettings get org.gnome.desktop.interface icon-theme
echo "bennmaradt: $(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | awk '$1=="ii"{print $2}' | grep -E '^(cinnamon|nemo|muffin|mint-|gnome-keyring|xapp|xed|xviewer|xreader)' | tr '\n' ' ')"
echo "asztali automatikus indítás: $(ls /etc/xdg/autostart | tr '\n' ' ')"
echo "munkamenet=$XDG_SESSION_TYPE asztal=$XDG_CURRENT_DESKTOP nyelv=$LANG"
echo "kiosztás: $(qdbus6 org.kde.keyboard /Layouts org.kde.KeyboardLayouts.getLayout 2>&1) / $(localectl status 2>&1 | tr '\n' ' ')"
echo "== hibás szolgáltatások"; systemctl --failed --no-legend --plain; systemctl --user --failed --no-legend --plain
echo "== összeomlások"; journalctl -b --no-pager 2>/dev/null | grep -iE 'segfault|dumped core|traps:' | head -20
echo "== panelhibák"; journalctl --user -b --no-pager | grep -iE 'kickofftabs|TypeError|ReferenceError|LayoutManager' | head -20
echo "== frissítéskezelő"; for p in $(pgrep -f mintUpdate.py); do tr '\0' ' ' < /proc/$p/cmdline; tr '\0' '\n' < /proc/$p/environ | grep GDK_BACKEND; done
systemctl --user status 'app-mintupdate@autostart.service' --no-pager 2>&1 | head -12
df -h /
mark telepitett-asztal
echo "== NÉV"; grep -E '^(EDITION|GRUB_TITLE)' /etc/linuxmint/info; grep -E '^(PRETTY|VARIANT|LOGO)' /etc/os-release; cat /etc/issue.net
echo zebra | sudo -S grep -E "^(menuentry|submenu)" /boot/grub/grub.cfg 2>/dev/null | cut -c1-90
echo "== csomagok"; dpkg -l desktop-base mint-themes mint-y-icons mint-artwork mint-kde-desktop 2>/dev/null | grep -E '^[a-z]'; ls /usr/share/themes /usr/share/wallpapers | tr '\n' '|'; echo
echo "indítókép: $(readlink -f /etc/alternatives/default.plymouth)"
echo "== TÁLCA"; W="gdbus call --session --dest org.kde.StatusNotifierWatcher --object-path /StatusNotifierWatcher --method org.freedesktop.DBus.Properties.Get org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems"; $W
plasma-apply-lookandfeel -a org.kde.breezedark.desktop; sleep 6; mark telepitett-sotet
for i in $($W | grep -oE 'org.kde.StatusNotifierItem-[0-9]+-1' | sort -u); do
    echo "$i $(gdbus call --session --dest $i --object-path /StatusNotifierItem --method org.freedesktop.DBus.Properties.Get org.kde.StatusNotifierItem IconName)"
    timeout 10 gdbus call --session --dest $i --object-path /StatusNotifierItem --method org.kde.StatusNotifierItem.Activate 10 10; sleep 6
done
mark telepitett-talca-ablakok
pkill -f 'mintreport/app.py'; pkill -f '^mintreport$'
plasma-apply-lookandfeel -a org.kde.breeze.desktop; sleep 4
echo "MARK MENU"; sleep 14
for app in mintwelcome "systemsettings kcm_about-distro" "systemsettings kcm_wallpaper" mintinstall dolphin firefox; do
    setsid $app > "/tmp/app-${app##* }.log" 2>&1 < /dev/null &
    sleep 12
    mark "telepitett-${app##* }"
    echo "-- $app"; grep -vE 'dconf|Gtk-WARNING' "/tmp/app-${app##* }.log" | tail -5
    pkill -x "${app%% *}"; pkill -f "mintinstall.py|mintwelcome.py"; sleep 1
done
echo "MARK telepitett-kesz"
