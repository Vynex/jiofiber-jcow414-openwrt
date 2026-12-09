#!/usr/bin/env python3
"""
JioFiber Backup Patcher — Root Unlock for JCOW414 / JCO4032
Supports all firmware versions: R2.15 (fixed keys) and R2.39+ (per-device derived keys).

Usage:
  python3 jiofiber_backup_patcher.py <backup.enc> [--ssid XXXXX] [--serial RSXXXXXXXXXX]

The serial number is auto-detected from the .enc filename.
The SSID suffix (the part after "JioFiber-") is only needed for firmware >= R2.39
and is prompted interactively if not supplied and the fixed R2.15 keys fail.

Based on research by:
  - Anand (@Asjohn720) — original root-unlock payload and fixed R2.15 keys
  - gpsarathy — static decryption key research
  - itsyourap / JFC-Group — keyguesser.py per-device key derivation for newer firmware
"""

import argparse
import hashlib
import os
import re
import subprocess
import sys
import tempfile
from itertools import permutations

# ── Constants ────────────────────────────────────────────────────────────────

UNIVERSAL_PAYLOAD = (
    'config.userdb = {} os.execute("telnetd -p 23; /usr/sbin/telnetd; '
    '/pfrm2.0/bin/iptables -I fwInBypass -p tcp --dport 23 -m ifgroup '
    '--ifgroup-in 0x1/0x1 -j ACCEPT 2>/dev/null; '
    'iptables -I INPUT -p tcp --dport 23 -j ACCEPT 2>/dev/null; '
    'echo -e \\"password\\npassword\\" | passwd root");'
)

# Fixed passphrases used by R2.15 firmware (passed directly to openssl -pass)
FIXED_KEYS = [
    "BE F2 26 75 7C B1 49 CB 04 CD CA 84 DC 5B E9 55",
    "BE E9 5B 75 34 3E 75 DC 5E F2 B1 75 75 CA 75 0A",
]

# Firmware key strings embedded in R2.39+ firmware (used in key derivation)
FIRMWARE_KEY_STRINGS = [
    "1n0NaZQnC9oxcfwf", "us4AQiJAgbj0Fmxq", "NTqK8Ps5iFke8zrp",
    "bfqerloC15y79WQZ", "9gNzEbuDjtyT9Pyc", "uuphsZuO92AZW5GJ",
    "qdySWmmvYKdBcO53", "Q7ODauKsxUAUtbR7", "Kohgiem4joochei3",
    "6f1D27JyLm70GUUu", "zuFbKywMhJjVEhk3", "6uMrt5ricsD1ABDh",
    "iPjZ8bYm6s3uGYVf", "QGwaPHx2K1rNDTmL", "fJ7OeRF2TvqKdR30",
]

# ── Helpers ──────────────────────────────────────────────────────────────────

def openssl_decrypt(infile, outfile, passphrase, md_hash="sha256"):
    """Try to decrypt with openssl.  Returns True on success."""
    cmd = [
        "openssl", "aes-128-cbc", "-d", "-md", md_hash,
        "-pass", f"pass:{passphrase}",
        "-in", infile, "-out", outfile,
    ]
    r = subprocess.run(cmd, capture_output=True)
    return r.returncode == 0


def openssl_encrypt_raw(infile, salt_hex, passphrase, md_hash="sha256"):
    """Encrypt and return raw ciphertext bytes (no Salted__ header)."""
    cmd = [
        "openssl", "aes-128-cbc", "-md", md_hash,
        "-S", salt_hex,
        "-pass", f"pass:{passphrase}",
        "-in", infile,
    ]
    r = subprocess.run(cmd, capture_output=True)
    if r.returncode != 0:
        raise RuntimeError(f"openssl encrypt failed: {r.stderr.decode()}")
    return r.stdout


def derive_hex_key(raw_passphrase, md_hash="sha256"):
    """Derive the 32-char hex key from a raw passphrase (keyguesser step 1)."""
    cmd = [
        "openssl", "enc", "-aes-128-cbc", "-md", md_hash,
        "-k", raw_passphrase, "-P", "-nosalt",
    ]
    r = subprocess.run(cmd, capture_output=True, text=True)
    m = re.search(r"key=([0-9A-Fa-f]+)", r.stdout)
    return m.group(1) if m else None


def is_valid_config(path):
    """Check whether a decrypted file looks like a JioFiber Lua config."""
    try:
        with open(path, "r", encoding="latin-1") as f:
            head = f.read(512)
        return "config" in head.lower()
    except Exception:
        return False


