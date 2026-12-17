# Download Box: Transmission + aria2

Turn the JCOW414 into a download box: torrents, magnet links and HTTP/HTTPS/FTP downloads run on the
router and save straight to your USB drive, with your computer switched off. Both programs have a
web UI, reachable from your local network only.

| | Transmission | aria2 |
| :--- | :--- | :--- |
| Best for | Torrents and magnet links | Direct downloads (HTTP/HTTPS/FTP), also torrents and magnets |
| Web UI | `http://<router-ip>:9091/transmission/web/` | AriaNg: `http://<router-ip>/ariang` |
| Login | Username + password | RPC secret (entered in AriaNg's settings) |
| Downloads go to | `<drive>/Downloads/Transmission` | `<drive>/Downloads/aria2` |
| LuCI page | Services → Transmission | Services → Aria2 |

Included in **OpenWrt-Vynex 1.3.0** and later, along with everything it depends on: the hot-plug
script that starts and stops it with the drive, recommended defaults and the `setup-download-box`
command. (On older images, install the packages `transmission-daemon transmission-web
luci-app-transmission aria2 ariang luci-app-aria2` and follow the
[file-server guide](../usb-fileserver/README.md#1-hot-plug-auto-mount-and-auto-share) to install the
hot-plug script.)

---

## Setup

1. **Plug in the drive** and check it is mounted (e.g. `/mnt/External_Drive`).
2. **Run the setup command** in a terminal, so it can ask for the passwords:

   ```sh
   ssh -t root@<router-ip> setup-download-box /mnt/External_Drive
   ```

   On images before 1.3.0, copy the script over first and run it with `sh`:

   ```sh
   scp -O files/download-box/setup-download-box.sh root@<router-ip>:/root/
   ssh -t root@<router-ip> sh /root/setup-download-box.sh /mnt/External_Drive
   ```

   It asks for a **Transmission web UI password** (username `admin`) and an **aria2 RPC secret**.
   Input is hidden. It's safe to run again later, for example to change the passwords.

What the script sets up:

- Folders `<drive>/Downloads/Transmission` and `<drive>/Downloads/aria2`, also reachable over SMB/FTP.
- Program state (torrent list, resume data, aria2 session) in `<drive>/.downloadbox/`, so downloads
  continue after a reboot and the router's flash isn't worn out.
- Web UIs protected by password, and Transmission only answers to private (LAN) addresses.
- aria2: up to 3 downloads at once, resume support, a 32 MB disk cache, and the CA bundle for HTTPS.
- Both services **off at boot**. The hot-plug script starts them when the drive appears and stops them
  before it is removed, so they never download into the router's small internal flash.

## Using it

**Transmission:** open `http://<router-ip>:9091/transmission/web/`, log in as `admin`, and add a
`.torrent` file or magnet link with the **Open** button.

**aria2 (AriaNg):** open `http://<router-ip>/ariang`. The first time, go to **AriaNg Settings → RPC
(<router-ip>:6800)**, enter your **aria2 RPC secret**, and reload. Then use **New** to paste links
(several at once, one per line) or upload a torrent. AriaNg saves the settings in your browser, so
each browser needs this once.

## Notes

- **Speed:** expect up to **~8–9 MB/s** for torrents in Transmission (a desktop PC got ~11 MB/s on the
  same torrent). Transmission's main work runs on one CPU thread, and at that speed it uses all of it,
  so this is the ceiling on this router. Without port forwarding on your main router other peers can't
  connect to you, so rare torrents may be slower.
- **Tuning that matters (already set by the script):** uTP off and pre-allocation off. With uTP on, the
  same torrent ran at ~2 MB/s; with pre-allocation on, adding a large torrent wrote the whole file to
  the drive first and left the web UI unresponsive for minutes.
- **Optional:** `uci set transmission.@transmission[0].encryption='0'; uci commit transmission;
  /etc/init.d/transmission restart` makes Transmission *prefer* unencrypted peers (encrypted ones are
  still accepted). It saves CPU and gave roughly 10–25% more speed in our test, but if your ISP throttles
  unencrypted BitTorrent traffic it can be slower. Try it and compare.
- **Saving elsewhere on the drive:** you can pick any folder on the drive (e.g. `Media/Movies`) when adding
  a download. Both programs run in a sandbox that normally only sees their default download folder; the
  setup script patches their start-up scripts to also expose the whole drive (option `jail_rw_dirs`).
  **After a package upgrade, run `setup-download-box` again**, because upgrades replace those start-up scripts.
- **Only one copy of each download:** don't add the same torrent to both programs.
- **Files over SMB:** you can open, move, rename and delete downloaded files from your computer.
- **Unplugging the drive** stops both programs first. Plug it back in and they continue where they left off.
- **Change passwords:** run `setup-download-box` again, or use the LuCI pages.
- **Disable the download box:**
  `uci set transmission.@transmission[0].enabled=0; uci set aria2.main.enabled=0; uci commit;
  /etc/init.d/transmission stop; /etc/init.d/aria2 stop`

## Troubleshooting

| Problem | Fix |
| :--- | :--- |
| aria2: `SSL/TLS handshake failure: unable to get local issuer certificate` | Run `setup-download-box` again. It sets `aria2.main.ca_certificate`, which aria2 needs for HTTPS. |
| Torrent fails with an error after choosing another folder | That folder isn't visible to the sandbox. Run `setup-download-box` again (it re-applies `jail_rw_dirs`), then select the torrent and click **Resume**. |
| A web UI doesn't load | Is the drive plugged in? Both programs only run while it is. Check with `logread -e automount`. |
| AriaNg shows "Disconnected" | Check the RPC address and secret under AriaNg Settings. |
| Transmission keeps asking for a password | The username is `admin`. Reset the password by running `setup-download-box` again. |
