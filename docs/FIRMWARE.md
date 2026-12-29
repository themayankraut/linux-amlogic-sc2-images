# Firmware from your box

Some parts of the JMSC200A need firmware that this project may not redistribute. Your box's own
Android has it, so it is copied from there and never leaves the box: Wi-Fi and Bluetooth on boxes
with the RTL8822ES (below) and, from beta3, the [video decoder](#video-decoder).

## Wi-Fi and Bluetooth firmware

Most JMSC200A units have a Realtek **RTL8822ES** Wi-Fi/Bluetooth chip; some have an **RTL8822CS**.
The installer's box check shows which one yours has (the `Wi-Fi chip:` line; SDIO ID `024c:a822` =
RTL8822ES, `024c:c822` = RTL8822CS).

### RTL8822CS: Debian's firmware-realtek

From beta3.1 both images include Debian's `firmware-realtek` package, which has the RTL8822CS
firmware. Nothing is copied from Android on these boxes, and apt updates the package like any
other.

| File | For |
|---|---|
| `/lib/firmware/rtw88/rtw8822c_fw.bin` | Wi-Fi (driver `rtw88_8822cs`) |
| `/lib/firmware/rtl_bt/rtl8822cs_fw.bin` | Bluetooth |
| `/lib/firmware/rtl_bt/rtl8822cs_config.bin` | Bluetooth (UART settings) |

*Tested by a user* on beta2 with the package installed by hand: Wi-Fi connected and a Bluetooth
scan worked. On a box installed with beta3, the beta3.1 update installs it
([UPDATES.md](UPDATES.md#beta3-to-beta31)). On beta2 or by hand: `sudo apt install
firmware-realtek`, then restart.

### RTL8822ES: from your box

The RTL8822ES runs firmware supplied by Realtek. Linux loads these files:

| File | For |
|---|---|
| `/lib/firmware/rtw88/rtw8822e_fw.bin` | Wi-Fi |
| `/lib/firmware/rtw88/rtw8822e_wow_fw.bin` | Wi-Fi wake-on-WLAN (not present on all units) |
| `/lib/firmware/rtl_bt/rtl8822es_fw.bin` | Bluetooth |
| `/lib/firmware/rtl_bt/rtl8822es_config.bin` | Bluetooth (UART settings) |

They are **not yet in linux-firmware**, and their licence does not clearly allow this project to
redistribute them, so they are **not included** in the release.

### How your box gets them

Your box's own Android already contains this firmware: the Bluetooth files in its vendor partition,
the Wi-Fi firmware inside Realtek's Android Wi-Fi driver (`/vendor/lib/modules/8822es.ko`). During
stage 1 the installer:

- copies the Bluetooth files from `/vendor/firmware`;
- extracts the Wi-Fi firmware from the driver with `jmsc200a-fw` (a small tool that reads the
  driver's symbol table and copies the firmware array the driver itself would load);
- stores them on the box only (on `cache`, from where the first start of Linux installs them).

The files never leave your box: they are not copied to the PC and not stored in the backup. If a file
required for a radio is missing, the installation continues. Use Ethernet if Wi-Fi is unavailable.

Starting with beta2, `rtw8822e_fw.bin` is sufficient for normal Wi-Fi.
If `rtw8822e_wow_fw.bin` is absent, the driver disables Wake-on-WLAN
and scheduled scans. Ordinary scans and connections remain available.
Do not copy or rename the runtime image to replace the optional image.

Different Android firmware versions carry different firmware versions (seen: v1.10 on Android
24.2.15). The driver works with the versions seen so far.

Once Realtek's RTL8822ES firmware is in Debian's firmware package, that package takes over and
this section will be removed. `firmware-realtek` does not contain it (it has no `rtw8822e_*` or
`rtl8822es_*` files), so it does not replace the files copied from your box.

Do not share these files or post them online: they are Realtek's and come with your box.

## Video decoder

From beta3 the hardware video decoder needs two more files from Amlogic, which are not
redistributable either: the decoder microcode and a small helper for the secure firmware (a
"trusted application", TA) that loads it.

| File on Linux | Copied from Android's vendor partition |
|---|---|
| `/lib/firmware/video_ucode.bin` | `/vendor/lib/firmware/video/video_ucode.bin` |
| `/lib/optee_armtz/<uuid>.ta` | `/vendor/lib/teetz/<uuid>.ta` |

`jmsc200a-vendorfw.service` copies them when they are missing. It reads Android's vendor
partition **read-only**; nothing in Android is changed. The files stay on your box.

The secure firmware keeps its own data in the eMMC's protected RPMB area, as it does under
Android, and may write there while the decoder is used.

The service runs at start-up only while one of the two files is missing. If it cannot copy them
(for example Android's vendor partition is gone), Linux still starts normally, only without the
hardware video decoder; the reason is in `journalctl -u jmsc200a-vendorfw`. To run the copy again
after deleting a damaged file: `sudo systemctl start jmsc200a-vendorfw`, then restart the box.

The copy service is *tested on the box*: both copies match Android's files byte for byte, and the
secure firmware and the decoder start with them.

Do not share these files: they are Amlogic's and come with your box.
