# Installation & Reference

The detailed companion to the [README](../README.md): flashing from the stock firmware, upgrading,
rollback, network setup, building, hardware details and project status.

The flashing guide and root-access tools are the work of Anand ([@Asjohn720](https://github.com/Asjohn720))
from the original port, extended in this fork with Method A (root from firmware R2.52+).

- [Flashing from the stock firmware](#full-flashing-guide-from-stock-firmware)
- [Upgrading from an earlier release or another OpenWrt build](#upgrading-from-an-earlier-release-or-another-openwrt-build)
- [Rollback to the stock firmware](#dual-bank-failsafe--zero-risk-rollback)
- [Network setup](#network-configuration--usage-modes)
- [Building from source](#building-from-source)
- [Hardware](#hardware-specifications) · [Status](#status) · [Repository structure](#repository-structure)
- [Legal disclaimer](#legal-disclaimer--fair-use-notice)

---

## Full Flashing Guide From Stock Firmware

You do **not** need to open your router or solder serial wires. Flashing is done entirely over
the network using the stock web panel and a root Telnet shell.

There are two paths to root access depending on your current firmware. **Method A** is
recommended — it works from any firmware version without downgrading.

| Method | Starting firmware | Downgrade needed? | Tested on |
| :--- | :--- | :--- | :--- |
| **A — Root directly** *(recommended)* | Any (R2.15 – R2.57+) | No | JCO4032 R2.57 |
| **B — Downgrade first** *(upstream / classic)* | Versions that accept the R2.15 web-panel downgrade | Yes | JCOW414 R2.15 |

---

### Step 1: Gain Root Access

#### Method A — Root directly from any firmware *(recommended)*

This method was developed after successfully rooting and flashing a **JCO4032 running firmware
R2.57** — no downgrade required. It works on R2.15 through R2.57+ and flashes OpenWrt directly
from whatever firmware you are on. See [docs/FLASHING-FROM-R2.52.md](FLASHING-FROM-R2.52.md)
for the full technical background.

> [!NOTE]
> **Why does this work?** Firmware >= R2.39 changed the backup encryption from a fixed
> model-wide passphrase to a per-device key derived from the router's serial number, default
> SSID and a firmware key string. The patcher script below brute-forces this key automatically.

##### A.1 Download your config backup
1. Log in to `http://192.168.29.1` (default: `admin` / `Jiocentrum` or your Wi-Fi password).
2. Go to: **Administrator** &rarr; **Maintenance** &rarr; **Backup/Restore**.

> [!WARNING]
> **R2.57 hides the Backup/Restore UI.** On firmware R2.57 (and possibly later versions), Jio
> has commented out the backup and restore forms in the HTML. The page loads but the buttons are
> missing. To bring them back:
>
> 1. Navigate to the **Factory Default Settings** page (under Maintenance).
> 2. Right-click on **"Factory Default settings"** and choose **Inspect** to open your
>    browser's developer tools.
> 3. In the Elements panel, locate the HTML comment block (`<!-- ... -->`) that contains the
>    backup and restore forms.
> 4. Right-click the comment node, choose **Edit as HTML**, then remove `<!--` from the front
>    and `-->` from the end. Press Enter / click outside to apply.
> 5. The Backup and Restore buttons will now appear on the page.
>
> When you later need to **Restore** the patched backup (Step A.3), the restore form has a
> hidden field `thispage` set to `backupRestore.html`. **Change it to `factoryDefault.html`**
> (edit the value in the developer tools) or the form submission will fail.

3. Click **Backup**. Your browser downloads a file like `RSVXXXXXXXXXXX_JCO4032.enc`.

> [!WARNING]
> This backup is tied to your device and may contain your ISP credentials. Never upload it or
> commit it to a public repository.

##### A.2 Patch the backup (Python — works on Windows, macOS, Linux)

You will need:
- **Python 3** and **OpenSSL** (both preinstalled on macOS and most Linux distros; on Windows,
  install [Python](https://www.python.org/downloads/) and [OpenSSL](https://slproweb.com/products/Win32OpenSSL.html)
  or use WSL).
- Your router's **default SSID suffix** — the part after `JioFiber-` on the router's label
  (e.g. if the label says `JioFiber-xAbC3`, the suffix is `xAbC3`).

```bash
python3 tools/jiofiber_backup_patcher.py <your_backup>.enc --ssid <SUFFIX>
```

Example (replace `xAbC3` with your own suffix):
```bash
python3 tools/jiofiber_backup_patcher.py RSVXXXXXXXXXXX_JCO4032.enc --ssid xAbC3
```

If you omit `--ssid`, the script will prompt you for it interactively when needed.

The script:
1. Tries the fixed R2.15 keys first (works if you already downgraded).
2. If those fail, brute-forces the per-device key using your serial number (auto-detected from
   the filename) and SSID suffix.
3. Decrypts the config, injects the root Telnet payload, recomputes the `config.checksum`, and
   re-encrypts using the **original salt** (required — the router rejects files encrypted with a
   different salt).
4. Writes the patched file with the product class in the filename (e.g.
   `RSVXXXXXXXXXXX_JCO4032_root.enc`) — the router's web UI rejects filenames that don't
   contain the product class.

<details>
<summary>Sample output</summary>

```
=================================================================
  JioFiber Backup Patcher — Root Unlock
  Supports R2.15 (fixed keys) and R2.39+ (per-device keys)
=================================================================

  Input file : RSVXXXXXXXXXX_JCO4032.enc
  Serial     : RSVXXXXXXXXXX
  Product    : JCO4032
  Salt       : xxxxxxxxxxxxxxxx

[1/4] Trying fixed R2.15 keys...
[!]   Fixed keys failed — this backup is from firmware >= R2.39.

[1/4] Brute-forcing per-device key (serial=RSVXXXXXXXXXX, ssid=xAbC3)...
[+]   Key found (derived): XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
[2/4] Injecting root Telnet payload into config line 1...
      New checksum: xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
[3/4] Re-encrypting with original salt...
[4/4] Verifying round-trip decryption...
      Round-trip verification passed!

=================================================================
  SUCCESS! Patched backup written to:
  RSVXXXXXXXXXX_JCO4032_root.enc
=================================================================
```

</details>

##### A.3 Restore the patched backup & connect via Telnet
1. In the router web panel, go to **Maintenance** &rarr; **Backup/Restore**.
2. Under **Restore**, choose the `*_root.enc` file the script created and click **Restore**.
3. > [!TIP]
   > The web UI will show `"Failed to update configuration (checksum error)"`.
   > **This is normal** — the injected payload already executed in memory as root before the
   > checksum was verified. Telnet is now active!
4. Open your terminal and connect:
   ```bash
   telnet 192.168.29.1 23
   ```
   * **Username:** `root`
   * **Password:** `password`

You now have root access — proceed to Step 2 to flash OpenWrt.

---

#### Method B — Downgrade to R2.15 first *(upstream / classic)*

This is the original upstream method. Use it if the web-panel downgrade works from your
current firmware.

##### B.1 Downgrade router to R2.15
1. Download to your computer:
   * **Firmware Image:** [`SRCMTF1_JCOW414_R2.15.img`](https://raw.githubusercontent.com/gpsarathy/JioFiber-Home-Gateway/master/Firmwares/JCOW414/2.15/SRCMTF1_JCOW414_R2.15.img) (or via [Jio OTA Mirror](http://fota.slv.fxd.jiophone.net/ONT/Sercomm/JCOW414/SRCMTF1_JCOW414_R2.15.img))
   * **Signature File:** [`SRCMTF1_JCOW414_R2.15.sig`](https://raw.githubusercontent.com/gpsarathy/JioFiber-Home-Gateway/master/Firmwares/JCOW414/2.15/SRCMTF1_JCOW414_R2.15.sig) (or via [Jio OTA Mirror](http://fota.slv.fxd.jiophone.net/ONT/Sercomm/JCOW414/SRCMTF1_JCOW414_R2.15.sig))
2. Open `http://192.168.29.1` (default login: `admin` / `Jiocentrum` or your Wi-Fi password).
3. Navigate to: **Administrator** &rarr; **Maintenance** &rarr; **Firmware Upgrade**.
4. Select both files and click **Proceed**. Wait ~2–3 minutes for the reboot.

##### B.2 Download your config backup
1. After reboot, log back in to `http://192.168.29.1`.
2. Go to: **Administrator** &rarr; **Maintenance** &rarr; **Backup/Restore**.
3. Click **Backup**. Your browser downloads a file like `RSVXXXXXXXXXXX_JCOW414.enc`.

> [!WARNING]
> This backup is tied to your device and may contain your ISP credentials. Never upload it or commit it to a public repository.

##### B.3 Patch the backup

You can use either the new patcher (no `--ssid` needed on R2.15):
```bash
python3 tools/jiofiber_backup_patcher.py <your_backup>.enc
```

Or the original upstream scripts:
* **Windows:** drag & drop the `.enc` onto [`JioFiber_Universal_Root_Unlocker_For_Windows.bat`](../tools/JioFiber_Universal_Root_Unlocker_For_Windows.bat).
* **Linux / macOS:** `python3 tools/JioFiber_Universal_Root_Unlocker_For_mac_linux.py`

##### B.4 Restore the patched backup & connect via Telnet
1. In the router web panel, go to **Maintenance** &rarr; **Backup/Restore**.
2. Under **Restore**, choose the patched `.enc` file and click **Restore**.
3. > [!TIP]
   > `"Failed to update configuration (checksum error)"` is normal — the payload already executed.
4. Connect via Telnet:
   ```bash
   telnet 192.168.29.1 23
   ```
   * **Username:** `root` / **Password:** `password`

---

### Step 2: Download & Flash the OpenWrt Factory Image (.trx)

> [!IMPORTANT]
> You need an active root Telnet shell (from Step 1) before proceeding.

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
   Verify the download completed: `ls -la /tmp/openwrt.trx` should match the release's size (~24 MB for 1.3.0).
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
> Next, give the router an address that fits your network: see [Network setup](#network-configuration--usage-modes).

---

## Upgrading from an earlier release or another OpenWrt build

If the router already runs OpenWrt (this fork, upstream, or another build) from Bank 1:

1. Back up your settings and copy the file to your computer. It contains password hashes and keys,
   so keep it private:
   ```sh
   sysupgrade -b /tmp/backup.tar.gz
   ```
2. Serve the new `.trx` from your computer (`python3 -m http.server 8000`), then on the router:
   ```sh
   cd /tmp && wget http://<your-computer-ip>:8000/<image>.trx -O openwrt.trx
   sha256sum openwrt.trx      # compare with the release's checksum
   mtd -f write /tmp/openwrt.trx tclinux
   reboot
   ```
   You don't need `sys bootflag swap`, because Bank 1 is already active.
3. The flash **resets the configuration**, so the router comes back at its default address,
   `192.168.1.1`, until you restore the backup. (If another device on your network already uses that
   address, connect your computer straight to the router for this step.)
4. Restore the backup in LuCI under **System → Backup / Flash Firmware → Restore backup**. The router
   reboots with your previous settings.
5. Coming from a release before 1.3.0: regenerate the HTTPS certificate so it carries the new name:
   `uci set uhttpd.defaults.commonname='OpenWrt-Vynex'; uci commit uhttpd; rm /etc/uhttpd.crt /etc/uhttpd.key; /etc/init.d/uhttpd restart`

---

## Dual-Bank Failsafe & Zero-Risk Rollback

The JCOW414 flash partition layout contains two independent firmware banks:
* **Bank 1 (`mtd4` / `tclinux`):** OpenWrt (flashing target)
* **Bank 2 (`mtd7` / `tclinux_slave`):** Stock Jio R2.15 (untouched recovery bank)

To return to the stock firmware, swap the boot flag back to Bank 2 from the OpenWrt shell
(`ssh root@192.168.1.1`) and reboot. *(Even if a flash is interrupted, the stock bootloader
automatically rolls back if Bank 1 fails CRC validation.)*

---

## Network Configuration & Usage Modes

Because the GPON optical uplink driver is not yet in the upstream Linux kernel, the router works as a Gigabit Wi-Fi router, access point, managed switch, or (with this fork) a NAS.

### Mode 1: Access Point / NAS behind your main router (Default)
All 4 Gigabit ports are bridged together (`br-lan`). Connect a cable from your main router to any LAN port, then in LuCI under **Network → Interfaces → LAN**:

- **Static address (usual):** set a free address in your network's range (for example `192.168.1.2`), with your main router as gateway and DNS, and set the DHCP server to **Ignore interface** so only the main router hands out addresses.
- **DHCP client (alternative):** let the main router assign the address, also with the DHCP server set to **Ignore interface**. Handy if you'd rather not plan addresses yourself; a reservation on the main router keeps the address fixed.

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

## Building From Source

### On macOS (Apple Silicon or Intel), with Docker

```bash
bash build_in_docker.sh
```

The script clones the OpenWrt `airoha` branch into a Docker named volume, applies
[`openwrt/setup_config_usb.sh`](../openwrt/setup_config_usb.sh), assembles the files baked into the image
(`openwrt/files/` plus the scripts in `files/`), builds, and copies the images to `output/`.
The first build takes several hours under emulation. Later builds reuse the volume and only rebuild
what changed. See [Build environment](DEV-NOTES.md#build-environment).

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
3. **Apply a build configuration**: OpenWrt-Vynex, or upstream's base build:
   ```bash
   bash /path/to/openwrt/setup_config_usb.sh   # OpenWrt-Vynex (this fork)
   # bash /path/to/openwrt/setup_config.sh     # base image (upstream)
   ```
   For OpenWrt-Vynex, also copy the image overlay into the build tree, as `build_in_docker.sh` does:
   `openwrt/files/` → `files/`, plus `files/usb-fileserver/10-automount` → `files/etc/hotplug.d/block/`,
   `files/usb-fileserver/vsftpd.conf` → `files/etc/`, and `files/download-box/setup-download-box.sh` →
   `files/usr/sbin/setup-download-box`.
4. **Build:**
   ```bash
   make download -j8
   make -j$(nproc)
   ```

The flashable image is generated at `bin/targets/econet/en7528/openwrt-*-jiofiber_jcow414-squashfs-tclinux.trx`.

---

## Hardware Specifications

| Component | Specification | Details |
| :--- | :--- | :--- |
| **Model** | Sercomm JCOW414 / JioFiber JCO4032 | Reliance Jio dual-band home gateway |
| **SoC** | EcoNet EN7528HU | Dual-core MIPS 1004Kc @ 900 MHz (4 VPEs, `mipsel_24kc`) |
| **RAM** | 512 MB DDR3 | SK Hynix H5TQ4G63EFR (~432 MB usable) |
| **Flash** | 256 MB SPI-NAND + 1 MB SPI-NOR | Micron MT29F2G01 + Puya P25Q80L |
| **Ethernet** | 4× Gigabit LAN | Internal EcoNet switch (DSA) |
| **2.4 GHz Wi-Fi** | MediaTek MT7603E | 802.11b/g/n 2T2R (PCIe 0, `14c3:7603`) |
| **5 GHz Wi-Fi** | MediaTek MT7613E / MT7663 | 802.11a/n/ac Wave 2 2T2R (PCIe 1, `14c3:7663`) |
| **USB** | 2× USB 2.0 Type-A | xHCI controller supports USB 3.x, but **the board only wires USB 2.0** ([details](DEV-NOTES.md#usb-30-investigation-hardware-is-usb-20-only)) |
| **Dual-bank flash** | Two firmware banks | Bank 1 `tclinux` + Bank 2 `tclinux_slave` |

---

## Status

- [x] Linux 6.18 kernel, all 4 VPEs, 432 MB RAM
- [x] 4× Gigabit LAN (DSA), dual-band Wi-Fi with factory calibration, LAN LEDs
- [x] LuCI web interface, persistent UBIFS overlay, dual-bank rollback
- [x] **USB storage**: NTFS (`ntfs3`), ext4, exFAT, FAT32; hot-plug mount and share *(this fork)*
- [x] **SMB (Samba4) and FTP (vsftpd)** file sharing with authenticated users *(this fork)*
- [x] **Download box**: Transmission + aria2/AriaNg web UIs, saving to the USB drive *(this fork, 1.3.0)*
- [x] **Preconfigured image**: auto-mount/share, Samba defaults and download-box tools built in *(this fork, 1.3.0)*
- [ ] **ksmbd** in-kernel SMB server: removed in 1.3.0 because stopping it crashes the kernel ([details](DEV-NOTES.md#ksmbd-crashes-the-router-when-it-stops))
- [ ] USB 3.0 SuperSpeed: **not possible on this board** (USB 2.0 connectors only)
- [ ] Wi-Fi client / repeater mode ([known issue](DEV-NOTES.md#known-issues))
- [ ] GPON optical uplink (driver not in upstream kernel)

---

## Repository Structure

```
jiofiber-jcow414-openwrt/
├── build_in_docker.sh                 # macOS/Linux Docker build (this fork)
├── docs/
│   ├── DEV-NOTES.md                   # Build, USB 3.0 investigation, performance notes (this fork)
│   ├── INSTALL.md                     # This guide: flashing, upgrading, network setup, reference
│   ├── FLASHING-FROM-R2.52.md         # Technical notes on rooting from R2.52+ firmware (this fork)
│   └── screenshots/
├── files/
│   ├── usb-fileserver/                # File-server configs + setup guide (this fork)
│   │   ├── README.md
│   │   ├── 10-automount               # Hot-plug auto-mount, auto-share, download-box start/stop
│   │   ├── vsftpd.conf
│   │   └── smb-tuning.conf
│   └── download-box/                  # Transmission + aria2 setup (this fork)
│       ├── README.md
│       └── setup-download-box.sh
├── openwrt/
│   ├── Build/                         # Upstream prebuilt base images
│   ├── en7528-sercomm-jcow414.dts     # Device tree source (upstream)
│   ├── files/                         # Files baked into the OpenWrt-Vynex image (this fork)
│   ├── setup_config.sh                # Base build config (upstream)
│   └── setup_config_usb.sh            # OpenWrt-Vynex build config (this fork)
├── tools/
│   ├── jiofiber_backup_patcher.py     # Root-unlock patcher for all firmware versions (this fork)
│   ├── JioFiber_Universal_Root_Unlocker_For_Windows.bat   # Original R2.15 unlocker (upstream)
│   └── JioFiber_Universal_Root_Unlocker_For_mac_linux.py  # Original R2.15 unlocker (upstream)
├── LICENSE
├── README.md
└── TESTING.md
```

---

## Legal Disclaimer & Fair Use Notice

*(From the upstream project.)* This project is an independent academic, educational, and hardware preservation initiative conducted strictly on privately owned, fully paid consumer hardware:

* **Lawful Interoperability:** Research and development are carried out under lawful interoperability doctrines (including **Section 52(1)(ab) of the Indian Copyright Act, 1957**, which explicitly permits the reverse engineering and adaptation of computer programs to achieve interoperability with other programs or devices, and international Fair Use principles).
* **No ISP Infrastructure Targeted:** At no point was any telecommunications infrastructure, ISP network, optical line terminal (OLT), authentication server, or subscriber database accessed, modified, or compromised. This project does NOT bypass ISP billing, does NOT grant unauthorized network access, and does NOT interact with any live telecommunications backend.
* **100% Open Source Software:** No proprietary vendor code or encrypted copyrighted intellectual property is hosted or distributed by this repository. OpenWrt is a free, independently developed operating system governed by the GNU General Public License (GPL).
* **Trademarks:** All brand names, logos, and trademarks (including "Jio", "JioFiber", "Reliance", and "Sercomm") are the property of their respective owners and are used here purely for nominative hardware identification.
