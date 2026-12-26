# USB ports

The JMSC200A has two USB type-A ports.

| Port | Speed | Can be |
|---|---|---|
| **Blue port** | USB 3 (5 Gb/s) and USB 2 | host only: sticks, disks, keyboards, receivers, hubs |
| **Black port** (the OTG port) | USB 2 (480 Mb/s) | host (default) **or** device: a USB network link to a PC |

Only the OTG port can work as a device. It is the port you used for the USB
cable during installation (Android's USB debugging uses the same port). The
blue port is wired to the host controller only; no setting changes that.

From beta3 both ports are hosts after installation. Earlier releases left the
OTG port in device mode, so it did nothing for normal users.

> [!WARNING]
> The box keeps 5 V on both ports, also in device mode. For the USB network
> link to a PC, use an A-to-A cable or adapter **without the 5 V wire**
> ("data only", VBUS cut). See [Cable and power](#cable-and-power).

Test state in beta3: USB 2 devices on the blue port work (tested on the box).
The OTG port as a host works in the default mode (tested on the box: a USB
stick is found at 480 Mb/s, its partitions show up, and
`jmsc200a-usb-mode status` shows host mode with no gadget bound).
Device mode (the USB network link to a PC) and switching back and forth with
`jmsc200a-usb-mode` are tested on the box: Windows shows a "UsbNcm" network adapter at
high speed and SSH over the cable works. The box hands out no IPv4 address (no DHCP):
set `10.55.0.2/24` on the PC, or use the IPv6 link-local address that both sides get
by themselves.
USB 3 speed (5 Gb/s) on the blue port *needs testers*: plug in a USB 3 stick
and send the output of `lsusb -t` (`5000M` means USB 3 works). A USB 2 stick works there too, at 480 Mb/s (tested).

## Switching the OTG port

```
sudo jmsc200a-usb-mode status    # saved mode and current mode
sudo jmsc200a-usb-mode device    # USB network link to a PC
sudo jmsc200a-usb-mode host      # back to normal USB devices (the default)
```

The change takes effect at once and is kept across reboots
(`/etc/jmsc200a/usb-mode`, applied at start-up by `jmsc200a-usb-mode.service`).
If device mode cannot start, the port goes back to host mode.

The tool only changes the USB role and the USB network link. It never
changes the boot environment, the bootloader or any partition. It is part of
the main system only; the rescue system does not include it.

## USB network link (device mode)

In device mode the box shows up on the PC as a USB network adapter (NCM) and a
serial port:

| | Box | PC |
|---|---|---|
| Network | `usb0` = `10.55.0.1/24` | set `10.55.0.2`, mask `255.255.255.0`, no gateway (or use the IPv6 link-local address); DHCP only if you install `dnsmasq-base`, see below |
| Serial console | login prompt on `ttyGS0` | a new COM port / `/dev/ttyACM0` |

Then connect with `ssh <your user>@10.55.0.1`.

- **No DHCP by default:** the images do not include the `dnsmasq` program, so
  the PC gets no IPv4 address by itself (Windows then shows a `169.254.x.x`
  address). Set the static address above on the PC. If you install `dnsmasq`
  (`sudo apt install dnsmasq-base`), `device` also starts a DHCP server that
  gives the PC `10.55.0.10` to `10.55.0.30` (not tested on the box). It
  answers only on `usb0` and offers no DNS server and no default gateway, so
  the PC keeps using its own network for the Internet. The box does not share
  its network with the PC (no NAT). `sudo jmsc200a-usb-mode status` shows
  whether DHCP is running.
- **Windows 10 (1903 or newer) and 11** have the NCM and serial drivers built
  in. Linux and macOS also need no driver.
- NetworkManager leaves `usb0` alone
  (`/etc/NetworkManager/conf.d/50-jmsc200a-usb0.conf`); the address is set by
  `jmsc200a-usb-mode`.
- If you have your own gadget in `/sys/kernel/config/usb_gadget` bound to
  the port, `device` leaves it alone. `host` unbinds every gadget from the
  port (your configuration stays), because a gadget bound while the port is a
  host makes USB devices on that port fail to start (`device descriptor
  read/64, error -110`). If a gadget kernel module (`g_ether`, ...) holds the
  port, `host` stops with a message and changes nothing; unload the module.
  `status` warns when a gadget is bound while the port is a host.

## Cable and power

You need a USB **A-to-A** cable (the same cable as for installation), because
both the box and the PC have type-A ports.

- **The box cannot switch off the 5 V on this port.** The device tree has no
  switchable VBUS supply for either port (the stock Android one has none
  either), so the box keeps 5 V on the port in device mode too. An A-to-A
  cable then joins the box's 5 V to the PC's 5 V. Installation already works
  this way, but it is outside the USB specification. To be safe, use a short
  cable, or better an A-to-A cable or adapter **without the 5 V wire**
  ("data only", VBUS cut). Data lines and ground are all the link needs.
- Never connect the OTG port to a charger, power bank or powered hub with an
  A-to-A cable.
- If the PC reports a USB power surge or the port stops working, unplug the
  cable and use a data-only cable.
- In host mode, do not leave the PC connected with the A-to-A cable: two hosts
  do not talk to each other.

## Kernel and older releases

- The role switch is `/sys/class/usb_role/fe03a000.usb-role-switch/role`
  (`host` or `device`). `jmsc200a-usb-mode` uses it; you can write it directly
  for a test, but that is not saved.
- The beta3 device tree starts the OTG port as a host. The beta2 kernel has
  the same role switch but its device tree starts the port as a device; if
  such a kernel runs (for example after an automatic kernel fallback), the
  start-up service still switches the port to the saved mode.
- Without the role switch (for example the USB glue module did not load),
  `jmsc200a-usb-mode status` reports "no role switch" and nothing changes.
