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
  the right options per filesystem: NTFS via `ntfs3` (with `force`, so drives that weren't
  safely ejected still mount), ext2/3/4 (and `chmod 777` on the mount point), exFAT and FAT32
  (`fmask=0000,dmask=0000`). Then it adds an SMB share with the same name, but only if one
  doesn't exist already, and with guest access off.
- **Unplug:** unmounts the drive and removes its share.

To also mount drives that are already plugged in at boot, enable them in fstab:

```sh
block detect | uci import fstab
uci set fstab.@mount[0].enabled='1'   # repeat for each drive you want; check with: uci show fstab
uci commit fstab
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

## 4. SMB with Samba4 (v1.1-usb)

Disable guest access globally by setting `map to guest = Never` in `/etc/samba/smb.conf.template`,
then restart with `/etc/init.d/samba4 restart`. Connect from:

- **macOS:** Finder → **Go → Connect to Server** → `smb://<router-ip>`
- **Windows:** `\\<router-ip>` in File Explorer

## 5. SMB with ksmbd (v1.2-usb-ksmbd, in progress)

`v1.2-usb-ksmbd` adds **ksmbd**, the in-kernel SMB server, which uses less CPU than Samba.
Samba stays in the image as a fallback. Both use port 445, so only one can run at a time.
Setup instructions will be added here with the v1.2 release.

---

## Performance notes

Measured on a JCOW414 with a 2.5" USB HDD (NTFS), Gigabit Ethernet, Mac on Wi-Fi 6:

| Path | Read | Write |
| :--- | :--- | :--- |
| Raw USB (`dd` on the router) | ~42 MB/s | – |
| Samba4 over SMB 3.1.1 (signed) | ~24–26 MB/s | ~14–17 MB/s |

- **Both USB ports are USB 2.0 only.** The connectors have no SuperSpeed contacts, so ~40 MB/s
  is the hardware ceiling. See [docs/DEV-NOTES.md](../../docs/DEV-NOTES.md).
- **Check your Ethernet link first:** `cat /sys/class/net/lan*/speed` should show `1000`.
  A damaged cable silently drops to 100 Mbps (~11 MB/s).
- The router's 900 MHz MIPS CPU is the next limit: Samba, SMB signing and the NTFS driver all
  share it. Using ext4 instead of NTFS and ksmbd instead of Samba both reduce CPU use.
