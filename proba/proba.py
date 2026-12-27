"""Elindítja az ISO-t QEMU-ban, lefuttatja a próbákat, képernyőképeket ment."""
import json
import os
import shutil
import socket
import subprocess
import sys
import time

ISO, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
HERE = os.path.dirname(os.path.abspath(__file__))
KEYS = {" ": "spc", "\n": "ret", "-": "minus", "/": "slash", ".": "dot", ";": "semicolon"}


class VM:
    def __init__(self, name, extra):
        self.name, self.serial = name, os.path.join(OUT, name + "-serial.log")
        sock = "/tmp/qmp-%s.sock" % name
        self.proc = subprocess.Popen([
            "qemu-system-x86_64", "-machine", "q35,smm=on", "-cpu", "host", "-accel", "kvm", "-smp", "4", "-m", "8192",
            "-global", "driver=cfi.pflash01,property=secure,value=on",
            "-drive", "if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.ms.fd",
            "-drive", "if=pflash,format=raw,file=/tmp/vars.fd",
            "-drive", "if=virtio,format=qcow2,file=/tmp/disk.qcow2,cache=unsafe",
            "-vga", "virtio", "-display", "none", "-nic", "user,model=virtio-net-pci",
            "-serial", "file:" + self.serial, "-qmp", "unix:%s,server,nowait" % sock] + extra)
        time.sleep(2)
        if self.proc.poll() is not None:
            sys.exit("A QEMU nem indult el.")
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(sock)
        self.f = self.s.makefile("rw")
        self.f.readline()
        self.q("qmp_capabilities")

    def q(self, cmd, **args):
        self.f.write(json.dumps({"execute": cmd, "arguments": args}) + "\n")
        self.f.flush()
        while True:
            line = self.f.readline()
            if not line:
                return None
            r = json.loads(line)
            if "return" in r or "error" in r:
                return r

    def shot(self, name):
        ppm = "/tmp/shot.ppm"
        self.q("screendump", filename=ppm)
        time.sleep(0.5)
        subprocess.run(["convert", ppm, os.path.join(OUT, "%s.png" % name)])
        print("kép:", name, flush=True)

    def key(self, *names):
        self.q("send-key", keys=[{"type": "qcode", "data": n} for n in names])
        time.sleep(0.12)

    def text(self, text):
        for c in text:
            self.key(KEYS.get(c, c))

    def read(self):
        try:
            return open(self.serial, errors="replace").read()
        except OSError:
            return ""

    def follow(self, end, timeout):
        seen, start = 0, time.time()
        while time.time() - start < timeout and self.proc.poll() is None:
            marks = [l.split(None, 1)[1].strip() for l in self.read().splitlines() if l.startswith("MARK ")]
            for m in marks[seen:]:
                if m == "MENU":
                    self.key("alt", "f1")
                    time.sleep(5)
                    self.shot(self.name + "-menu")
                    self.text("rendszer")
                    time.sleep(4)
                    self.shot(self.name + "-kereses")
                    self.key("esc"); self.key("esc")
                else:
                    time.sleep(1)
                    self.shot(m)
                if m == end:
                    return True
            seen = len(marks)
            time.sleep(1)
        print("IDŐTÚLLÉPÉS vagy leállás:", self.name, end, flush=True)
        self.shot(self.name + "-vege")
        return False


shutil.copy("/usr/share/OVMF/OVMF_VARS_4M.ms.fd", "/tmp/vars.fd")
subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "/tmp/disk.qcow2", "40G"], check=True)
subprocess.run(["genisoimage", "-quiet", "-R", "-V", "PROBA", "-o", "/tmp/proba.iso", HERE], check=True)

vm = VM("live", ["-cdrom", ISO, "-drive", "if=virtio,format=raw,readonly=on,file=/tmp/proba.iso"])
time.sleep(6)
vm.shot("live-boot-menu")
time.sleep(100)
vm.shot("live-100mp")
vm.key("ctrl", "alt", "f3")
time.sleep(4)
vm.text("mint\n")
time.sleep(3)
vm.text("\n")
time.sleep(2)
vm.text("sudo mount /dev/vdb /mnt\n")
time.sleep(2)
vm.text("sudo setsid bash /mnt/live.sh; true\n")
time.sleep(1)
vm.shot("live-konzol")
vm.key("ctrl", "alt", "f2")
time.sleep(2)
vm.shot("live-vissza")
ok = vm.follow("live-kesz", 1800)
if ok:
    try:
        vm.proc.wait(120)
    except subprocess.TimeoutExpired:
        vm.proc.kill()
        vm.proc.wait()
else:
    vm.proc.kill()
    vm.proc.wait()
print(vm.read(), flush=True)
if not ok:
    sys.exit(1)



def installed(name, end):
    vm = VM(name, [])
    time.sleep(70)
    vm.shot(name + "-belepes")
    for k in "yebra":  # magyar kiosztásban: zebra
        vm.key(k)
    time.sleep(1)
    vm.key("ret")
    time.sleep(12)
    vm.shot(name + "-belepes-utan")
    ok = vm.follow(end, 700 if name != "regi" else 1900)
    if name == "regi" and ok:
        try:
            vm.proc.wait(90)
        except subprocess.TimeoutExpired:
            print("nem állt le", flush=True)
    print(vm.read(), flush=True)
    vm.proc.kill()
    vm.proc.wait()
    return ok


if os.path.exists(os.path.join(HERE, "mint-kde-desktop.deb")) and not installed("regi", "frissites-kesz"):
    sys.exit(1)
if os.path.exists(os.path.join(HERE, "atalakit.sh")) and not installed("regi", "atalakitas-kesz"):
    sys.exit(1)
sys.exit(0 if installed("telepitett", "telepitett-kesz") else 1)
