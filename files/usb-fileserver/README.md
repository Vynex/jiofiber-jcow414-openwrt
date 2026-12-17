# USB File Server Setup (FTP + SMB)

Reference configuration for turning the JCOW414 into a small NAS with the
**USB File Server Edition** firmware (`v1.1-usb` and later). All packages are
already in the image; these steps configure them.

| File | Install to | Purpose |
| :--- | :--- | :--- |
| [`10-automount`](10-automount) | `/etc/hotplug.d/block/10-automount` | Auto-mounts USB drives at `/mnt/<LABEL>` and creates a matching SMB share |
| [`vsftpd.conf`](vsftpd.conf) | `/etc/vsftpd.conf` | FTP server rooted at `/mnt` |
| [`smb-tuning.conf`](smb-tuning.conf) | merge into `/etc/samba/smb.conf.template` | Optional Samba tuning |

All commands below run on the router over SSH (`ssh root@<router-ip>`).

---

## 1. Hot-plug auto-mount and auto-share

Copy the script from your computer to the router, for example with:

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
- **Server choice:** shares are created for whichever SMB server is enabled: **Samba4**
  (recommended), or ksmbd if that's the enabled one (see section 5 for why Samba is recommended).
- **Download box** (`v1.3`): starts Transmission/aria2 when the drive holding their download folder
  appears, and stops them, waiting until they have exited, before the drive is unmounted. See
  [files/download-box](../download-box/README.md).

> [!NOTE]
> Each release's script replaces the previous one. `v1.2` added ksmbd support and fixed re-sharing
> drives mounted at boot and stale shares after unplugging. `v1.3` added `umask=000` for NTFS and
> the download-box hooks.

To also mount drives that are already plugged in at boot, enable them in fstab. For NTFS drives,
use the same options as the script:

```sh
block detect | uci import fstab
uci set fstab.@mount[0].enabled='1'   # repeat for each drive you want; check with: uci show fstab
uci set fstab.@mount[0].options='force,umask=000'   # NTFS drives only
uci commit fstab
```

Device events at boot happen too early for the script, so re-run it once boot has finished. Add this
line to `/etc/rc.local`, above `exit 0`:

```sh
for p in /sys/class/block/sd*[0-9]; do [ -e "$p" ] && ACTION=add DEVNAME="${p##*/}" /bin/sh /etc/hotplug.d/block/10-automount; done
```

To keep the script across firmware backups/restores, add it to the backup list:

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

```sh
scp -O files/usb-fileserver/vsftpd.conf root@<router-ip>:/etc/vsftpd.conf   # from your computer
/etc/init.d/vsftpd restart                                                # on the router
```

Log in as `<user>` at `ftp://<router-ip>`. Every mounted drive appears as a folder.

## 4. SMB with Samba4

**Samba4 is the recommended SMB server** on every release (see section 5 for why not ksmbd).
Disable guest access globally by setting `map to guest = Never` in `/etc/samba/smb.conf.template`,
then restart with `/etc/init.d/samba4 restart`. Connect from:

- **macOS:** Finder → **Go → Connect to Server** → `smb://<router-ip>`
- **Windows:** `\\<router-ip>` in File Explorer

## 5. SMB with ksmbd (v1.2-usb-ksmbd): not recommended