def extract_salt(enc_path):
    """Read the 8-byte salt from a Salted__ openssl file (hex string)."""
    with open(enc_path, "rb") as f:
        header = f.read(16)
    if header[:8] != b"Salted__":
        raise ValueError("File does not start with Salted__ header")
    return header[8:16].hex()


def extract_serial(filename):
    """Try to extract the serial number from the .enc filename."""
    base = os.path.basename(filename)
    m = re.match(r"(RS[A-Z0-9]+)_", base)
    return m.group(1) if m else None


def extract_product_class(filename):
    """Extract the product class (e.g. JCOW414, JCO4032) from the filename."""
    base = os.path.basename(filename)
    m = re.search(r"(JCOW?\d+)", base, re.IGNORECASE)
    return m.group(1) if m else None


# ── Key-finding logic ────────────────────────────────────────────────────────

def try_fixed_keys(enc_path, tmp_dec):
    """Phase 1: try the two fixed R2.15 passphrases."""
    for md in ("sha256", "md5"):
        for key in FIXED_KEYS:
            if openssl_decrypt(enc_path, tmp_dec, key, md) and is_valid_config(tmp_dec):
                return key, md, "fixed"
            if os.path.exists(tmp_dec):
                os.remove(tmp_dec)
    return None, None, None


def try_derived_keys(enc_path, tmp_dec, serial, ssid):
    """Phase 2: brute-force using serial + SSID + firmware key strings."""
    count = 0
    elements = [serial] + ([ssid] if ssid else [])

    for ks in FIRMWARE_KEY_STRINGS:
        pool = elements + [ks]
        for length in range(1, len(pool) + 1):
            for combo in permutations(pool, length):
                raw = "".join(combo)
                for md in ("sha256", "md5"):
                    hex_key = derive_hex_key(raw, md)
                    if not hex_key:
                        continue
                    count += 1
                    # Try hex key as passphrase (the keyguesser approach)
                    for md2 in ("sha256", "md5"):
                        if openssl_decrypt(enc_path, tmp_dec, hex_key, md2) and is_valid_config(tmp_dec):
                            return hex_key, md2, "derived"
                        if os.path.exists(tmp_dec):
                            os.remove(tmp_dec)
                if count % 100 == 0:
                    print(f"    ...tried {count} derived keys so far")

    return None, None, None


# ── Patching logic ───────────────────────────────────────────────────────────

def patch_config(dec_path):
    """Inject the root payload on line 1 and recompute the checksum."""
    with open(dec_path, "r", encoding="latin-1") as f:
        lines = f.readlines()

    # Inject payload on line 1
    lines[0] = UNIVERSAL_PAYLOAD + "\n"

    # Recompute checksum (MD5 of all config.* lines except config.checksum)
    config_text = "".join(
        l for l in lines
        if l.startswith("config.") and not l.startswith("config.checksum")
    )
    new_checksum = hashlib.md5(config_text.encode("latin-1")).hexdigest()

    # Update the checksum line
    for i, line in enumerate(lines):
        if line.startswith("config.checksum"):
            lines[i] = f'config.checksum = "{new_checksum}"\n'
            break

    with open(dec_path, "w", encoding="latin-1") as f:
        f.writelines(lines)

    return new_checksum


def build_enc_file(plaintext_path, output_path, salt_hex, passphrase, md_hash):
    """Encrypt the patched config and assemble the .enc with the Salted__ header."""
    cipher = openssl_encrypt_raw(plaintext_path, salt_hex, passphrase, md_hash)
    with open(output_path, "wb") as f:
        f.write(b"Salted__")
        f.write(bytes.fromhex(salt_hex))
        f.write(cipher)


# ── Main ─────────────────────────────────────────────────────────────────────

