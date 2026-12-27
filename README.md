# Plasmint

KDE Plasma for Linux Mint 27, with the Mint tools you already know.

![Linux Mint 27 with KDE Plasma](screenshots/desktop.jpg)

> [!IMPORTANT]
> **This is not an official Linux Mint edition.** Plasmint is a personal experiment. It has no connection of any kind to the Linux Mint team or to KDE: they did not make it, review it, approve it or endorse it, and they do not support it. Please report problems [here](../../issues), never to Linux Mint.

Plasmint is not a new distribution either. It is a script that takes the official Linux Mint 27 and replaces Cinnamon with KDE Plasma. Mint's base system, package repositories and updates stay the same.

You can use it in two ways:

- [Convert a Linux Mint that is already installed](#convert-an-installed-mint)
- [Build an installer ISO](#build-an-installer-iso) for a fresh installation

The Linux Mint team has said that it is considering new editions. If an official KDE edition arrives, use that one.

## Before you start

This is an experiment that changes a large part of your system, and it comes with no warranty. It has been tested on fresh installations in virtual machines, not on many real computers yet.

1. **Take a Timeshift snapshot.** That is the way back: there is no uninstall option.
2. Back up your important files.
3. If you can, try it in a virtual machine or on a test computer first.

You need Linux Mint 27 Cinnamon (64-bit), about 6 GB of free space and an internet connection.

## Convert an installed Mint

```sh
wget https://raw.githubusercontent.com/matem280/Plasmint/main/plasmint.sh
sudo bash plasmint.sh
```

The script lists the packages it will remove and only starts after you type `yes`. Restart the computer when it is done. The log is in `/var/log/plasmint.log`.

## Build an installer ISO

There is no ready-made ISO to download here. You build your own from the official Linux Mint ISO, either on GitHub or on your own computer.

### Option A: on GitHub, from any computer

You only need a free GitHub account.

1. Click **Fork** at the top of this page, then **Create fork**.
2. In your fork, open the **Actions** tab. If GitHub asks, click **I understand my workflows, go ahead and enable them**.
3. Choose **Build ISO** on the left, then **Run workflow**, and confirm with the green **Run workflow** button.
4. Wait until the run gets a green check mark. This takes about 20 minutes.
5. Open the finished run and download **plasmint-27-64bit** under **Artifacts** (about 3.4 GB). It is only kept for one day.
6. Unzip the download. Inside is `plasmint-27-64bit.iso`.

### Option B: on a Linux computer

You need a 64-bit (x86-64) computer, about 25 GB of free space and an internet connection. This has been tested on Ubuntu 24.04.

```sh
wget https://raw.githubusercontent.com/matem280/Plasmint/main/plasmint.sh
sudo bash plasmint.sh --iso
```

The script installs the tools it needs (`squashfs-tools`, `xorriso`, `curl`), downloads the official ISO, verifies its checksum, and creates `plasmint-27-64bit.iso` in the current folder. Your own system is not converted.

If you have already downloaded `linuxmint-27-cinnamon-64bit.iso`, use that file instead:

```sh
sudo bash plasmint.sh --iso linuxmint-27-cinnamon-64bit.iso
```

### Install from the ISO

1. Write the ISO to a USB stick of at least 8 GB, for example with [balenaEtcher](https://etcher.balena.io). **This erases the stick.**
2. Restart the computer and boot from the stick. The key for the boot menu is often F12, F10 or Esc.
3. Try the live system first: Wi-Fi, sound, touchpad and sleep.
4. Double-click **Install Linux Mint** on the desktop. **The automatic installation erases the whole disk**, including any other system on it, so back up your files first.

The ISO is for your own use. It contains Linux Mint's name and logo, so please do not share or redistribute it.

## What changes

| | |
|---|---|
| **Added** | KDE Plasma 6 (Wayland and X11), SDDM, Dolphin, Konsole, Kate, Okular, Gwenview, Ark, Spectacle, KDE Connect, Haruna, Elisa and more |
| **Removed** | Cinnamon, Nemo, LightDM, Mint's GTK themes and icon packs, and the GNOME/XApp programs that have a KDE counterpart, such as Xed, Xviewer, Xreader, Pix, Celluloid, Rhythmbox and Calendar |
| **Kept** | Software Manager, Update Manager, Software Sources, Driver Manager, Timeshift, Fingwit, Warpinator, Web Apps, Firefox, Thunderbird, LibreOffice, and your own files |

It also:

- gives Update Manager and System Reports native Plasma tray icons that follow the panel's color
- brings back Breeze's flat LibreOffice app icons, which newer Breeze releases no longer include
- makes Mint's backgrounds available in Plasma's wallpaper picker
- uses [Kickoff Tabs](https://github.com/matem280/Kickoff-Tabs-for-KDE), the classic tabbed menu, in the default panel (set `KICKOFF_TABS=0` at the top of the script to keep Plasma's own menu)

The package lists at the top of the script are easy to edit before you run it.

## Known limits

- Mint's built-in upgrade to a later release (such as 27.1) is not offered on the converted system. Regular updates work as usual.
- Not tested: Nvidia graphics, touch input, encrypted home folders, and systems with many extra packages.

## License

[GPL-2.0-or-later](LICENSE). Linux Mint, KDE and Plasma are trademarks of their respective owners, and are only used here to describe what the script works with. The embedded LibreOffice app icons come from KDE's [Breeze icons](https://invent.kde.org/frameworks/breeze-icons) 5.115 and are licensed under LGPL-3.0-or-later.

Built by HASSEL Design Studio with the help of AI (Claude).
