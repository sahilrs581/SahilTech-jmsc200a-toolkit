# Sahil Tech — JMSC200A Master Toolkit (Portable Edition)

A clean, portable, menu-driven Windows 10/11 toolkit by **Sahil Tech** for managing, backing up, customizing, and flashing custom Android TV OS onto the **Reliance Jio Set-Top Box (`JMSC200A` / `ohm` / Amlogic S905X4)**.

Works from **any folder path** — including paths with spaces or parentheses like `Downloads (1)`.

---

## Features

### Automated Setup
- **`[1]` Full Auto Setup** — Connects to your `JMSC200A` (USB or Wi-Fi), saves a device info/package snapshot, downloads & verifies `v4.1.0` ROM images with SHA-256 checksums, verifies model (`JMSC200A`), `product: ohm`, `current-slot: a`, and `unlocked: yes`, then flashes safely via `fastbootd` and reboots.

### Manual Tools
| Option | Tool | Description |
|---|---|---|
| `[2]` | **Connect / Change Target** | Auto-detect USB/Wi-Fi STB or enter IP, `IP:PORT`, or USB serial manually |
| `[3]` | **Connection & Device Info** | Shows ADB, Fastboot, Device Manager (`VID_18D1`), model, build, Android version, slot, Verified Boot, SELinux, kernel, launcher, IME, DNS, Voice service, Magisk, GMS/Play Store, storage |
| `[4]` | **Google USB Driver** | Auto-downloads & installs official `android_winusb.inf` via `pnputil` |
| `[5]` | **Backup Info & Settings** | Read-only snapshot of `getprop`, `settings`, package lists, default Home, storage & kernel (no root required) |
| `[6]` | **APK Manager** | Install single `.apk`, install split-APK folders (`install-multiple`), batch install `apks\`, pull single or split APKs safely, list & uninstall user apps |
| `[7]` | **Switch Default Launcher** | Auto-detects installed HOME launchers (CleanYourTV, Projectivy, Monet, TV Home, Stock Jio) |
| `[8]` | **Switch Default Keyboard** | Switch between installed IMEs (e.g., Gboard / LeanKeyboard) |
| `[9]` | **Ad-Blocker (AdGuard DNS)** | Toggle `dns.adguard-dns.com` Private DNS ON / OFF |
| `[10]` | **Jio Ads & Bloat Toggle** | Reversible `disable-user` / `enable` for Jio launcher, screensaver, ads, widget, and auto-updater |
| `[11]` | **Download / Verify ROM** | Downloads `v4.1.0` images + extracts `super_custom.img.zip` + verifies SHA-256 |
| `[12]` | **Flash Custom OS (`fastbootd`)** | Strict safety-checked `fastbootd` flasher (`vbmeta_a`, `vbmeta_system_a`, `boot_a`, `odm_ext_a`, `super`) |
| `[13]` | **Reboot Menu** | Normal, Bootloader, Fastbootd, Recovery, or Fastboot → Android |
| `[14]` | **Screen Control (`scrcpy`)** | Auto-downloads and launches `scrcpy` for PC mouse & keyboard control |
| `[15]` | **ADB Shell** | Interactive shell on the selected STB |

---

## Quick Start (Windows 10 / 11)

1. Download or clone this repository:
   ```cmd
   git clone https://github.com/YOUR_USERNAME/sahil-tech-jmsc200a-toolkit.git
   ```
2. Double-click **`SahilTech_JMSC200A_Manager.bat`**.
3. On first run, the toolkit automatically downloads **Google `platform-tools`** (`adb.exe` / `fastboot.exe`) into `bin\`.
   - **Google USB Driver** (`usb_driver\`) and **`scrcpy`** (`scrcpy\`) auto-download when you select Options `[4]` or `[14]`.
   - **ROM images** (`release\`) auto-download and SHA-256 verify when you select Options `[1]`, `[11]`, or `[12]`.

---

## Prerequisites for Flashing

> **Note:** This repository does **not** include bootloader-unlock exploits, stock dumps, or third-party binaries.

1. **Supported Model ONLY:** **`JMSC200A`** (`ohm` / `MSTB`, Android 11 A/B, slot `_a`). **Do NOT flash onto `JMSB200A`, `JMSD200A`, `JHSC200`, or other models.**
2. **Unlocked Bootloader:** Your `JMSC200A` must already report `unlocked: yes` in Fastboot before using Options `[1]` or `[12]`.
3. **USB Cable & Port:** Use a standard **USB-A to USB-A Male data cable** (no OTG) plugged into the STB's **black USB 2.0 port** (the blue USB 3.1 port will not detect in Fastboot).
4. **Fastboot `????????????` Quirk:** Unplug the USB cable from the **PC side** for 2 seconds and plug it back in, or refresh the driver in Device Manager using `usb_driver\android_winusb.inf` (`Android Bootloader Interface`).
5. **Back Up First:** Always keep your own stock partition backup safe before flashing.
6. **Never Re-lock the Bootloader** while running a custom OS or Magisk-patched boot image — doing so will brick the STB.

---

## Folder Structure

```text
SahilTech_JMSC200A_Manager.bat   # Portable Windows launcher
scripts\
  sahil_tech_helper.ps1          # Core automation & manual toolkit logic
release\
  sha256sums.txt                 # SHA-256 checksums for v4.1.0 images
LICENSE                          # MIT License (Sahil Tech)
README.md                        # Documentation
```

*(Auto-created/ignored locally: `bin\`, `usb_driver\`, `scrcpy\`, `apks\`, `backups\`, `config.json`, `release\*.img`, `release\*.zip`.)*

---

## Credits & Upstream Projects

- **Toolkit Author & Branding:** **Sahil Tech**
- **Custom OS (`v4.1.0`):** [mrsmith404/JMSC200A-Custom-OS](https://github.com/mrsmith404/JMSC200A-Custom-OS)
- **CleanYourTV Launcher:** [Gathin23/cleanyourtv](https://github.com/Gathin23/cleanyourtv)
- **Screen Mirroring / Control:** [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy)
- **Platform Tools & USB Driver:** Google Android Developer Tools
- **LineageOS 18.1 ATV / Stock Reference:** [usefulnpc/JMSC200A-lineage-os-tv](https://github.com/usefulnpc/JMSC200A-lineage-os-tv), [usefulnpc/JMSC200A-stock-rom](https://github.com/usefulnpc/JMSC200A-stock-rom)

---

## Disclaimer

Provided for educational purposes and use on hardware you personally own. Flashing firmware carries inherent risk — always verify model compatibility and keep backups. **Sahil Tech** is not responsible for bricked devices, data loss, or warranty issues.