def main():
    parser = argparse.ArgumentParser(
        description="Patch a JioFiber config backup to enable root Telnet access."
    )
    parser.add_argument("enc_file", help="Path to the downloaded .enc backup file")
    parser.add_argument(
        "--ssid", default=None,
        help="Default SSID suffix (the part after 'JioFiber-', e.g. 'xAbC3'). "
             "Only needed for firmware >= R2.39. Prompted if not given and needed."
    )
    parser.add_argument(
        "--serial", default=None,
        help="Router serial number (e.g. RSVXXXXXXXXXXX). "
             "Auto-detected from the .enc filename if not given."
    )
    args = parser.parse_args()

    enc_path = os.path.abspath(args.enc_file)
    if not os.path.isfile(enc_path):
        print(f"Error: file not found: {enc_path}")
        sys.exit(1)

    serial = args.serial or extract_serial(enc_path)
    product_class = extract_product_class(enc_path)

    print("=" * 65)
    print("  JioFiber Backup Patcher — Root Unlock")
    print("  Supports R2.15 (fixed keys) and R2.39+ (per-device keys)")
    print("=" * 65)
    print(f"\n  Input file : {os.path.basename(enc_path)}")
    print(f"  Serial     : {serial or '(not detected — supply with --serial)'}")
    print(f"  Product    : {product_class or '(not detected)'}")

    # Extract the original salt (needed for re-encryption)
    salt_hex = extract_salt(enc_path)
    print(f"  Salt       : {salt_hex}")

    # ── Phase 1: Try fixed R2.15 keys ────────────────────────────────────
    print("\n[1/4] Trying fixed R2.15 keys...")
    with tempfile.NamedTemporaryFile(suffix=".txt", delete=False) as tmp:
        tmp_dec = tmp.name

    passphrase, md_hash, method = try_fixed_keys(enc_path, tmp_dec)

    if not passphrase:
        # ── Phase 2: Derive per-device key ───────────────────────────────
        print("[!]   Fixed keys failed — this backup is from firmware >= R2.39.")

        if not serial:
            print("\nError: could not detect serial number from the filename.")
            print("Supply it with --serial RSXXXXXXXXXX")
            sys.exit(1)

        ssid = args.ssid
        if not ssid:
            ssid = input(
                "\n  Enter your default SSID suffix (the part after 'JioFiber-',\n"
                "  printed on the router label, e.g. 'xAbC3'): "
            ).strip()
            if not ssid:
                print("Error: SSID suffix is required for firmware >= R2.39.")
                sys.exit(1)

        print(f"\n[1/4] Brute-forcing per-device key (serial={serial}, ssid={ssid})...")
        passphrase, md_hash, method = try_derived_keys(enc_path, tmp_dec, serial, ssid)

    if not passphrase:
        print("\n[-] Error: could not find the decryption key.")
        print("    Double-check the serial number and default SSID.")
        os.remove(tmp_dec)
        sys.exit(1)

    print(f"[+]   Key found ({method}): {passphrase[:40]}{'...' if len(passphrase) > 40 else ''}")

    # ── Verify decryption ────────────────────────────────────────────────
    if not is_valid_config(tmp_dec):
        # Shouldn't happen, but just in case
        print("[-] Decrypted content does not look like a valid config.")
        os.remove(tmp_dec)
        sys.exit(1)

    # ── Patch the config ─────────────────────────────────────────────────
    print("[2/4] Injecting root Telnet payload into config line 1...")
    new_checksum = patch_config(tmp_dec)
    print(f"      New checksum: {new_checksum}")

    # ── Re-encrypt ───────────────────────────────────────────────────────
    print("[3/4] Re-encrypting with original salt...")
    # Build output filename: keep the product class in the name (required by router web UI)
    enc_dir = os.path.dirname(enc_path) or "."
    if product_class:
        out_name = f"{serial or 'backup'}_{product_class}_root.enc"
    else:
        out_name = "backup_root_ready.enc"
    out_path = os.path.join(enc_dir, out_name)

    build_enc_file(tmp_dec, out_path, salt_hex, passphrase, md_hash)
    os.remove(tmp_dec)

    # ── Verify round-trip ────────────────────────────────────────────────
    print("[4/4] Verifying round-trip decryption...")
    with tempfile.NamedTemporaryFile(suffix=".txt", delete=False) as tmp:
        verify_path = tmp.name
    if openssl_decrypt(out_path, verify_path, passphrase, md_hash) and is_valid_config(verify_path):
        print("      Round-trip verification passed!")
    else:
        print("[!]   Warning: round-trip verification failed — the file may not restore correctly.")
    if os.path.exists(verify_path):
        os.remove(verify_path)

    # ── Done ─────────────────────────────────────────────────────────────
    print("\n" + "=" * 65)
    print(f"  SUCCESS! Patched backup written to:")
    print(f"  {out_path}")
    print("=" * 65)
    print("\nNext steps:")
    print("  1. In the router web panel, go to: Maintenance → Backup/Restore")
    print(f"  2. Under Restore, choose '{out_name}' and click Restore")
    print("  3. 'Checksum error' in the web UI is normal and expected")
    print("  4. Connect via Telnet:  telnet 192.168.29.1 23")
    print("     Username: root  /  Password: password")
    if method == "derived":
        print("\n  NOTE: You rooted from firmware >= R2.39. Before flashing OpenWrt,")
        print("  downgrade to R2.15 first — the bootloader rejects the OpenWrt")
        print("  image when flashed from newer firmware. See docs/FLASHING-FROM-R2.52.md")


if __name__ == "__main__":
    main()
