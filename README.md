![Wired CarPlay without Wi-Fi on a BMW EntryNav2](assets/banner.png)

# Wired CarPlay on a BMW EntryNav2 without Wi-Fi

How we got **wired (USB) Apple CarPlay** running on a BMW EntryNav2 (EntryEvo) head unit that has **no Wi-Fi
chip**, with sound through the car's speakers, steering-wheel keys, the iDrive controller, the reverse camera, and
turn-by-turn arrows and the playing track's title on the factory **head-up display**.

This repository is a write-up plus our patches and install scripts. The CarPlay host itself is
**[deathwalker80/entry-carplay](https://github.com/deathwalker80/entry-carplay)**; all credit for it goes to its
authors (see [Credits](#credits)). Patches 0001, 0002 and 0004-0006 have since been taken into
entry-carplay itself (see [#1](https://github.com/deathwalker80/entry-carplay/pull/1) and
[#2](https://github.com/deathwalker80/entry-carplay/pull/2)). Patch 0007, the reverse camera fix of 22 December 2026, is
only here: entry-carplay 0.2.0 does not have it.

[![Buy me a coffee](https://img.shields.io/badge/Ko--fi-buy%20me%20a%20coffee-ff5e5b?logo=ko-fi&logoColor=white)](https://ko-fi.com/zukica)

> **Warning.** This changes software on a car's head unit. It worked on one car. You need root SSH on the unit,
> and you do this at your own risk. Never use the screen while driving in ways the law forbids.

## The car

| | |
|---|---|
| Car | BMW X1 F48 |
| Head unit | EntryNav2 / EntryEvo, TI Jacinto6, kernel 3.12.25, BusyBox 1.21 |
| HMI software | `202003311616` |
| Screen | 1280x480 touchscreen, 8.8 in (209 x 78 mm) |
| Wi-Fi / Bluetooth for CarPlay | none (no-WLAN unit), so factory CarPlay never starts |
| Apple auth chip | MFi 2.0C on `/dev/i2c-0`, address `0x10` |
| Extras | factory HUD (MOST HUDTerminal `0x82/00` at `0x0101`), reverse camera + PDC |
| Phone | iPhone 13, iOS 27.2 |
| Access | ENET cable, unit at `169.254.1.0`, root SSH (unlocked beforehand) |

The CarPlay FSC was already active in coding. That is not enough on this unit: the factory `CARPLAY` service waits
for `/tmp/startup-mgr/wlan`, and the `CARPLAY` binary has no USB transport at all (only the MOST/Wi-Fi state machine).
So "just enable it" is impossible here; a separate CarPlay host is needed.

## The road, in short

Most of the time went into understanding why the iPhone would not stay in CarPlay mode. In order:

1. **Read-only survey** of the unit. Found the MFi chip on I2C, the Cinemo libraries (`libNmeTransport.so`) with a
   full but unused wired transport, and that factory `CARPLAY` is wireless-only.
2. **Our own host (`cphost`, C++98)**, modelled on [xcertplay](https://github.com/shilapi/xcertplay) (USB host stays host, the
   `0xC0/0x52` vendor request switches the iPhone into a CarPlay USB configuration, then usbmux, lockdown pairing +
   TLS, `com.apple.carkit.service`, iAP2). Proven on a Mac against the real iPhone up to the MFi challenge.
3. **MFi authentication.** Direct I2C reads failed (NACK, errno 121). We first went around it through the car's own
   `DDPServer` (reverse-engineered its DDP auth client), which returned the certificate and a valid 20-byte
   signature. *Later finding (from entry-carplay):* the chip **does** answer directly; it is asleep and needs
   write-register, a pause, then several read retries.
4. **USB device mode (OTG)** looked like the factory design (Cinemo `NmeIAPOTG`, FunctionFS, role switch
   `0x40/0x51`). A test gadget proved that the device-capable controller (DWC3_1) is **not wired to any socket** on
   this car. Dead end.
5. **The "snap-back".** The iPhone accepted the switch to a CarPlay configuration and fell back to configuration 2
   within half a second. We suspected a BMW kernel patch (there is one in `usb_choose_configuration`, but it only
   picks the initial configuration). An offline revision found the real cause: the unit's udev rule
   **`/etc/udev/rules.d/99-ipod.rules`**, whose second line writes `2` back on every USB uevent of an Apple device
   that is not in configuration 2.
6. **entry-carplay appeared** (December 2026): a finished wired host for exactly this unit, a port of valinet's
   `nbt_carplay`. It solves both blockers the same way we concluded: `--udev-hold` bind-mounts a copy of
   `99-ipod.rules` without the configuration-2 lines, and the MFi chip is read directly with retries. It had only run
   on a bench (800x480, 2024 software), never in a car.
7. **First run in our car:** full session (pairing, TLS, iAP2, MFi, "CarPlay over USB: yes", AirPlay video
   1280x480 at 20-28 fps), touchscreen and iDrive knob working. Missing: sound, wheel keys, correct picture size.
   Then we fixed those, installed it, and added the reverse camera and the HUD.

## What we fixed or added

All seven patches are in [`patches/entry-carplay/`](patches/entry-carplay) and apply with `git am` on entry-carplay
commit `01822c6`, not on its current `main`.

| # | Problem in the car | Fix |
|---|---|---|
| 0001 | `--car-audio`: the route was never granted, no sound | The car asks the source `RequestConnection` (AuxiliaryInput `0xce5`, StartResultAck `[handle][requester][connection][class]`). entry_carplay answered error `03`; the factory program answers ResultAck `[handle][requester][1]`. Then the `AUDIO_ALLOCATE 0x200` answers of the audio stream manager `0xF3.08` never arrived: vmostd only hands them to a shadow registration of `0xF3.08`, so we register one. Now `0x315` (music) is granted in < 1 s, `0x31A` (navigation prompts) too, 0 underruns. |
| 0002 | Steering-wheel arrows did nothing | While CarPlay is the source, the car sends wheel keys **to the source**, not through `ControlElementsMFL`: `TrackInformation 0x434` Increment/Decrement = right/left arrow, `AuxIn_CarPlayControllerInput 0xcd3` byte 7 = voice button. Mapped to next / previous track and Siri. Also un-capped the source log, whose 400-line limit hid these requests. |
| 0003 | Picture stretched sideways | README: a 1280x480 screen needs `--width 1280 --height 480 --mm 209 78` (8.8 in, square pixels). |
| 0004 | Reverse gear: CarPlay covered the camera | The iDrive plugin follows CDS `driving.gear` (reverse = 2) and `driving.speedActual`. In reverse it tells entry_carplay `reverse` (picture, touch and knob off, the iPhone keeps playing); out of reverse and above **12 km/h** (`kBackKmh`) it sends `drive` and CarPlay comes back. |
| 0005 | HUD stayed empty | iAP2 route guidance (`0x5201` update, `0x5202` manoeuvre, `0x5204` lane) is also sent raw to UDP `127.0.0.1:42043` as `[u16 BE id][parameters]`. Fire-and-forget: nothing changes without a listener. |
| 0006 | Skipping a track showed nothing on the HUD | iDrive asks the source for `CurrentAudioFileInfo 0xC9D` and shows the answer on the cluster's list and the HUD; entry_carplay never answered. Now the iAP2 now-playing title, artist and album are answered in the factory layout (`[00 01][01 2A]`, then three texts, each `[00]` UTF-16BE `[00 00]`, at most 60 units), and a new track is pushed to `0xFFFF` at most once a second while the music route is held. Host test: `src/test_fileinfo_host.c`. |
| 0007 | CarPlay still covered the camera when R was selected before CarPlay had started, or selected again below 12 km/h after CarPlay was brought back | The plugin sent `reverse` only once until the next `drive`, and lost it when no session was running. Now it is sent at every change into R while CarPlay is on the screen, and whenever CarPlay comes on the screen in R. In our car: before, CarPlay stayed over the camera for 31 s; now it is hidden about 1.4 s after it starts in R, and 0.4 s after R is selected. CarPlay called up while in R is hidden again too. Host test: `tests/plugin/run.sh` (Linux, g++). |

Other things that made it work in our car:

- **Knob moving iDrive underneath CarPlay** (it switched to radio): fixed by installing entry-carplay's own iDrive
  plugin (`hmiapp/`), which parks iDrive on a blank page while CarPlay is shown. We built it with the old car
  toolchain (gcc 4.6) and needed a small typedef shim and an explicit `runPostedTask` instantiation (not upstream).
- **HUD drawing:** the forwarder from
  [Stratosphere08/entryevo-entrynav2-carplay-HUD](https://github.com/Stratosphere08/entryevo-entrynav2-carplay-HUD)
  draws arrows and distance on the HUD over MOST. It was written for the factory CARPLAY (LD_PRELOAD), which we do not
  run, so we patched it to also listen on UDP 42043 and feed the raw iAP2 messages into its guidance adapter, and to
  cap its log at 256 KB. Patch: [`patches/hud-forwarder/`](patches/hud-forwarder) (against `a831050`). That project is
  **PolyForm Noncommercial 1.0.0**; the patch and any build of it fall under that license, not commercial use.
- **ResetManager:** the services are listed in `/usr/local/etc/RSTM_BlackList.conf`, so a crash of them does not
  restart the head unit (same as Entry Plus does).

## Result

Plug the iPhone in: CarPlay comes up (about 60 s after the unit starts, so after an ignition cycle too). Touch,
iDrive knob (turn, push, tilt, back), wheel arrows, music and navigation prompts through the speakers, the
microphone, reverse camera, Google Maps turn arrows + distance on the HUD, and the track title on the HUD after a skip all work. The car icon in CarPlay goes
back to iDrive; holding the iDrive controller 2 s brings CarPlay back.

## Install

You need: root SSH to the unit, the entry-carplay toolchain (see its README; we built with zig), and, for the HUD,
the forwarder built from the HUD project with our patch.

```bash
git clone https://github.com/deathwalker80/entry-carplay && cd entry-carplay
git checkout -b wired 01822c6     # the commit the patches are made for
git am /path/to/this-repo/patches/entry-carplay/*.patch
make deps && make                 # -> build/arm/entry_carplay ; the iDrive plugin is in hmiapp/
```

Put into [`install/`](install), next to the scripts: `entry_carplay`, `entryevo-guidance-forwarder` and, for the
plugin, a folder `EntryCarPlay/` with `libEntryCarPlay.so`, its `.xml`, `.manifest` and the two zips. Then, from this
repository's folder:

```bash
cd install
md5sum entry_carplay entry-carplay-supervisor entryevo-guidance-forwarder entry-carplay.service entry-hud.service \
    EntryCarPlay/* > MD5SUMS
ssh root@169.254.1.0 'mkdir -p /tmp/ec-inst'
scp -O -r ./* root@169.254.1.0:/tmp/ec-inst/
ssh root@169.254.1.0 'sh /tmp/ec-inst/install.sh && sh /tmp/ec-inst/install_plugin.sh'
```

`install_plugin.sh` reboots the unit (iDrive reads plugins only at start). The supervisor in `install/` already has
our car's command line (`--width 1280 --height 480 --mm 209 78 --car-audio --display --touch --knob`); change it for
another screen. The unit's legacy OpenSSH may need `-oHostKeyAlgorithms=+ssh-rsa
-oKexAlgorithms=+diffie-hellman-group14-sha1`.

What ends up on the unit: `/opt/entry-carplay/` (program, supervisor, forwarder), `entry-carplay.service` and
`entry-hud.service`, the plugin in `/opt/hmi/data/ro/Plugins/EntryCarPlay`, data in
`/var/local/data/EntryCarPlay`, two lines in `RSTM_BlackList.conf` (original kept). No factory file is replaced.

- Turn CarPlay off for a while: `touch /var/local/data/EntryCarPlay/off` (remove to turn on).
- Plugin off: `touch /var/local/data/EntryCarPlay/app.disable` and reboot (it also turns itself off after 3 HMI
  crashes in 15 min).
- HUD off: `systemctl disable --now entry-hud.service`.
- Remove everything: upload and run `install/uninstall.sh`.

## Known open points

- **Siri's voice:** the car refuses route `0x319` (ErrorAck `07 01 03 19`); the voice button is mapped but untested.
- **Waze** sends guidance only while it is visible on the CarPlay screen.
- The unit restarted once during the early tone tests and once about an hour after the plugin install; neither was
  reproduced and the cause is unknown.
- Reverse gear value `2` comes from the Android Auto project (an F20) and works on our F48; other cars may differ (the plugin logs the raw CDS values to
  `app.log` when `/var/local/data/EntryCarPlay/maintenance` exists).

## Tools that helped

- **Disassembly** with small capstone + pyelftools scripts to read exported names of the factory
  `CARPLAY`, `DDPServer` and the Cinemo libraries (function IDs and reply layouts only; no factory code is copied).
- **QEMU user mode** with a copy of the car's rootfs, to run ARM builds before touching the car.
- **zig** as the ARM cross compiler (`arm-linux-gnueabihf.2.15`), as entry-carplay's README describes.
- Every car test was a script that uploads, runs read-only or RAM-only, writes a report, and undoes itself; the
  install came only after the live tests passed.
- [Claude Code](https://claude.com/claude-code) did most of the reverse engineering, scripting and write-up with us.

## Credits

- **[deathwalker80/entry-carplay](https://github.com/deathwalker80/entry-carplay)** (DeathWalkeR, GPL-3.0): the
  wired CarPlay host for EntryEvo this all runs on. Our patches are offered back as PRs #1 and #2.
- **Valentin Radu (valinet)**: `nbt_carplay`, the NBT CarPlay host entry-carplay is ported from, via
  [JayJay3071/nbt-android-auto](https://github.com/JayJay3071/nbt-android-auto).
- **[Stratosphere08/entryevo-entrynav2-carplay-HUD](https://github.com/Stratosphere08/entryevo-entrynav2-carplay-HUD)**
  (PolyForm Noncommercial 1.0.0): the MOST HUD forwarder and guidance parser.
- **[shilapi/xcertplay](https://github.com/shilapi/xcertplay)** (GPL-3.0): the protocol reference for our first own host.
- **[Jiraiya43/EntryNav2-Android-Auto](https://github.com/Jiraiya43/EntryNav2-Android-Auto)** and [CallMeLewis/AA-EntryNav](https://github.com/CallMeLewis/AA-EntryNav): documentation of the EntryNav2 display, touch, knob and audio routes.

## Support

If this helped you, you can [buy me a coffee on Ko-fi](https://ko-fi.com/zukica). ☕

## License

Our patches to entry-carplay, the install scripts and this text: **GPL-3.0** (see `LICENSE`), like entry-carplay.
Except what patches 0004 and 0007 change in `hmiapp/` (the iDrive plugin) and the plugin's test in 0007:
**PolyForm Noncommercial 1.0.0**, like that plugin.
`patches/hud-forwarder/`: **PolyForm Noncommercial 1.0.0**, like the project it patches.
BMW, iDrive, Apple and CarPlay are trademarks of their owners; this project is not affiliated with them.