> [!CAUTION]
> **Stopping or restarting ksmbd can crash the router.** ksmbd's service script unloads its kernel
> module (`rmmod ksmbd`) on every stop or restart, and on this kernel that unload can crash
> (`Reserved instruction in kernel code`, process `modprobe`). The router then halts or restarts into
> a hung state (LED off) until it is power-cycled. The service restarts on its own whenever the LAN
> interface updates, for example on **every DHCP lease renewal**, so with ksmbd enabled the router can
> go dark at seemingly random times. Use **Samba4** instead; it performed about the same in our tests.
> Details: [docs/DEV-NOTES.md](../../docs/DEV-NOTES.md#ksmbd-crashes-the-router-when-it-stops).

`v1.2-usb-ksmbd` includes **ksmbd**, the SMB server built into the Linux kernel, alongside Samba4.
Both use port 445, so **only one can run at a time**. The steps below are kept for reference.

**Switch from Samba to ksmbd:**

```sh
/etc/init.d/samba4 stop && /etc/init.d/samba4 disable
/etc/init.d/ksmbd enable
```

**Refuse unknown users instead of treating them as guests** (the ksmbd default is `Bad User`):

```sh
sed -i 's/map to guest = Bad User/map to guest = Never/' /etc/ksmbd/ksmbd.conf.template
```

**Create a share** (the hot-plug script does this automatically for drives plugged in later):

```sh
uci set ksmbd.@globals[0].description='JCOW414 NAS'
uci set ksmbd.External_Drive=share
uci set ksmbd.External_Drive.name='External_Drive'
uci set ksmbd.External_Drive.path='/mnt/External_Drive'
uci set ksmbd.External_Drive.read_only='no'
uci set ksmbd.External_Drive.guest_ok='no'
uci set ksmbd.External_Drive.browseable='yes'
uci set ksmbd.External_Drive.create_mask='0666'
uci set ksmbd.External_Drive.dir_mask='0777'
uci commit ksmbd
```

**Add the user** (ksmbd has its own password database; the user must also exist in `/etc/passwd`, see step 2):

```sh
ksmbd.adduser -a <user>          # prompts for the SMB password
/etc/init.d/ksmbd restart
```

Shares can also be managed in LuCI under **Services → Network Shares**. The ksmbd config, user database
and template are included in `sysupgrade -b` backups automatically.

**Switch back to Samba** (without stopping ksmbd, because the stop is what can crash):

```sh
/etc/init.d/ksmbd disable          # also removes its shutdown hook, so it is never stopped
/etc/init.d/samba4 enable
sync && reboot                     # comes back up with Samba only
```

> [!NOTE]
> - With macOS clients, ksmbd logs repeated `ksmbd: Invalid lock range requested` kernel messages.
>   File transfers worked and data checksums matched in testing, but Samba is the more mature choice for Macs.
> - macOS can't delete `._*` (AppleDouble) files over SMB. If stray ones remain, remove them on the router.

---

## Performance notes

Measured on a JCOW414 with a 3.5" SATA HDD (NTFS) in a separately powered USB enclosure, Gigabit Ethernet to the main router, and a Mac
on Wi-Fi 6 behind that router. 500 MB transfers, SMB 3.1.1 (macOS always signs):

| Path | Read | Write | Router CPU per 100 MB (read / write) |
| :--- | :--- | :--- | :--- |
| Raw USB (`dd` on the router) | ~42 MB/s | – | – |
| Samba4 (signing: AES-GMAC) | ~21–26 MB/s | ~14–17 MB/s | 6.8 s / 8.8 s |
| ksmbd (signing: AES-CMAC) | ~21–23 MB/s | ~14–23 MB/s | 6.6 s / 7.7 s |

- **Samba and ksmbd perform about the same here.** ksmbd used ~4% less CPU per MB on reads and
  ~13% less on writes (single comparison run). macOS signs ksmbd sessions with AES-CMAC, which
  costs more than the AES-GMAC it uses with Samba, so it cancels out part of ksmbd's advantage.
- **In this setup the network path, not the router, set the read limit.** Even data served from
  the router's RAM reached only ~19 MB/s over SMB, with the router's CPU about 60% idle. Expect
  different (likely higher) numbers on a wired client.
- **Both USB ports are USB 2.0 only.** The connectors have no SuperSpeed contacts, so ~40 MB/s
  is the hardware ceiling. See [docs/DEV-NOTES.md](../../docs/DEV-NOTES.md).
- **Check your Ethernet link first:** `cat /sys/class/net/lan*/speed` should show `1000`.
  A damaged cable silently drops to 100 Mbps (~11 MB/s).
