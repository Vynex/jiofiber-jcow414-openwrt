# JioFiber JCOW414 OpenWrt - Hardware & Feature Testing Report

[![Target Device](https://img.shields.io/badge/Device-Sercomm%20JCOW414-blue.svg)](#)
[![SoC](https://img.shields.io/badge/SoC-EcoNet%20EN7528HU-orange.svg)](#)
[![Kernel](https://img.shields.io/badge/Kernel-6.18.55-green.svg)](#)
[![Wi-Fi Status](https://img.shields.io/badge/Wi--Fi-Dual--Band%20Verified-brightgreen.svg)](#phase-3-wi-fi-radios-24-ghz--5-ghz)
[![LAN Status](https://img.shields.io/badge/LAN-4x%201Gbps%20PASSED-blueviolet.svg)](#phase-1-lan--switch-performance-test)
[![Main Documentation](https://img.shields.io/badge/Docs-README.md-yellow.svg)](README.md)

This document tracks physical hardware testing, peripheral bringup, driver verification, and operational stability of **OpenWrt 23.05 (Kernel 6.18.55)** on the **Sercomm JioFiber JCOW414 / JCO4032** home gateway. Phases 1–7 come from the original port; Phases 5 (USB 3.0 findings), 8 and 9 were added by the **OpenWrt-Vynex** fork (kernel 6.18.64).

> 📖 **Flashing Guide & Source Code:** Return to the primary [Project Documentation (README.md)](README.md).

---

## 📋 Testing Matrix Overview

| Phase | Feature / Component | Expected Behavior | Status | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **Phase 1** | **Ethernet Switch & LAN Ports** | All 4 LAN ports link at 1 Gbps Full-Duplex | **PASSED** | DSA ports `lan1`-`lan4` auto-bridged to `br-lan` with full Gigabit routing |
| **Phase 2** | **System & SSH Management** | Web LuCI dashboard + Dropbear SSH login | **PASSED** | Root access confirmed, LuCI active at `192.168.1.1` |
| **Phase 3** | **Wi-Fi 2.4 GHz (MT7603E)** | 802.11b/g/n AP broadcasting, client connection | **PASSED** | Broadcasting on Channel 6, full signal on mobile client |
| **Phase 3** | **Wi-Fi 5 GHz (MT7613BE)** | 802.11a/n/ac AP broadcasting, client connection | **PASSED** | Broadcasting on Channel 44 (802.11ac, VHT80), full signal on mobile client |
| **Phase 4** | **Hardware LEDs (LAN GPHY & Status)** | Link & Activity blinking on Ethernet | **PASSED** | Green & Amber LAN port LEDs verified blinking with traffic |
| **Phase 4b** | **Buttons (Reset & WPS)** | Push button interrupts captured | **PENDING** | To test via `logread` and `evtest` |
| **Phase 5** | **USB Host** | Mass storage mount and VBUS power control | **PASSED (USB 2.0)** | Both ports work at USB 2.0 high-speed. USB 3.0 is **not wired** on the board (see Phase 5 notes) |
| **Phase 8** | **USB File Server (fork)** | SMB + FTP sharing of USB drives | **PASSED (Samba4)** | Samba4 + vsftpd, hot-plug auto-mount/share. ksmbd **FAILED**: crashes the kernel when stopped |
| **Phase 9** | **Download Box (fork)** | Transmission + aria2 downloading to USB | **PASSED** | HTTPS and BitTorrent downloads, web UIs, start/stop with the drive, survives reboot |
| **Phase 6** | **Settings Persistence & Reboot** | Overlayfs config survives power cycle | **PASSED** | UBIFS `rootfs_data` overlay active, `/etc/config` persists across reboots |
| **Phase 7** | **Throughput & NAT Performance** | Speedtest saturation under heavy load | **PENDING** | Bandwidth testing via iperf3 / fast.com |

---

## 🔍 Detailed Test Logs & Findings

### Phase 1: LAN & Switch Performance Test
* **Status:** **PASSED** (100% Verified)
* **Observations:**
  - Internal EcoNet switch ports 1 to 4 configured with DSA driver (`lan1`, `lan2`, `lan3`, `lan4`).
  - Auto-bridged into `br-lan` out of the box with default gateway `192.168.1.1`.
  - PC connected via CAT6 Ethernet negotiated 1000 Mbps Full-Duplex instantly.
  - LAN switching throughput and internal packet forwarding verified without packet drops.

### Phase 2: System Management & SSH Security
* **Status:** **PASSED** (100% Verified)
* **Observations:**
  - LuCI web dashboard accessible at `http://192.168.1.1`.
  - Admin root password set and authenticated properly.
  - SSH (`dropbear`) active and accessible on port 22.
  - Full 432 MB usable DDR3 RAM and all 4 CPU VPEs visible and active in system resource monitors.

### Phase 3: Wi-Fi Radios (2.4 GHz & 5 GHz)
* **Status:** **PASSED** (100% Fully Verified Dual-Band AP)
* **Hardware:**
  - **2.4 GHz Radio:** MediaTek MT7603E (PCIe Bus 0, `14c3:7603`)
  - **5 GHz Radio:** MediaTek MT7613BE (PCIe Bus 1, `14c3:7663`)
* **Verified Findings:**
  - **5 GHz (MT7613BE):** **PASSED**! Broadcasting on Channel 44 (802.11ac, VHT80), maximum signal strength, BSSID `b4:a7:c6:58:fc:0b`.
  - **2.4 GHz (MT7603E):** **PASSED**! Broadcasting on Channel 6 (802.11b/g/n, HT20, WPA2-PSK), maximum signal strength, BSSID `b4:a7:c6:58:fc:0a`.
  - Verified live on Android and iOS client devices: both `JioFiber_OpenWrt_2.4G` and `JioFiber_OpenWrt_5G` appear simultaneously in client scans with full signal bars.
  - 512-byte factory EEPROM (`RT30xxEEPROM.bin`) confirmed matching byte-for-byte in MT7603 driver memory.

### Phase 4: Hardware Peripherals (LAN GPHY LEDs & Status LEDs)
* **Status:** **PASSED** (100% Verified)
* **Observations:**
  - Internal MT7530 switch GPHY hardware LED pinmux active (`gpio30` to `gpio37`).
  - Green (Gigabit Link) and Amber (Traffic Activity) LEDs blinking properly on physical cable connection and data transfer.
  - Front panel status LEDs (Red, Green, Blue) mapped to GPIO 27, 25, 23.

### Phase 5: USB Port & Storage
* **Status:** **PASSED for USB 2.0**. USB 3.0 is not available on this board.
* **Observations:**
  - `xhci-mtk 1fb90000.usb` probed with USB 3.1 Enhanced SuperSpeed support.
  - Dual independent 5V VBUS regulators mapped and active:
    - Port 1: `pinctrl 9` GPIO control.
    - Port 2: `pinctrl 11` GPIO control (always-on regulator).
  - Both USB bus 1 (USB 2.0 Hub, 2 ports) and bus 2 (USB 3.0 Hub, 1 port) registered in kernel dmesg.
* **Fork findings (USB 3.0):**
  - USB 3.0 drives (Kingston DataTraveler 3.0, SanDisk 3.2 Gen1, JMicron HDD enclosure) all enumerate at **480 Mbps (high-speed)** in both ports.
  - The SuperSpeed root port stays in `Link:RxDetect` (xHCI debugfs): it never detects a USB 3.0 receiver.
  - Physical inspection: both connectors have only the 4 USB 2.0 contacts, with **no SuperSpeed contact row**, so the board doesn't wire USB 3.0. The controller's SuperSpeed capability is unused.
  - Raw read throughput: ~42 MB/s (normal USB 2.0 ceiling). Full analysis in [docs/DEV-NOTES.md](docs/DEV-NOTES.md#usb-30-investigation-hardware-is-usb-20-only).

### Phase 6: Persistence & Reboot
* **Status:** **PASSED** (100% Verified)
* **Observations:**
  - MTD concatenation (`tclinux_rootfs` + `unknown` -> `virtual_flash`) forms 43 MiB UBI partition.
  - UBIFS volume `rootfs_data` mounts smoothly as writable overlayfs.
  - All UCI configuration changes survive soft reboots and cold power cycles.

### Phase 8: USB File Server (fork: `v1.1-usb`, `v1.2-usb-ksmbd`)
* **Status:** **PASSED**
* **Setup:** 3.5" SATA HDD in a separately powered USB enclosure (NTFS via `ntfs3`) + ext4 flash drive, Gigabit Ethernet, macOS client on Wi-Fi 6.
* **Observations:**
  - Hot-plug script mounts drives at `/mnt/<LABEL>` and creates/removes SMB shares on plug/unplug; fstab mounts them at boot.
  - FTP (vsftpd, chrooted to `/mnt`) and SMB (Samba4, guest access disabled) work with an authenticated user.
  - SMB 3.1.1 from macOS: **~24–26 MB/s read, ~14–17 MB/s write**. Limited by CPU (Samba, SMB signing, NTFS) and USB 2.0.
  - Data integrity verified: the same 200 MB file region has identical checksums on the router and over SMB.
  - With a damaged Ethernet cable the link silently fell back to 100 Mbps (~11 MB/s); a good cable restored 1 Gbps.
  - **ksmbd (`v1.2-usb-ksmbd`):** serves the same shares with authenticated users; data checksums match. Same Mac and files: ~21 MB/s read and ~18 MB/s write, about the same as Samba (ksmbd used ~4% less router CPU per MB on reads and ~13% less on writes). macOS triggers `Invalid lock range requested` kernel messages with ksmbd.
  - **ksmbd stability: FAILED.** Stopping or restarting ksmbd unloads its kernel module, which crashed the kernel (`Reserved instruction in kernel code`, process `modprobe`) and left the router dead until power-cycled. Its service restarts on LAN/DHCP updates, so this caused seemingly random outages. Samba4 is recommended. [Details](docs/DEV-NOTES.md#ksmbd-crashes-the-router-when-it-stops)
  - Hot-plug script (v1.2) tested with simulated plug/unplug events: no duplicate shares for drives already mounted at boot, and shares are removed even when the drive was already unmounted.
* **Details:** [docs/DEV-NOTES.md](docs/DEV-NOTES.md#file-server-performance) · Setup guide: [files/usb-fileserver/README.md](files/usb-fileserver/README.md)

### Phase 9: Download Box (fork: `v1.3.0`)
* **Status:** **PASSED**
* **Setup:** Transmission 4.1.3 and aria2 1.37.0 + AriaNg 1.3.15, configured with [`setup-download-box.sh`](files/download-box/setup-download-box.sh); same drive and network as Phase 8, Samba4 as SMB server.
* **Observations:**
  - **aria2:** HTTPS download completed after setting `ca_certificate` (without it: `unable to get local issuer certificate`). AriaNg loads at `/ariang`; RPC answers on port 6800.
  - **Transmission:** added a Debian netinst torrent by HTTPS URL; reached ~3.2 MB/s from 55 peers within a minute, with no incoming port forwarding. Router ~78% idle, Transmission ~12% CPU. The web UI rejects requests without a password (HTTP 401).
  - **Throughput tuning (real-world torrent, same one a desktop PC downloads at ~11 MB/s):** uTP on: 1.95 MB/s (3 TCP peers, Transmission 46% of one thread). uTP off: 7.1 MB/s (12 peers, 97%). uTP off + prefer-unencrypted: 7.3–8.9 MB/s (18–21 peers, ~one full thread). The ceiling is Transmission's single main thread. Pre-allocation of a 6.9 GB file left the web UI unresponsive for minutes; it's now off.
  - Downloads land in `Downloads/Transmission` and `Downloads/aria2`; state is kept on the drive in `.downloadbox/`. Downloaded files can be deleted over SMB.
  - **Drive handling:** a simulated unplug stops both programs (waiting ~5 s for Transmission to exit) before unmounting; replugging starts them again. After a reboot both start automatically via `/etc/rc.local`.
* **Details:** [docs/DEV-NOTES.md](docs/DEV-NOTES.md#download-box-notes) · Guide: [files/download-box/README.md](files/download-box/README.md)

---

## 👨‍💻 Tested & Maintained By

**Original port (Phases 1–7):**

* **Anand ([@Asjohn720](https://github.com/Asjohn720))**
  - 🌐 **GitHub:** [@Asjohn720](https://github.com/Asjohn720)
  - 🐦 **X (Twitter):** [@asjohn720](https://x.com/asjohn720)
  - 📸 **Instagram:** [@asjohn720](https://www.instagram.com/asjohn720)
**OpenWrt-Vynex fork (Phase 5 USB 3.0 findings, Phases 8–9):**

* **[@Vynex](https://github.com/Vynex)**: maintainer of this fork
