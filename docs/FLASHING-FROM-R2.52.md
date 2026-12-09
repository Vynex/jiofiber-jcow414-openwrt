# Flashing OpenWrt from Stock Firmware R2.52+

Notes on rooting and flashing a **JCO4032** that was running **R2.52+ firmware**, where the
standard root-unlock script does not work out of the box. The upstream guide assumes you start
on R2.15; this documents how to root and flash OpenWrt directly from newer firmware without
any downgrade.

---

## Starting point

| | |
| :--- | :--- |
| **Router** | Sercomm JioFiber JCO4032 |
| **Stock firmware** | SRCMTF1_JCO4032_R2.57 |
| **Backup file** | `RSVXXXXXXXXXXX_JCO4032.enc` (exported from the R2.57 web panel) |

The upstream 1-click root-unlock script
([`JioFiber_Universal_Root_Unlocker_For_mac_linux.py`](../tools/JioFiber_Universal_Root_Unlocker_For_mac_linux.py))
ships two fixed AES-128-CBC passphrases for the R2.15 encryption key. On R2.52+ firmware the
backup is encrypted with a **per-device derived key**, so both passphrases fail and the script
exits with *"Decryption failed!"*.

---

## How the R2.52+ encryption works

Firmware ≥ R2.39 changed the backup encryption from a fixed model-wide passphrase to a
key derived from three router-specific values:

```
raw_passphrase = <default-SSID-suffix> + <serial-number> + <firmware-key-string>
```

