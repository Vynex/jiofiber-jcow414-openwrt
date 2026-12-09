# JioFiber JCOW414 OpenWrt: USB File Server Edition

[![Release](https://img.shields.io/github/v/release/Vynex/jiofiber-jcow414-openwrt?include_prereleases&label=Release)](https://github.com/Vynex/jiofiber-jcow414-openwrt/releases)
[![Upstream](https://img.shields.io/badge/Fork%20of-Asjohn720%2Fjiofiber--jcow414--openwrt-6e5494.svg)](https://github.com/Asjohn720/jiofiber-jcow414-openwrt)
[![SoC](https://img.shields.io/badge/SoC-EcoNet%20EN7528HU-blue.svg)](#-hardware-specifications)
[![Kernel](https://img.shields.io/badge/Kernel-6.18.64-green.svg)](https://kernel.org)
[![Arch](https://img.shields.io/badge/Arch-mipsel__24kc-orange.svg)](#-hardware-specifications)
[![USB](https://img.shields.io/badge/USB-2.0%20NAS%20(SMB%20%2B%20FTP)-informational.svg)](files/usb-fileserver/README.md)
[![OpenWrt Wiki](https://img.shields.io/badge/OpenWrt%20Wiki-Sercomm%20JCOW414-006699.svg)](https://openwrt.org/toh/sercomm/jcow414)

A fork of **[Asjohn720/jiofiber-jcow414-openwrt](https://github.com/Asjohn720/jiofiber-jcow414-openwrt)**,
the community OpenWrt port for the **Sercomm JioFiber JCOW414 / JCO4032** router. This fork turns
the router into a small **USB NAS**: prebuilt images with USB storage, NTFS/ext4/exFAT support, an
SMB server (Samba4 or ksmbd) and FTP included, plus a hot-plug script that mounts and shares drives automatically.

> All credit for the device port (device tree, flash layout, root-access tools, `.trx` packaging)
> goes to **Anand ([@Asjohn720](https://github.com/Asjohn720))** and the contributors listed under
> [Credits](#-credits). This fork adds the file-server build, its documentation and the findings below.

![OpenWrt LuCI Dashboard on Sercomm JCOW414](docs/screenshots/Openwrt_dashboard.png)

---

## ✨ What this fork adds

| | Change | Details |
| :--- | :--- | :--- |
| 📦 | **USB File Server image** | USB mass storage + UAS, `ntfs3` / ext4 / exFAT, `block-mount`, `e2fsprogs`, `blkid`, `lsblk`, `fdisk`, **vsftpd**, **Samba4 + LuCI** |
| 🔌 | **Hot-plug auto-mount & auto-share** | Plug in a drive → mounted at `/mnt/<LABEL>` and shared over SMB (ksmbd or Samba, whichever is enabled). Unplug → unmounted and unshared. [Script](files/usb-fileserver/10-automount) |
| ⚡ | **ksmbd (in-kernel SMB server)** *(v1.2)* | A switchable alternative to Samba4. Both are in the image. [Comparison](files/usb-fileserver/README.md#performance-notes) |
| 🍎 | **macOS-friendly Docker build** | [`build_in_docker.sh`](build_in_docker.sh) builds on Apple Silicon/Intel Macs (case-sensitive volume, incremental rebuilds) |
| 🔍 | **USB 3.0 investigation** | The JCOW414's USB ports are **USB 2.0 only**: no SuperSpeed contacts on the connectors. [Details](docs/DEV-NOTES.md#usb-30-investigation-hardware-is-usb-20-only) |
| 📊 | **Measured file-server performance** | Real read/write numbers, CPU analysis and tuning notes. [Details](docs/DEV-NOTES.md#file-server-performance) |

---

## 📥 Downloads

Prebuilt images are on the **[Releases page](https://github.com/Vynex/jiofiber-jcow414-openwrt/releases)**.

| Release | SMB server | Status |
| :--- | :--- | :--- |
| [`v1.2-usb-ksmbd`](https://github.com/Vynex/jiofiber-jcow414-openwrt/releases/tag/v1.2-usb-ksmbd) *(latest)* | ksmbd or Samba4 (switchable) | ✅ Running on real hardware |
| [`v1.1-usb`](https://github.com/Vynex/jiofiber-jcow414-openwrt/releases/tag/v1.1-usb) | Samba4 | ✅ Running on real hardware |

Each release includes the factory `.trx` image (flashed with `mtd`), its SHA-256 checksum and the package manifest.

> [!NOTE]
> The base OpenWrt images without file-server packages are available from the
> [upstream releases](https://github.com/Asjohn720/jiofiber-jcow414-openwrt/releases).

---

## ⚡ Installation

### Already running OpenWrt on your JCOW414?

Back up, flash Bank 1 and restore. This is the tested path for this fork; see
[Upgrading from an existing OpenWrt install](docs/DEV-NOTES.md#upgrading-from-an-existing-openwrt-install).

```sh
sysupgrade -b /tmp/backup.tar.gz          # then copy it off the router
cd /tmp && wget http://<your-computer-ip>:8000/<image>.trx -O openwrt.trx
mtd -f write /tmp/openwrt.trx tclinux
reboot                                     # config resets; restore the backup in LuCI afterwards
```

### Still on stock Jio firmware?

Follow the full guide below (root access → flash → switch boot bank). It works the same with this
fork's images; just use the `.trx` from this fork's releases in Step 2.

### Then set up the file server

See **[files/usb-fileserver/README.md](files/usb-fileserver/README.md)** for the hot-plug script, user
creation, FTP and SMB configuration.

---

## 📊 Performance at a glance

Measured with a 2.5" USB HDD (NTFS) on Gigabit Ethernet, macOS client on Wi-Fi:

| | Read | Write |
| :--- | :--- | :--- |
| Raw USB 2.0 (on the router) | ~42 MB/s | – |
| Samba4 over SMB 3.1.1 | ~21–26 MB/s | ~14–17 MB/s |
| ksmbd over SMB 3.1.1 | ~21–23 MB/s | ~14–23 MB/s |

Samba4 and ksmbd perform about the same with a Mac (ksmbd used ~13% less router CPU per MB on
writes). In this setup the Wi-Fi network path, not the router, set the read limit. [Details](files/usb-fileserver/README.md#performance-notes)

- **USB 2.0 is the hard ceiling** (~40 MB/s). Realistic SMB targets are ~30–35 MB/s read and ~25–30 MB/s write.
- **Check your cable:** a damaged Ethernet cable silently fell back to 100 Mbps and capped transfers at
  ~11 MB/s. `cat /sys/class/net/lan*/speed` should show `1000`.
- **macOS always signs SMB connections**, which costs CPU on the router. This can't be turned off
  from the Mac ([details](docs/DEV-NOTES.md#smb-signing-on-macos)).

---

## 📖 Full Flashing Guide From Stock Firmware

*(From the upstream project.)* You do **not** need to open your router or solder serial wires.
Flashing is done entirely over the network using the stock web panel and a root Telnet shell.

### Step 1: Gain Root Access (Automated 1-Click Method)

> [!NOTE]
> **Why do this?** Modern Jio firmware versions (R2.41 / R2.52) lock the root account with randomized passwords. Downgrading to R2.15 allows us to decrypt the router's configuration file, inject a command that launches a root Telnet server, and set our own known password (`password`).

#### 1.1 Downgrade Router to R2.15
1. Download these two official signed firmware files to your computer:
   * **Firmware Image:** [`SRCMTF1_JCOW414_R2.15.img`](https://raw.githubusercontent.com/gpsarathy/JioFiber-Home-Gateway/master/Firmwares/JCOW414/2.15/SRCMTF1_JCOW414_R2.15.img) (or via [Jio OTA Mirror](http://fota.slv.fxd.jiophone.net/ONT/Sercomm/JCOW414/SRCMTF1_JCOW414_R2.15.img))
   * **Signature File:** [`SRCMTF1_JCOW414_R2.15.sig`](https://raw.githubusercontent.com/gpsarathy/JioFiber-Home-Gateway/master/Firmwares/JCOW414/2.15/SRCMTF1_JCOW414_R2.15.sig) (or via [Jio OTA Mirror](http://fota.slv.fxd.jiophone.net/ONT/Sercomm/JCOW414/SRCMTF1_JCOW414_R2.15.sig))
2. Open your browser and go to `http://192.168.29.1` (Default login: `admin` / `Jiocentrum` or your Wi-Fi password).
3. Navigate to: **Administrator** &rarr; **Maintenance** &rarr; **Firmware Upgrade**.
4. Select both files (`.img` and `.sig`) and click **Proceed**. Wait ~2–3 minutes while the router reboots into R2.15.

#### 1.2 Download Your Config Backup
1. After reboot, log back in to `http://192.168.29.1`.
2. Go to: **Administrator** &rarr; **Maintenance** &rarr; **Backup/Restore**.
3. Click the **Backup** button. Your browser downloads a file named like `RSVXXXXXXXXXXX_JCOW414.enc`.

> [!WARNING]
> This backup is tied to your device and may contain your ISP credentials. Never upload it or commit it to a public repository.

#### 1.3 Run 1-Click Auto-Patch Script
To inject the root payload into your downloaded backup:

* **On Windows (1-Click Standalone):**
  Download [`JioFiber_Universal_Root_Unlocker_For_Windows.bat`](tools/JioFiber_Universal_Root_Unlocker_For_Windows.bat).
  👉 **Drag & drop** your downloaded `RSV..._JCOW414.enc` file directly onto the `.bat` file (or double-click it!).

* **On Linux / macOS (Python):**
  ```bash
  python3 tools/JioFiber_Universal_Root_Unlocker_For_mac_linux.py
  ```

*(Advanced users can also manually decrypt and re-encrypt using OpenSSL with passphrase `"BE F2 26 75 7C B1 49 CB 04 CD CA 84 DC 5B E9 55"`).*

This instantly creates **`backup_root_ready.enc`** in your folder!

#### 1.4 Upload Modified Backup & Connect
1. In the router web panel, go to **Maintenance** &rarr; **Backup/Restore**.
2. Under **Restore**, choose `backup_root_ready.enc` and click **Restore**.
3. > [!TIP]
   > **Normal & Expected Notice:** The web UI will show:
   > `"Failed to update configuration (checksum error)"`
   > **Do NOT panic!** The router executed your injected payload in memory as root *before* checking the checksum. Telnet root shell is now active!
4. Open your terminal (or PuTTY) and connect via Telnet:
   ```bash
   telnet 192.168.29.1 23
   ```
   * **Username:** `root`
   * **Password:** `password`

You now have full root access to your JCOW414 router! 🎉

### Step 2: Download & Flash the OpenWrt Factory Image (.trx)

1. Download a `.trx` image from this fork's [Releases](https://github.com/Vynex/jiofiber-jcow414-openwrt/releases) (or the base image from [upstream](https://github.com/Asjohn720/jiofiber-jcow414-openwrt/releases)) and verify its SHA-256 checksum.
2. On your PC, open a terminal in the folder where you saved the `.trx` file and start a local HTTP server:
   ```bash
   python3 -m http.server 8000
   ```
3. In your router's Telnet shell (`root@192.168.29.1`), download the firmware into RAM (`/tmp`):
   ```sh
   cd /tmp
   # Replace <YOUR_PC_IP> with your computer's actual LAN IP (e.g., 192.168.29.x)
   wget http://<YOUR_PC_IP>:8000/<image>.trx -O openwrt.trx
   ```
4. Flash the factory image into **Bank 1 (`tclinux`)**:
   > [!IMPORTANT]
   > The `-f` force flag is **strictly mandatory** to bypass the stock Broadcom/EcoNet TRX header signature validation:
   ```sh
   mtd -f write /tmp/openwrt.trx tclinux
   ```

### Step 3: Switch Active Boot Bank & Reboot

Switch the hardware boot flag so the bootloader launches Bank 1 (OpenWrt):
```sh
/usr/bin/sys bootflag swap
reboot
```

After ~60 seconds, connect an Ethernet cable to **LAN Port 1** (green & amber LEDs will blink) and open your browser:
```
http://192.168.1.1
```
You will be greeted by the **OpenWrt LuCI Dashboard**! 🎉

> [!TIP]
> If your main router also uses `192.168.1.1`, keep the JCOW414 disconnected from it until you've
> changed its LAN address (or set it to DHCP client) to avoid an IP conflict.

---

## 🛡️ Dual-Bank Failsafe & Zero-Risk Rollback

The JCOW414 flash partition layout contains two independent firmware banks:
* **Bank 1 (`mtd4` / `tclinux`):** OpenWrt (flashing target)
* **Bank 2 (`mtd7` / `tclinux_slave`):** Stock Jio R2.15 (untouched recovery bank)

To return to the stock firmware, swap the boot flag back to Bank 2 from the OpenWrt shell
(`ssh root@192.168.1.1`) and reboot. *(Even if a flash is interrupted, the stock bootloader
automatically rolls back if Bank 1 fails CRC validation.)*

---

## 🌐 Network Configuration & Usage Modes

Because the GPON optical uplink driver is not yet in the upstream Linux kernel, the router works as a Gigabit Wi-Fi router, access point, managed switch, or (with this fork) a NAS.

### Mode 1: Access Point / NAS behind your main router (Default)
All 4 Gigabit ports are bridged together (`br-lan`). Connect a cable from your main router to any LAN port. To have the main router assign the JCOW414's address, set the LAN interface to **DHCP client** and set its DHCP server to **Ignore interface** in LuCI (**Network → Interfaces → LAN**).

### Mode 2: Dedicated WAN Router (Convert LAN 4 to WAN)
For a standalone ONT, cable modem, or PPPoE ISP:
1. In LuCI, go to **Network** &rarr; **Interfaces**.
2. Remove `lan4` from the `br-lan` bridge device.
3. Create a new interface named `WAN`, assign `lan4` to it, and select your protocol (DHCP client or PPPoE).
4. Or apply it via terminal:
   ```sh
   uci set network.wan=interface
   uci set network.wan.device='lan4'
   uci set network.wan.proto='dhcp'
   uci commit network
   /etc/init.d/network restart
   ```

---

## 🛠️ Building From Source

### On macOS (Apple Silicon or Intel), with Docker

```bash
bash build_in_docker.sh
```

The script clones the OpenWrt `airoha` branch into a Docker named volume, applies
[`openwrt/setup_config_usb.sh`](openwrt/setup_config_usb.sh), builds, and copies the images to `output/`.
The first build takes several hours under emulation. Later builds reuse the volume and only rebuild
what changed. See [Build environment](docs/DEV-NOTES.md#build-environment).

### On Linux (Ubuntu 22.04+ / WSL2)

1. **Install build dependencies:**
   ```bash
   sudo apt update && sudo apt install -y build-essential clang flex bison g++ gawk \
   gcc-multilib gettext git libncurses-dev libssl-dev python3-distutils rsync unzip zlib1g-dev file wget
   ```
2. **Clone the OpenWrt source with EcoNet / Airoha support:**
   ```bash
   git clone --depth=1 -b airoha https://github.com/Sirherobrine23/openwrt.git openwrt-jcow414
   cd openwrt-jcow414
   ./scripts/feeds update -a && ./scripts/feeds install -a
   ```
3. **Apply a build configuration**: the file-server build, or upstream's base build:
   ```bash
   bash /path/to/openwrt/setup_config_usb.sh   # USB File Server Edition (this fork)
   # bash /path/to/openwrt/setup_config.sh     # base image (upstream)
   ```
4. **Build:**
   ```bash
   make download -j8
   make -j$(nproc)
   ```

The flashable image is generated at `bin/targets/econet/en7528/openwrt-*-jiofiber_jcow414-squashfs-tclinux.trx`.

---

## 📋 Hardware Specifications

| Component | Specification | Details |
| :--- | :--- | :--- |
| **Model** | Sercomm JCOW414 / JioFiber JCO4032 | Reliance Jio dual-band home gateway |
| **SoC** | EcoNet EN7528HU | Dual-core MIPS 1004Kc @ 900 MHz (4 VPEs, `mipsel_24kc`) |
| **RAM** | 512 MB DDR3 | SK Hynix H5TQ4G63EFR (~432 MB usable) |
| **Flash** | 256 MB SPI-NAND + 1 MB SPI-NOR | Micron MT29F2G01 + Puya P25Q80L |
| **Ethernet** | 4× Gigabit LAN | Internal EcoNet switch (DSA) |
| **2.4 GHz Wi-Fi** | MediaTek MT7603E | 802.11b/g/n 2T2R (PCIe 0, `14c3:7603`) |
| **5 GHz Wi-Fi** | MediaTek MT7613E / MT7663 | 802.11a/n/ac Wave 2 2T2R (PCIe 1, `14c3:7663`) |
| **USB** | 2× USB 2.0 Type-A | xHCI controller supports USB 3.x, but **the board only wires USB 2.0** ([details](docs/DEV-NOTES.md#usb-30-investigation-hardware-is-usb-20-only)) |
| **Dual-bank flash** | Two firmware banks | Bank 1 `tclinux` + Bank 2 `tclinux_slave` |

---

## 🔍 Status

- [x] Linux 6.18 kernel, all 4 VPEs, 432 MB RAM
- [x] 4× Gigabit LAN (DSA), dual-band Wi-Fi with factory calibration, LAN LEDs
- [x] LuCI web interface, persistent UBIFS overlay, dual-bank rollback
- [x] **USB storage**: NTFS (`ntfs3`), ext4, exFAT, FAT32; hot-plug mount and share *(this fork)*
- [x] **SMB (Samba4) and FTP (vsftpd)** file sharing with authenticated users *(this fork)*
- [x] **ksmbd** in-kernel SMB server as a switchable alternative to Samba4 *(this fork, v1.2)*
- [ ] USB 3.0 SuperSpeed: **not possible on this board** (USB 2.0 connectors only)
- [ ] Wi-Fi client / repeater mode ([known issue](docs/DEV-NOTES.md#known-issues))
- [ ] GPON optical uplink (driver not in upstream kernel)

---

## 📁 Repository Structure

```
jiofiber-jcow414-openwrt/
├── build_in_docker.sh                 # macOS/Linux Docker build (this fork)
├── docs/
│   ├── DEV-NOTES.md                   # Build, USB 3.0 investigation, performance notes (this fork)
│   └── screenshots/
├── files/
│   └── usb-fileserver/                # File-server configs + setup guide (this fork)
│       ├── README.md
│       ├── 10-automount               # Hot-plug auto-mount & auto-share script
│       ├── vsftpd.conf
│       └── smb-tuning.conf
├── openwrt/
│   ├── Build/                         # Upstream prebuilt base images
│   ├── en7528-sercomm-jcow414.dts     # Device tree source (upstream)
│   ├── setup_config.sh                # Base build config (upstream)
│   └── setup_config_usb.sh            # USB File Server build config (this fork)
├── tools/                             # Root-access unlock scripts (upstream)
├── LICENSE
├── README.md
└── TESTING.md
```

---

## 🙏 Credits

* **Anand ([@Asjohn720](https://github.com/Asjohn720))**: original JCOW414 OpenWrt port: device tree, kernel memory mapping, dual-bank packaging, root-access tools and flashing guide. ([GitHub](https://github.com/Asjohn720) · [X](https://x.com/asjohn720) · [Instagram](https://www.instagram.com/asjohn720))
* **zke-7D6 ([zke-7D6/jio-jcow414-research](https://github.com/zke-7D6/jio-jcow414-research))**: initial hardware teardown, UART pinout and bootloader research.
* **gpsarathy ([gpsarathy/JioFiber-Home-Gateway](https://github.com/gpsarathy/JioFiber-Home-Gateway))**: firmware archive and decryption research.
* **Sirherobrine23 ([openwrt `airoha` branch](https://github.com/Sirherobrine23/openwrt))** and the **EcoNet / Airoha Linux developers**: the EN75xx platform support this builds on.
* **The OpenWrt Project**.
* **[@Vynex](https://github.com/Vynex)**: USB File Server Edition (this fork).

---

## ⚖️ Legal Disclaimer & Fair Use Notice

*(From the upstream project.)* This project is an independent academic, educational, and hardware preservation initiative conducted strictly on privately owned, fully paid consumer hardware:

* **Lawful Interoperability:** Research and development are carried out under lawful interoperability doctrines (including **Section 52(1)(ab) of the Indian Copyright Act, 1957**, which explicitly permits the reverse engineering and adaptation of computer programs to achieve interoperability with other programs or devices, and international Fair Use principles).
* **No ISP Infrastructure Targeted:** At no point was any telecommunications infrastructure, ISP network, optical line terminal (OLT), authentication server, or subscriber database accessed, modified, or compromised. This project does NOT bypass ISP billing, does NOT grant unauthorized network access, and does NOT interact with any live telecommunications backend.
* **100% Open Source Software:** No proprietary vendor code or encrypted copyrighted intellectual property is hosted or distributed by this repository. OpenWrt is a free, independently developed operating system governed by the GNU General Public License (GPL).
* **Trademarks:** All brand names, logos, and trademarks (including "Jio", "JioFiber", "Reliance", and "Sercomm") are the property of their respective owners and are used here purely for nominative hardware identification.

---

## 📄 License

See [LICENSE](LICENSE) (MIT, inherited from the upstream project). OpenWrt itself is licensed under the GPL.
