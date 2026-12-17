# USB File Server Setup (FTP + SMB)

Setting up the JCOW414 as a small NAS with **OpenWrt-Vynex**. All packages are in the image.

> [!TIP]
> **On OpenWrt-Vynex 1.3.0 and later, most of this is built in.** The hot-plug script, the boot-time
> re-run, the FTP config and the Samba defaults (no guest access, tuning) come with the image. What's
> left is **creating your user (step 2)** and, for drives that should mount before boot finishes, fstab.
> The manual install steps below are for older images (`v1.1-usb`, `v1.2-usb-ksmbd`).

| File | Install to | Purpose | Built into 1.3.0 |
| :--- | :--- | :--- | :---: |
| [`10-automount`](10-automount) | `/etc/hotplug.d/block/10-automount` | Auto-mounts USB drives at `/mnt/<LABEL>`, shares them over SMB, starts/stops the download box | ✅ |
| [`vsftpd.conf`](vsftpd.conf) | `/etc/vsftpd.conf` | FTP server rooted at `/mnt` | ✅ |
| [`smb-tuning.conf`](smb-tuning.conf) | merge into `/etc/samba/smb.conf.template` | Optional Samba tuning | ✅ |

All commands below run on the router over SSH (`ssh root@<router-ip>`).

---

## 1. Hot-plug auto-mount and auto-share

*(Built into 1.3.0.)* On older images, copy the script from your computer to the router, for example with:

```sh
# on your computer
scp -O files/usb-fileserver/10-automount root@<router-ip>:/etc/hotplug.d/block/10-automount
# on the router
chmod 755 /etc/hotplug.d/block/10-automount
```

What it does:

- **Plug in:** mounts each partition at `/mnt/<LABEL>` (or `/mnt/<sdXN>` if it has no label) with
  the right options per filesystem: NTFS via `ntfs3` with `force,umask=000` (`force` mounts drives
  that weren't safely ejected; `umask=000` gives everyone read/write, because NTFS doesn't store
  Linux permissions), ext2/3/4 (and `chmod 777` on the mount point), exFAT and FAT32
  (`fmask=0000,dmask=0000`). Then it adds an SMB share with the same name, but only if one
  doesn't exist already, and with guest access off.
- **Already mounted** (for example by fstab at boot): skips mounting and just makes sure the
  share exists.
- **Unplug:** unmounts the drive and removes its share, even if the drive was already unmounted.
- **SMB server:** shares are created in Samba4's config, if Samba4 is enabled.
- **Download box** (1.3.0): starts Transmission/aria2 when the drive holding their download folder
  appears, and stops them, waiting until they have exited, before the drive is unmounted. See
  [files/download-box](../download-box/README.md).

> [!NOTE]
> Each release's script replaces the previous one. `v1.2` fixed re-sharing drives mounted at boot and
> stale shares after unplugging. 1.3.0 added `umask=000` for NTFS and the download-box hooks, and
> dropped ksmbd support.

To also mount drives that are already plugged in at boot, enable them in fstab. For NTFS drives,
use the same options as the script:

```sh
block detect | uci import fstab
uci set fstab.@mount[0].enabled='1'   # repeat for each drive you want; check with: uci show fstab
uci set fstab.@mount[0].options='force,umask=000'   # NTFS drives only
uci commit fstab
```

Device events at boot happen too early for the script, so it is re-run once boot has finished. On
1.3.0 the `usb-automount` service does this (`/etc/init.d/usb-automount`, enabled by default). On older
images, add this line to `/etc/rc.local`, above `exit 0`:

```sh
for p in /sys/class/block/sd*[0-9]; do [ -e "$p" ] && ACTION=add DEVNAME="${p##*/}" /bin/sh /etc/hotplug.d/block/10-automount; done
```

On older images, also add the script to the backup list so configuration backups include it:

```sh
echo /etc/hotplug.d/block/10-automount >> /etc/sysupgrade.conf
```

## 2. Create a file-sharing user

`useradd` / `adduser` are **not** available on this image, so the user is added by hand.
Pick a username (here `<user>`) and a free UID (1000+). Add each line **once**, because duplicate
entries break logins.

```sh
echo '<user>:x:1001:1001:<user>:/mnt:/bin/false' >> /etc/passwd
echo '<user>:*:0:0:99999:7:::'                  >> /etc/shadow
echo '<user>:x:1001:'                            >> /etc/group
grep -qx /bin/false /etc/shells || echo /bin/false >> /etc/shells   # vsftpd refuses users whose shell isn't listed
passwd <user>          # password for FTP
smbpasswd -a <user>    # password for SMB (Samba keeps its own password database)
```

The `/bin/false` shell means the account can use FTP/SMB but can't log in to a shell.

## 3. FTP (vsftpd)

*(Built into 1.3.0: nothing to do.)* On older images:

```sh
scp -O files/usb-fileserver/vsftpd.conf root@<router-ip>:/etc/vsftpd.conf   # from your computer
/etc/init.d/vsftpd restart                                                # on the router
```

Log in as `<user>` at `ftp://<router-ip>`. Every mounted drive appears as a folder.

## 4. SMB with Samba4

*(Defaults built into 1.3.0.)* Samba4 is the SMB server. On 1.3.0 the image already sets
`map to guest = Never` (unknown users are refused instead of becoming guests) and the tuning from
[`smb-tuning.conf`](smb-tuning.conf). On older images, make those changes in
`/etc/samba/smb.conf.template` yourself, then run `/etc/init.d/samba4 restart`.

Connect from:

- **macOS:** Finder → **Go → Connect to Server** → `smb://<router-ip>`
- **Windows:** `\\<router-ip>` in File Explorer

> [!WARNING]
> **ksmbd** (the in-kernel SMB server shipped in `v1.2-usb-ksmbd`) was **removed in 1.3.0**: stopping
> or restarting it crashed the router. If you're still on v1.2 with ksmbd enabled, switch to Samba
> **without stopping ksmbd**: `/etc/init.d/ksmbd disable && /etc/init.d/samba4 enable && sync && reboot`.
> Details: [docs/DEV-NOTES.md](../../docs/DEV-NOTES.md#ksmbd-crashes-the-router-when-it-stops).

---

## Performance notes

Measured on a JCOW414 with a 3.5" SATA HDD (NTFS) in a separately powered USB enclosure, Gigabit Ethernet to the main router, and a Mac
on Wi-Fi 6 behind that router. 500 MB transfers, SMB 3.1.1 (macOS always signs):

| Path | Read | Write | Router CPU per 100 MB (read / write) |
| :--- | :--- | :--- | :--- |
| Raw USB (`dd` on the router) | ~42 MB/s | – | – |
| Samba4 (signing: AES-GMAC) | ~21–26 MB/s | ~14–17 MB/s | 6.8 s / 8.8 s |

- **ksmbd wasn't faster.** It performed about the same as Samba4 (see the
  [comparison](../../docs/DEV-NOTES.md#ksmbd-vs-samba4)) before it was removed for crashing the router.
- **In this setup the network path, not the router, set the read limit.** Even data served from
  the router's RAM reached only ~19 MB/s over SMB, with the router's CPU about 60% idle. Expect
  different (likely higher) numbers on a wired client.
- **Both USB ports are USB 2.0 only.** The connectors have no SuperSpeed contacts, so ~40 MB/s
  is the hardware ceiling. See [docs/DEV-NOTES.md](../../docs/DEV-NOTES.md).
- **Check your Ethernet link first:** `cat /sys/class/net/lan*/speed` should show `1000`.
  A damaged cable silently drops to 100 Mbps (~11 MB/s).
