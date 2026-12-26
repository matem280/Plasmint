#!/bin/bash
# A telepített rendszerben fut, belépés után, a felhasználó nevében.
exec > /dev/ttyS0 2>&1
mark() { echo "MARK $1"; sleep "${2:-4}"; }
sleep 25
echo "== TELEPÍTETT RENDSZER"
echo "munkamenet=$XDG_SESSION_TYPE asztal=$XDG_CURRENT_DESKTOP nyelv=$LANG"
echo "kiosztás: $(qdbus6 org.kde.keyboard /Layouts org.kde.KeyboardLayouts.getLayout 2>&1) / $(localectl status 2>&1 | tr '\n' ' ')"
echo "== hibás szolgáltatások"; systemctl --failed --no-legend --plain; systemctl --user --failed --no-legend --plain
echo "== összeomlások"; journalctl -b --no-pager 2>/dev/null | grep -iE 'segfault|dumped core|traps:' | head -20
echo "== panelhibák"; journalctl --user -b --no-pager | grep -iE 'kickofftabs|TypeError|ReferenceError|LayoutManager' | head -20
echo "== frissítéskezelő"; for p in $(pgrep -f mintUpdate.py); do tr '\0' ' ' < /proc/$p/cmdline; tr '\0' '\n' < /proc/$p/environ | grep GDK_BACKEND; done
systemctl --user status 'app-mintupdate@autostart.service' --no-pager 2>&1 | head -12
df -h /
mark telepitett-asztal
echo "MARK MENU"; sleep 14
for app in mintinstall mintupdate dolphin konsole systemsettings firefox; do
    setsid "$app" > "/tmp/app-$app.log" 2>&1 < /dev/null &
    sleep 12
    mark "telepitett-$app"
    echo "-- $app"; grep -vE 'dconf|Gtk-WARNING' "/tmp/app-$app.log" | tail -5
    pkill -x "$app"; pkill -f "mintinstall.py"; sleep 1
done
echo "MARK telepitett-kesz"
