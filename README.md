# mint-kde-iso

KDE Plasma-s telepítő ISO készítése a hivatalos Linux Mint 27 Cinnamon ISO-ból. Nem hivatalos projekt, nem áll kapcsolatban a Linux Minttel.

**Actions → ISO készítése → Run workflow**. Az elkészült ISO a futás oldalán, az Artifacts résznél tölthető le, egy napig.

Az alapértelmezett menü a Kickoff Tabs, a Plasma 5.20-as Kickoff kódján alapuló Plasma 6-os widget (GPL-2.0-or-later). A `mint-kde-iso.sh` végén van becsomagolva.

## Már telepített KDE-s Mint frissítése

Ugyanaz a build elkészíti a `mint-kde-desktop.deb` csomagot is (`frissites` ág):

```
curl -fL -o /tmp/mint-kde-desktop.deb https://raw.githubusercontent.com/matem280/mint-kde-iso/frissites/mint-kde-desktop.deb && sudo apt install /tmp/mint-kde-desktop.deb
```
