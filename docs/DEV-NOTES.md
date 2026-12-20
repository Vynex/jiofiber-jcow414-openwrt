# Developer Notes: OpenWrt-Vynex

Engineering notes from building and tuning **OpenWrt-Vynex** (the USB NAS and download-box builds,
formerly "USB File Server Edition") for the Sercomm JioFiber JCOW414. They cover what was built, what was measured and what was ruled out,
so nobody has to repeat the same investigations. For setup instructions see
[`files/usb-fileserver/README.md`](../files/usb-fileserver/README.md).

- [Build environment](#build-environment)
- [Upgrading from an existing OpenWrt install](#upgrading-from-an-existing-openwrt-install)
- [USB 3.0 investigation: hardware is USB 2.0 only](#usb-30-investigation-hardware-is-usb-20-only)
- [File-server performance](#file-server-performance)
- [SMB signing on macOS](#smb-signing-on-macos)
- [ksmbd vs Samba4](#ksmbd-vs-samba4)
- [ksmbd crashes the router when it stops](#ksmbd-crashes-the-router-when-it-stops)
- [Diagnosing freezes and crashes](#diagnosing-freezes-and-crashes)
- [Download box notes](#download-box-notes)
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
- **Branding (1.3.0+):** `CONFIG_VERSION_DIST="OpenWrt-Vynex"` and `CONFIG_VERSION_NUMBER` (semver)
  set the name shown in LuCI, the login banner, `/etc/os-release` and the image file names
  (`openwrt-vynex-<version>-…`). The home, support, bug and firmware URLs point to this repo.
  Releases up to `v1.2-usb-ksmbd` were built with upstream's `OpenWrt-Asjohn720` name.
- **Image overlay (1.3.0+):** OpenWrt copies a `files/` directory in the build tree over the root
  filesystem of the image. `build_in_docker.sh` assembles it from `openwrt/files/` (first-boot defaults
  in `etc/uci-defaults/99-openwrt-vynex`, the `usb-automount` boot service, and a `distfeeds.list` that
  disables the official package feeds) plus the hot-plug script, `vsftpd.conf` and
  `setup-download-box` from `files/`, so each script has a single source.
- **Why the package feeds are off:** the image's kernel is custom, so kernel modules from the official
  snapshot feeds won't load, and `apk upgrade` could replace system packages with incompatible ones.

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
3. The flash **resets the configuration**, so the router comes back at its default address,
   `192.168.1.1`, until you restore the backup. (If another device on your network already uses that
   address, connect your computer straight to the router for this step.)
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

Test setup: 3.5" SATA HDD (NTFS) in a separately powered USB enclosure (JMicron bridge), Gigabit Ethernet to the main router, Mac on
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

> ksmbd was **removed in 1.3.0** (see the next section). This comparison is kept for reference.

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

## ksmbd crashes the router when it stops

**Symptom:** with ksmbd enabled (`v1.2-usb-ksmbd`), the router went dark at random times (LED off,
unreachable) and only came back after a power cycle. It never happened with Samba4 (`v1.1-usb`).

**Cause (captured on 2026-12-17):** a kernel crash while ksmbd was being stopped:

```
ksmbd: Stopping Ksmbd userspace service.
kernel: Reserved instruction in kernel code[#1]:
kernel: CPU: 2 UID: 0 PID: 9941 Comm: modprobe Tainted: G           O        6.18.64 #0
```

- ksmbd's service script (`/etc/init.d/ksmbd`, `stop_service`) **unloads the kernel module**
  (`rmmod ksmbd`) on every stop and restart. The crash happens in that unload. "Reserved instruction
  in kernel code" is typical of executing code that has just been freed.
- It doesn't happen on every restart (many restarts on 2026-12-09 went fine), so it looks like a race,
  more likely after the server has been in use.
- **Why it seemed random:** the script restarts ksmbd on any LAN interface update
  (`procd_add_reload_interface_trigger`). With the LAN set to DHCP client, every lease renewal can
  trigger a restart and a crash.
- **Why the LED went off:** with the default `kernel.panic=3` the kernel reboots 3 s after the crash,
  and that crash-reboot ended in a dead state (LED off) until the power was cycled. A normal
  `reboot` comes back fine. With `kernel.panic=0` the router instead stays halted with the LED on,
  which is how the crash was confirmed as a software crash.
- **Collateral damage:** a file written seconds before the crash (the hot-plug script) was 0 bytes
  after the power cycle, because it hadn't been flushed to flash yet.

**Fix:** ksmbd was removed from the image in 1.3.0. On v1.2, use Samba4. To switch without
triggering the crash, don't stop ksmbd; disable it and reboot:

```sh
/etc/init.d/ksmbd disable && /etc/init.d/samba4 enable && sync && reboot
```

The ksmbd module still loads at boot afterwards, but nothing uses or unloads it.

## Diagnosing freezes and crashes

OpenWrt keeps logs in RAM, so they are lost when the power is cut. These steps captured the ksmbd crash:

1. **Send the system log to another computer** (kernel messages included):
   ```sh
   uci set system.@system[0].log_ip='<computer-ip>'
   uci set system.@system[0].log_port='5140'
   uci set system.@system[0].log_proto='udp'
   uci commit system && /etc/init.d/log restart
   ```
   On the computer, any UDP syslog receiver works (a 10-line Python script listening on UDP 5140 is enough).
2. **Add a heartbeat**, so the time of death is known even if nothing else is logged: a small script
   started from `/etc/rc.local` with `start-stop-daemon -S -b -x /root/heartbeat.sh` that runs
   `logger -t hb "up=... load=... memavail=..."` every 10 seconds.
3. **Tell crashes from power problems:** `echo kernel.panic=0 > /etc/sysctl.d/99-diag-panic.conf`. A
   software crash then leaves the router halted with the LED **on**; a power or hardware reset turns
   it **off**. Remove the file afterwards.
4. **Things that were ruled out along the way:** the board warm-reboots fine with `reboot`; there is no
   hardware watchdog (`/dev/watchdog` missing) and no crash-log storage (no pstore); no scheduled jobs;
   waking a spun-down drive caused no errors.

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

## Download box notes

OpenWrt-Vynex `1.3.0` adds Transmission 4.1.3 and aria2 1.37.0 + AriaNg 1.3.15. Setup:
[files/download-box](../files/download-box/README.md). Things that weren't obvious:

- **aria2 needs `ca_certificate` set via its own UCI option.** aria2 isn't built with the CA bundle
  location, so every `https://` download fails with `unable to get local issuer certificate`. Setting
  `ca-certificate=` through `extra_settings` isn't enough: the init script runs aria2 in a procd jail and
  only mounts the bundle into the jail when it comes from the `ca_certificate` option.
- **Package defaults keep state in RAM.** Transmission's default `config_dir` is `/tmp/transmission`,
  so torrents would be forgotten at every reboot, and both programs default to download folders on
  RAM or flash. The setup script moves state to `<drive>/.downloadbox/` and downloads to `<drive>/Downloads/`.
- **Never let them run without the drive.** Both services are disabled at boot. The hot-plug script
  starts them when the drive holding their download folder appears, and stops them before unmounting.
  Otherwise a missing drive would make them write into the router's ~20 MB of free flash.
- **Transmission needs a few seconds to stop** (saving resume data, telling trackers). The hot-plug
  script waits up to 20 s for each program to exit before unmounting. Note that
  `transmission-daemon` shows up as `transmission-da` (15-character process names), so the wait
  matches the full command line (`pgrep -f "^/usr/bin/transmission-daemon"`).
- **Both services are jailed to their configured folders.** Their init scripts (`procd_add_jail`) only
  mount the config and download folder, so choosing another folder in the web UI (e.g. `Media/Movies`)
  fails because the path doesn't exist inside the jail. The setup script patches both init scripts to
  also mount the folders in a new `jail_rw_dirs` option (set to the drive). Package upgrades overwrite
  the init scripts, so re-run the setup script after upgrading.
- **Boot-time device events are too early** for the hot-plug script (it never ran at boot), so its
  "add" step is re-run for each USB partition once boot has finished: by the `usb-automount` service
  (`START=99`) in 1.3.0, or a line in `/etc/rc.local` on older images.
- **NTFS permissions:** `ntfs3` doesn't store Linux permissions, and the default mount let only root
  write inside existing folders. Mounting with `umask=000` lets the download programs (which run as
  their own users) and SMB/FTP users all read and write.
- **Turn uTP off.** With uTP on, a torrent ran at **1.95 MB/s**: only 3 TCP peers, Transmission at 46% of
  one CPU thread and the router 83% idle. uTP's congestion control runs in userspace and backs off on any
  latency, so it throttled itself rather than hitting a hardware limit. With `utp_enabled=false` the same
  torrent reached **7.1 MB/s** (12 TCP peers, Transmission at 97% of one thread). A desktop PC got ~11 MB/s
  on the same torrent.
- **Turn pre-allocation off.** With `preallocation=1`, adding a 6.9 GB torrent wrote the whole file to the
  NTFS drive before downloading, and the RPC/web UI stopped answering for minutes (connections piled up in
  the listen queue). `preallocation=0` avoids this.
- **Encryption (optional):** `encryption=0` (prefer unencrypted, still accepts encrypted peers) measured
  7.3 / 8.1 / 8.9 MB/s against 7.1 MB/s with the default `1`. That's a 10–25% gain, though partly the swarm
  speeding up over time. Not made a default because some ISPs throttle unencrypted BitTorrent.
- **Ceiling:** Transmission's main loop is single-threaded, and at ~8–9 MB/s it uses a full CPU thread
  while the router is still ~65% idle overall. That's the torrent limit on this SoC.
- **Incoming connections:** behind a main router without port forwarding, BitTorrent still works with
  outgoing connections only, as the numbers above show.
- **Installing on a running router:** these are userspace packages, so they can be installed onto an
  existing `v1.2` image with `apk add` from the build's output (same signing key), with no reflash.

## Known issues

- **Wi-Fi client (repeater) mode fails:** joining another Wi-Fi network fails with
  `Failed to bring up device phy1-sta0: Could not set the interface flags`. Both radios
  (MT7603E 2.4 GHz, MT7663/MT7613 5 GHz) load firmware, support `managed` mode and can bring up a
  client interface by hand, so the problem is likely in how the Wi-Fi scripts create the
  interface. Not diagnosed further.
- **No `useradd`:** see the setup guide for creating users by hand.
- **v1.2 only, ksmbd can crash the router** when it stops or restarts, including on DHCP renewals
  ([details](#ksmbd-crashes-the-router-when-it-stops)). Removed in 1.3.0.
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
