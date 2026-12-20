# OpenWrt-Vynex

[Download the latest release][download-latest]

Please note this firmware is only for the **Sercomm JioFiber JCOW414 / JCO4032** router.

## About

**OpenWrt-Vynex turns a JioFiber router into a small NAS and download box.**

Plug a USB drive into the router and it shows up on your network as a shared folder, ready for
Finder or File Explorer. Paste a torrent or a download link into a web page and the router fetches
it straight onto that drive, even while your computer is switched off.

Under the hood it's [OpenWrt](https://openwrt.org) with Samba, FTP, Transmission and aria2
preinstalled and preconfigured, plus a few scripts that mount drives, share them and start the
downloaders when a drive is plugged in.

OpenWrt-Vynex is built on the OpenWrt port for this router by
[Anand (@Asjohn720)](https://github.com/Asjohn720)
([Asjohn720/jiofiber-jcow414-openwrt](https://github.com/Asjohn720/jiofiber-jcow414-openwrt)).
Getting OpenWrt onto this router at all (device tree, flash layout, root-access tools, image
packaging and the flashing guide) is his work. See [Thanks](#thanks).

![OpenWrt-Vynex status page](docs/screenshots/openwrt-vynex-dashboard.png)

## Installation

### From the stock Jio firmware

No soldering or opening the router; everything happens over the network. The
[installation guide](docs/INSTALL.md#full-flashing-guide-from-stock-firmware) has every step:

1. Back up the router's configuration from the Jio web panel
1. Patch that backup with the included tool, restore it, and log in to the root shell it opens
1. Download the `.trx` from the [latest release][download-latest] onto the router and flash it to
   the first firmware bank
1. Switch the router to boot from that bank, reboot, and open `http://192.168.1.1`

The stock firmware stays untouched in the second bank, so you can always switch back.

### From an earlier release or another OpenWrt build

1. Back up your settings: `sysupgrade -b /tmp/backup.tar.gz`, and copy the file to your computer
1. Flash the `.trx` from the [latest release][download-latest] with `mtd -f write <image>.trx tclinux`,
   then `reboot`
1. The router comes back at `192.168.1.1` with default settings. Restore your backup in LuCI under
   **System → Backup / Flash Firmware**

Full steps: [Upgrading](docs/INSTALL.md#upgrading-from-an-earlier-release-or-another-openwrt-build).

### Setting it up

1. Plug in a USB drive (NTFS, ext4, exFAT or FAT32). It's mounted at `/mnt/<drive name>` and shared
   automatically
1. [Create a user](files/usb-fileserver/README.md#2-create-a-file-sharing-user) for file sharing
1. *Optional*: run `setup-download-box` on the router to switch on the
   [download box](files/download-box/README.md) and set its passwords
1. Connect from your computer:
   - Files: `smb://<router-ip>` (Finder) or `\\<router-ip>` (File Explorer), or `ftp://<router-ip>`
   - Torrents: `http://<router-ip>:9091/transmission/web/`
   - Downloads: `http://<router-ip>/ariang`

## Caveats

- The router's USB ports are USB 2.0, and its CPU is modest. Expect about 20–25 MB/s when reading
  files, 15–17 MB/s when writing, and 8–9 MB/s for torrents.
- It can't replace your fibre router, because the fibre (GPON) port isn't supported yet. It runs
  behind your main router, or as a router with a separate modem.
- Packages from the official OpenWrt servers are switched off, because their kernel modules don't
  match this firmware's kernel.

[download-latest]: ../../releases/latest

## FAQs

### How do I go back to the stock firmware?

The Jio firmware is still in the router's second firmware bank. Switching the boot flag back to it
and rebooting restores it. See
[Rollback](docs/INSTALL.md#dual-bank-failsafe--zero-risk-rollback).

### Why isn't it faster?

Both USB ports only have USB 2.0 contacts, so about 40 MB/s is the hardware limit. Samba and SMB
signing share a 900 MHz CPU, and Transmission does most of its work on a single CPU thread. The
measurements are in [DEV-NOTES](docs/DEV-NOTES.md#file-server-performance).

### Can I save downloads somewhere other than the Downloads folder?

Yes, any folder on the drive works. Pick it when adding a download.

### What happened to ksmbd?

Version 1.2 included ksmbd, an SMB server that runs inside the Linux kernel. Stopping it crashed
the router, so 1.3.0 removed it. It wasn't faster than Samba anyway.
[The full story](docs/DEV-NOTES.md#ksmbd-crashes-the-router-when-it-stops).

### Where's the detailed documentation?

- [Installation & reference](docs/INSTALL.md): flashing, upgrading, network setup, hardware
- [File server guide](files/usb-fileserver/README.md) and [download box guide](files/download-box/README.md)
- [Developer notes](docs/DEV-NOTES.md): measurements, investigations, build details
- [Test report](TESTING.md)

## Building from source

```sh
./build_in_docker.sh
```

This builds the image in Docker (works on Apple Silicon and Intel Macs) and copies it to `output/`.
The first build takes a few hours; later ones only rebuild what changed. Details and Linux steps:
[Building from source](docs/INSTALL.md#building-from-source).

## Thanks

- [Anand (@Asjohn720)](https://github.com/Asjohn720) for the original JCOW414 OpenWrt port: the
  device tree, flash layout, root-access tools, `.trx` packaging and flashing guide this is built on
- [zke-7D6](https://github.com/zke-7D6/jio-jcow414-research) for the hardware teardown, UART pinout
  and bootloader research
- [gpsarathy](https://github.com/gpsarathy/JioFiber-Home-Gateway) for the firmware archive and
  decryption research
- [itsyourap / JFC-Group](https://github.com/JFC-Group/JF-Customisation) for the per-device key
  research behind root access on newer firmware
- [Sirherobrine23](https://github.com/Sirherobrine23/openwrt) and the EcoNet / Airoha Linux
  developers for the platform support
- [The OpenWrt Project](https://openwrt.org)

## License

[MIT](LICENSE), inherited from the original project. OpenWrt itself is licensed under the GPL.
Jio, JioFiber, Reliance and Sercomm are trademarks of their owners, used only to identify the
hardware; see the [legal notice](docs/INSTALL.md#legal-disclaimer--fair-use-notice).