| Component | Example value | Where to find it |
| :--- | :--- | :--- |
| Default SSID suffix | `xAbC3` | Router label (the part after `JioFiber-`) |
| Serial number | `RSVXXXXXXXXXXX` | Router label, or the `.enc` filename before the underscore |
| Firmware key string | *(one of 15 candidates)* | Hard-coded in the firmware (see the [JFC-Group keyguesser](https://github.com/JFC-Group/JF-Customisation/blob/main/keyguesser.py)) |

The derivation chain (the same one the JFC-Group `keyguesser.py` uses):

1. **Derive a hex key** from the raw passphrase:
   ```
   openssl enc -aes-128-cbc -md sha256 -k "<raw_passphrase>" -P -nosalt
   ```
   → produces a 32-character hex string (the passphrase for the next step).

2. **Decrypt the .enc file** using that hex string as the passphrase:
   ```
   openssl aes-128-cbc -d -md sha256 \
     -pass "pass:<hex_key>" \
     -in RSVXXXXXXXXXXX_JCO4032.enc \
     -out decrypted_config.txt
   ```

In our case the winning combination was `<ssid>` + `<serial>` + `<keyString>`, tested across
all 15 key strings × all length-1-to-3 permutations of [serial, keyString, ssid], with both
MD5 and SHA-256 key derivation.

### Brute-forcing the key

A modified brute-force script tried every permutation and validated the result by checking that
the decrypted output contained readable config text (not just a successful OpenSSL return code,
which can false-positive on random padding matches). The search found the correct key after
~112 attempts.

---

## Patching the decrypted config

The decrypted backup is a Lua-format config file (~3,100 lines) followed by XML (UPnP/DLNA
metadata). The root-unlock payload replaces line 1:

**Original line 1:**
```lua
config.userdb = {}
```

**Payload (same as the upstream script):**
```lua
config.userdb = {} os.execute("telnetd -p 23; /usr/sbin/telnetd; /pfrm2.0/bin/iptables -I fwInBypass -p tcp --dport 23 -m ifgroup --ifgroup-in 0x1/0x1 -j ACCEPT 2>/dev/null; iptables -I INPUT -p tcp --dport 23 -j ACCEPT 2>/dev/null; echo -e \"password\\npassword\" | passwd root");
```

When the router loads this config on restore, the `os.execute()` runs in-memory as root before
the checksum is verified—starting `telnetd` on port 23 and setting the root password to `password`.

### Config checksum

The config contains a line like:
```
config.checksum = "200d4a8a6ac34c7387479de4a693ef59"
```

This is an **MD5 hash of all `config.*` lines (excluding the checksum line itself)**. After
modifying line 1, the checksum must be recomputed:

```bash
grep '^config\.' modified_config.txt | grep -v 'config\.checksum' | md5
# → new hash, e.g. abef03a2144a40284c3f68660b4a23e6
```

Then update the checksum line in the file. On R2.15 the checksum mismatch is non-fatal (the
payload already executed), but R2.52+ enforces it—restoring a file with a wrong checksum
produces an error.

---

## Re-encrypting the modified config

Two non-obvious requirements for the re-encrypted `.enc` file:

### 1. The original salt must be reused

The router appears to validate the file using a **fixed salt** rather than reading it from
the `Salted__` header. Re-encrypting with a random salt (the OpenSSL default) produces a file
the router rejects, even though the passphrase and content are correct.

Extract the original salt (bytes 9–16 of the `.enc` file):
```bash
xxd -s 8 -l 8 -p RSVXXXXXXXXXXX_JCO4032.enc
# → (16 hex characters)
```

On OpenSSL 3.x, the `-S` flag **omits the `Salted__` header**, so the file must be assembled
manually:

```bash
# Encrypt with the original salt (produces raw ciphertext, no header)
openssl aes-128-cbc -md sha256 -S <original_salt_hex> \
  -pass "pass:<hex_key>" \
  -in modified_config.txt \
  -out cipher.bin

# Prepend the Salted__ header + salt bytes
printf 'Salted__' > output.enc
echo "<original_salt_hex>" | xxd -r -p >> output.enc
cat cipher.bin >> output.enc
```

**Verification:** re-encrypting the *unmodified* config with the original salt produces a
byte-identical copy of the original `.enc` file. This confirms the encryption parameters
(`-md sha256`, AES-128-CBC, the derived hex passphrase) are correct.

### 2. The filename must contain the product class

The router's web UI (JavaScript) validates the uploaded filename. Any file whose name does not
contain the product class string (e.g. `JCO4032` or `JCOW414`) is rejected with:

> *"Invalid File Selected. Please provide a Valid File."*

This is a client-side check, not a content check. Naming the output `backup_root_ready.enc`
fails; naming it `RSVXXXXXXXXXXX_JCO4032_root.enc` passes.

---

## Hidden Backup/Restore UI on R2.57

On firmware R2.57, Jio commented out the Backup/Restore forms in the web panel HTML. The
page under Maintenance still exists but the buttons are invisible. To restore them:

1. Go to the **Factory Default Settings** page (under Maintenance).
2. Right-click **"Factory Default settings"** → **Inspect** to open the browser developer tools.
3. Find the `<!-- ... -->` HTML comment block containing the backup/restore forms.
4. Right-click the comment → **Edit as HTML** → remove the `<!--` and `-->` delimiters → apply.
5. The Backup and Restore buttons appear.

When using the **Restore** form, its hidden `thispage` field is set to `backupRestore.html`.
Change the value to `factoryDefault.html` (edit it in the developer tools) — otherwise the
form submission targets a page that doesn't load on R2.57.

---

## What worked: the full sequence

1. **Export backup** from the R2.52+ web panel (unhide the forms first on R2.57 — see above).
2. **Brute-force the encryption key** using the serial number and default SSID from the router label.
3. **Decrypt**, inject the telnet payload on line 1, recompute the `config.checksum`, and
   re-encrypt using the original salt.
4. **Name the patched file** with the product class in the filename (e.g. `…_JCO4032_root.enc`).
5. **Restore the patched backup** (Maintenance → Backup/Restore → Restore). The web UI shows
   *"Failed to update configuration (checksum error)"*—this is expected; the payload already
   executed.
6. **Telnet in:** `telnet 192.168.29.1 23` → `root` / `password`.
7. **Flash OpenWrt** directly from the root shell — no firmware downgrade needed. Follow
   Steps 2–3 of the README to write the `.trx` image to Bank 1 and reboot.

---

## Tools and references

- [JFC-Group/JF-Customisation `keyguesser.py`](https://github.com/JFC-Group/JF-Customisation/blob/main/keyguesser.py) — the community key-guesser for newer firmware backups.
- [OpenWrt Wiki: Sercomm JCOW414](https://openwrt.org/toh/sercomm/jcow414) — documents the filename validation and expected checksum error.
- [Asjohn720/jiofiber-jcow414-openwrt](https://github.com/Asjohn720/jiofiber-jcow414-openwrt) — upstream project with the root-unlock scripts, device tree, and `.trx` images.
- [India Broadband Forum: JCO4032 Settings Import/Export](https://broadband.forum/threads/jiofiber-router-jco4032-settings-import-export.231300/)
