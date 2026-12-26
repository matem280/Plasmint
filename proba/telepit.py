"""A Mint saját telepítőmotorját futtatja felület nélkül, a virtuális gép üres lemezére."""
import os
import subprocess
import sys

sys.path.insert(0, "/usr/lib/live-installer")
os.chdir("/usr/lib/live-installer")

DISK = "/dev/vda"
# Csak virtuális gépben, üres lemezre
if subprocess.getoutput("systemd-detect-virt") not in ("kvm", "qemu"):
    sys.exit("Ez a próba csak virtuális gépben futhat.")
if subprocess.getoutput("lsblk -rno NAME %s" % DISK).split() != ["vda"]:
    sys.exit("A céllemez nem üres.")

import gettext
gettext.install("live-installer", "/usr/share/locale")

import installer
import partitioning

s = installer.Setup()
s.is_mint = True
s.oem_config = False
s.language = "hu_HU"
s.timezone = "Europe/Budapest"
s.keyboard_model = "pc105"
s.keyboard_layout = "hu"
s.keyboard_variant = ""
s.username = "proba"
s.real_name = "Próba"
s.hostname = "proba"
s.password1 = s.password2 = "zebra"  # a z a magyar kiosztást is próbára teszi
s.automated = True
s.disk = s.diskname = s.grub_device = s.target_disk = DISK
s.gptonefi = partitioning.is_efi_supported()

errors = []
last = [None]


def progress(current, pulse, done, message):
    if message != last[0]:
        last[0] = message
        print("## %s" % message)


def error(message=""):
    print("## KRITIKUS HIBA: %s" % message)
    errors.append(message)


e = installer.InstallerEngine(s)
partitioning.installer = e  # ezt máskor a felület állítja be
e.set_progress_hook(progress)
e.set_error_hook(error)
e.start_installation()
if not errors:
    e.finish_installation()
sys.exit(1 if errors else 0)
