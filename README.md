# Plasmint

KDE Plasma for Linux Mint 27, with the Mint tools you already know.

![Linux Mint 27 with KDE Plasma](screenshots/desktop.jpg)

Plasmint is not a new distribution. It is a script that replaces Cinnamon with KDE Plasma on an official Linux Mint 27 installation, without reinstalling. Mint's base system, package repositories and updates stay the same.

> **Unofficial.** This project is not affiliated with or endorsed by Linux Mint or KDE. Please report problems here, not to the Linux Mint team. They have said that they are considering new editions; if an official KDE edition arrives, use that one.

## Before you start

This changes a large part of your system. It has been tested on fresh installations in virtual machines, not on many real computers yet.

1. **Take a Timeshift snapshot.** That is the way back: there is no uninstall option.
2. Back up your important files.
3. If you can, try it in a virtual machine or on a test computer first.

You need Linux Mint 27 Cinnamon (64-bit), about 6 GB of free space and an internet connection.

## Convert an installed Mint

```sh
wget https://raw.githubusercontent.com/matem280/mint-kde-iso/main/plasmint.sh
sudo bash plasmint.sh
```

The script lists the packages it will remove and only starts after you type `yes`. Restart the computer when it is done. The log is in `/var/log/plasmint.log`.

## Build an installer ISO

```sh
sudo bash plasmint.sh --iso
```

This downloads the official Linux Mint 27 ISO, verifies its checksum and builds a KDE version of it. It needs about 25 GB of free space.

No Linux machine at hand? Fork this repository, open **Actions → Build ISO → Run workflow**, and download the ISO from the finished run within a day.

The ISO is meant for your own use: it contains Linux Mint's name and logo, so please do not redistribute it.

## What changes

| | |
|---|---|
| **Added** | KDE Plasma 6 (Wayland and X11), SDDM, Dolphin, Konsole, Kate, Okular, Gwenview, Ark, Spectacle, KDE Connect, Haruna, Elisa and more |
| **Removed** | Cinnamon, Nemo, LightDM, Mint's GTK themes and icon packs, and the GNOME/XApp programs that have a KDE counterpart, such as Xed, Xviewer, Xreader, Pix, Celluloid, Rhythmbox and Calendar |
| **Kept** | Software Manager, Update Manager, Software Sources, Driver Manager, Timeshift, Fingwit, Warpinator, Web Apps, Firefox, Thunderbird, LibreOffice, and your own files |

It also:

- gives Update Manager and System Reports native Plasma tray icons that follow the panel's color
- makes Mint's backgrounds available in Plasma's wallpaper picker
- uses [Kickoff Tabs](https://github.com/matem280/Kickoff-Tabs-for-KDE), the classic tabbed menu, in the default panel (set `KICKOFF_TABS=0` at the top of the script to keep Plasma's own menu)

The package lists at the top of the script are easy to edit before you run it.

## Known limits

- Mint's built-in upgrade to a later release (such as 27.1) is not offered on the converted system. Regular updates work as usual.
- Not tested: Nvidia graphics, touch input, encrypted home folders, and systems with many extra packages.

## License

[GPL-2.0-or-later](LICENSE). Linux Mint is a trademark of its owner; KDE and Plasma are trademarks of KDE e.V.

Built by HASSEL Design Studio with the help of AI (Claude).
