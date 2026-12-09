# Developer Notes: USB File Server Edition

Engineering notes from building and tuning the **USB File Server Edition** of OpenWrt for the
Sercomm JioFiber JCOW414. They cover what was built, what was measured and what was ruled out,
so nobody has to repeat the same investigations. For setup instructions see
[`files/usb-fileserver/README.md`](../files/usb-fileserver/README.md).

- [Build environment](#build-environment)
- [Upgrading from an existing OpenWrt install](#upgrading-from-an-existing-openwrt-install)
- [USB 3.0 investigation: hardware is USB 2.0 only](#usb-30-investigation-hardware-is-usb-20-only)
- [File-server performance](#file-server-performance)
- [SMB signing on macOS](#smb-signing-on-macos)
- [ksmbd vs Samba4](#ksmbd-vs-samba4)
- [Where the read limit comes from](#where-the-read-limit-comes-from)
- [Known issues](#known-issues)
- [Useful diagnostics](#useful-diagnostics)

---

## Build environment

- **Host:** macOS on Apple Silicon, building in Docker (`ubuntu:22.04`, `--platform linux/amd64`,
  emulated via Rosetta). Script: [`build_in_docker.sh`](../build_in_docker.sh).
- **Source:** `git clone --depth=1 -b airoha https://github.com/Sirherobrine23/openwrt.git`
- **Config:** [`openwrt/setup_config_usb.sh`](../openwrt/setup_config_usb.sh) (based on upstream `setup_config.sh`).
- **Why a named Docker volume:** the macOS filesystem is case-insensitive, which breaks the OpenWrt
  build. A Docker named volume is case-sensitive and also keeps the build tree between runs.
- **Build times (Rosetta emulation, 11 cores):** the first full build took about 4–5 hours.
  Later builds reuse the toolchain and already-built packages, and the script skips
  `feeds update` once feeds exist (create `.force-feeds-update` in the repo root to force an
  update), so only changed packages are rebuilt.
- **Parallel build race:** `make -j$(nproc)` failed once with a race condition. The script now
  retries in parallel once, then falls back to `-j1`.
- **Note:** the image recipe `Device/jiofiber_jcow414` builds `en7528_jiofiber_jcow414.dts` from the
  OpenWrt tree. The repo's `openwrt/en7528-sercomm-jcow414.dts` is copied in by the build script
  but isn't the one used for this device profile.
- `shadow-useradd` is selected in the config but doesn't end up in the image, so users are
  created by hand (see the setup guide).

## Upgrading from an existing OpenWrt install

This upgrade path has been tested on a router that was already running OpenWrt from Bank 1:

1. Back up settings, including custom files listed in `/etc/sysupgrade.conf`:
   ```sh
   echo /etc/hotplug.d/block/10-automount >> /etc/sysupgrade.conf   # once
   sysupgrade -b /tmp/backup.tar.gz
   ```
   Copy `/tmp/backup.tar.gz` off the router. It contains password hashes and keys, so keep it private.
2. Serve the `.trx` from your computer (`python3 -m http.server 8000`), then on the router:
   ```sh
   cd /tmp && wget http://<your-computer-ip>:8000/<image>.trx -O openwrt.trx
   mtd -f write /tmp/openwrt.trx tclinux
   reboot
   ```
   You don't need `sys bootflag swap`, because Bank 1 is already active.
3. The flash **resets the configuration**. The router comes back at `192.168.1.1`. If your main
   router also uses `192.168.1.1`, unplug the uplink cable first and connect directly.
4. Restore the backup in LuCI under **System → Backup / Flash Firmware → Restore backup**.
   The router reboots with your previous settings.

## USB 3.0 investigation: hardware is USB 2.0 only

**Conclusion: on this board both USB ports are USB 2.0 only.** The connectors have only the four
USB 2.0 contacts and no second row of five SuperSpeed contacts, so the SoC's SuperSpeed lane never
reaches a connector. No software change can enable USB 3.0 here.

How we got there, for anyone with a different board revision:

- **Device tree:** the original assumption was that the DTS lacked the USB3 PHY. That's wrong.
  `en7528.dtsi` already defines `usb_phy: usb-phy@1fa80000` (`econet,en7528-usb-phy`), and the
  xHCI node has `phys = <&usb_phy PHY_TYPE_USB2>, <&usb_phy PHY_TYPE_USB3>`. The kernel has
  `CONFIG_PHY_EN7528_USB=y` and `CONFIG_USB_XHCI_MTK=y`.
- **Runtime:** the controller registers a SuperSpeed root hub with one port. In xHCI debugfs
  (`/sys/kernel/debug/usb/xhci/1fb90000.usb/ports/port01/portsc`) that port is
  `Powered, Not-connected, Link:RxDetect`: it keeps polling for a USB 3.0 receiver and never finds
  one. It is paired with USB 2.0 root port 1, and USB 3.0 drives plugged in there still enumerate
  at high speed (480 Mbps).
- **Driver:** the EN7528 USB PHY driver in the OpenWrt tree
  (`914-phy-add-en7528-usb-phy-driver.patch`) does very little for the USB 3.0 lane. It only
  tunes RX impedance at offset `0xb2c` and doesn't configure the U3 PLL. A more complete EcoNet
  USB PHY driver was posted to LKML in May 2026
  ([phy: econet: Add EcoNet USB PHY](https://lkml.iu.edu/2605.2/03199.html)); it programs the
  U3 PLL for 25 MHz crystals. Its EN7528 testing was USB 2.0 only, so nobody has publicly
  confirmed SuperSpeed on EN7528 yet. This only matters for boards that actually wire the
  SuperSpeed lanes.
- **Check your own unit:** look into the port. A USB 3.0 Type-A port has a second row of five
  contacts at the back.

## File-server performance

Test setup: 2.5" USB HDD (NTFS, JMicron enclosure), Gigabit Ethernet to the main router, Mac on
Wi-Fi 6 (5 GHz, 1020 Mbps link). Transfers of 500 MB, timed with `dd`.

| Measurement | Result | Notes |
| :--- | :--- | :--- |
| Raw USB read on the router | **~42 MB/s** | `dd if=/dev/sda of=/dev/null bs=1M`, normal USB 2.0 ceiling |
| Samba4 read (SMB 3.1.1, signed) | **~24–26 MB/s** | |
| Samba4 write (SMB 3.1.1, signed) | **~14–17 MB/s** | |
| Samba4 over a 100 Mbps link | ~10–11 MB/s | caused by a damaged cable; see below |

- **CPU:** the EN7528 has 2 cores × 2 threads, so in `top` one fully busy thread shows as **25%**.
  During a copy `smbd` reached ~32% (Samba hands disk I/O to helper threads), with up to ~47%
  of CPU time spent waiting for the USB disk. The limit is a mix of CPU (Samba, SMB signing,
  NTFS) and the USB disk.
- **Check the Ethernet link first.** A damaged cable negotiated 1 Gbps, dropped and fell back to
  100 Mbps without any obvious error, which capped transfers at ~11 MB/s. Check with
  `cat /sys/class/net/lan*/speed` and `dmesg | grep -i "link is"`.
- **Samba tuning** (`use sendfile`, `min receivefile size`): no measurable gain for macOS clients,
  because both features are disabled on signed connections. Kept because it's harmless.
- **Data integrity:** a 200 MB region of a test file had the same checksum on the router and
  over SMB, before and after tuning.
- **Next steps for speed:** ext4 instead of NTFS on the data drive, and a wired client (see
  [Where the read limit comes from](#where-the-read-limit-comes-from)). ksmbd turned out to perform
  about the same as Samba ([ksmbd vs Samba4](#ksmbd-vs-samba4)).
- **Testing tip:** BusyBox `nc` hits the CPU limit at ~11 MB/s on this SoC, so it isn't usable for
  network throughput tests. BusyBox `find` doesn't understand `-size +100M`; use `+102400k`.

## SMB signing on macOS

macOS 27 signs SMB 3.1.1 connections (`AES_128_GMAC`) regardless of configuration. Signing stayed
on with each of the following:

- `signing_required=no` in `~/Library/Preferences/nsmb.conf` (per-server and `[default]`)
- `signing_required=no` in `/etc/nsmb.conf` (per-server `[<router-ip>]` and `[default]`)
- a fresh session (Samba restarted, no leftover connections)
- Samba `server signing = disabled`

Check the current state with `smbutil statshares -m /Volumes/<share> | grep CURR_SIGN`. The
algorithm depends on the server: macOS chose **AES-128-GMAC** with Samba4 and **AES-128-CMAC** with ksmbd.

## ksmbd vs Samba4

`v1.2-usb-ksmbd` ships both servers. To compare them fairly, the same 500 MB read and write were run
against each server from the same Mac. Total router CPU time came from `/proc/stat` deltas over each
transfer, which counts all kernel threads (ksmbd spreads its work over many `kworker` threads, so
per-process numbers in `top` are misleading).

| | Speed | Router CPU busy (4 threads) | CPU time per 100 MB |
| :--- | :--- | :--- | :--- |
| Samba4 read | 21.6 MB/s | 36.9% | 6.83 s |
| ksmbd read | 21.3 MB/s | 35.0% | 6.59 s |
| Samba4 write | 15.8 MB/s | 34.8% | 8.82 s |
| ksmbd write | 18.3 MB/s | 34.9% | 7.67 s |

Idle router: 1.5% busy.

- **About the same overall:** ~4% less CPU per MB on reads and ~13% less on writes with ksmbd
  (single comparison run, so within noise for reads).
- **Signing algorithm:** macOS signs ksmbd sessions with AES-CMAC, which is more expensive than the
  AES-GMAC it uses with Samba. That likely cancels out much of the benefit of running in the kernel.
- **macOS quirk:** ksmbd logs repeated `ksmbd: Invalid lock range requested` for lock requests from
  macOS. Transfers worked and data checksums matched, but Samba is the more mature choice for Macs.
- ksmbd's OpenWrt init script only sets `smb2 max read/write` on routers with less than 256 MB of RAM.
  The JCOW414 uses ksmbd's large defaults.

## Where the read limit comes from

Reads landed at ~20–23 MB/s in every configuration (Samba, ksmbd, macOS AWDL on or off), so a
fixed limit sits somewhere outside the SMB server:

| Test | Result |
| :--- | :--- |
| Router reads the file locally from the HDD (NTFS) | ~42 MB/s |
| Router re-reads it from RAM | ~125 MB/s |
| **Mac reads that RAM-cached data over SMB** | **19.4 MB/s**, router CPU ~60% idle |

So neither the disk nor the router's CPU set the limit here. The bottleneck is on the network path
from the router to the Mac. In this setup that path went JCOW414 → cable → main (ISP) router →
Wi-Fi 6 → Mac. Ping showed regular latency spikes (3 ms minimum, up to 76–286 ms) on the Wi-Fi hop,
which hurts SMB's request/response pattern much more than raw link speed suggests. Turning off AWDL
(`sudo ifconfig awdl0 down`) didn't change read speed. A wired client test, still to be done, would
show whether the limit is the Wi-Fi/main-router path or the JCOW414's own Ethernet transmit path.

## Known issues

- **Wi-Fi client (repeater) mode fails:** joining another Wi-Fi network fails with
  `Failed to bring up device phy1-sta0: Could not set the interface flags`. Both radios
  (MT7603E 2.4 GHz, MT7663/MT7613 5 GHz) load firmware, support `managed` mode and can bring up a
  client interface by hand, so the problem is likely in how the Wi-Fi scripts create the
  interface. Not diagnosed further.
- **No `useradd`:** see the setup guide for creating users by hand.
- **ksmbd + macOS:** `Invalid lock range requested` kernel messages (see [ksmbd vs Samba4](#ksmbd-vs-samba4)).
- **AppleDouble files:** macOS can't delete `._*` files over SMB; remove leftovers on the router.
- **Missing tools on the image:** no `devmem`, `lsusb`, `smbstatus` or `diff`. Use sysfs, xHCI
  debugfs and `testparm` instead.

## Useful diagnostics

```sh
# Ethernet link speed per port (1000 = gigabit, -1 = no link)
for i in lan1 lan2 lan3 lan4; do echo "$i $(cat /sys/class/net/$i/speed)"; done
dmesg | grep -i "link is"

# USB device speeds (480 = USB 2.0 high-speed, 5000 = USB 3.0)
for d in /sys/bus/usb/devices/[0-9]-*; do echo "$d $(cat $d/speed) $(cat $d/product)"; done

# xHCI port state (USB 3.0 port is port01)
for p in /sys/kernel/debug/usb/xhci/*/ports/*; do echo "$p: $(cat $p/portsc)"; done

# Raw USB read speed (read-only)
dd if=/dev/sda of=/dev/null bs=1M count=256 skip=20000

# Which SMB server owns port 445 (smbd = Samba, "-" = ksmbd in the kernel)
netstat -tlnp | grep ":445 "

# Effective Samba settings / generated ksmbd config
testparm -sv /var/etc/smb.conf | grep -iE "sendfile|receivefile|signing|aio"
cat /var/etc/ksmbd/ksmbd.conf

# Total router CPU over an interval (compare two snapshots of the first line)
head -1 /proc/stat
```
