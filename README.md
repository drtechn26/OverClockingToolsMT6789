# OverclockingTools Sandbox — MT6789 (MediaTek Helio G99)

**Language:** **English** (Default) | [Bahasa Indonesia](README.id.md)

A self-contained sandbox toolkit for GPU overclocking and undervolting on **MediaTek MT6789 (Helio G99)** devices (tested on **Infinix X6837 / Infinix Hot 40 Pro**).

It patches **both** GPU frequency/voltage tables consistently from clean source files, verifies every patched entry via round-trip inspection, and packages a ready-to-flash **AnyKernel3** `.zip` (supporting both `ext4` and `EROFS` `vendor_dlkm` partitions as well as `vendor_boot`).

---

## Table of Contents

1. [How It Works](#how-it-works)
2. [Requirements & Environment](#requirements--environment)
3. [Directory Structure](#directory-structure)
4. [Quick Start](#quick-start)
5. [Configuration Guide (`1OPP` vs `45OPP`)](#configuration-guide-1opp-vs-45opp)
6. [Output ZIP Naming Placeholders](#output-zip-naming-placeholders)
7. [Source Dumping & Unpacking (`vendor_boot` & `.ko`)](#source-dumping--unpacking-vendor_boot--ko)
8. [CLI & Script Reference](#cli--script-reference)
9. [Technical Reference (Offsets & Formulas)](#technical-reference-offsets--formulas)
10. [Troubleshooting & Notes](#troubleshooting--notes)

---

## How It Works

On MediaTek MT6789, GPU operating points (OPP00–OPP44, 45 entries total) live in two places that must stay aligned:

1. **`vendor_boot.img` (Device Tree `opp-table0`)**:
   - Unpacked with `magiskboot`, decompiled with `dtc`, patched on `opp00`–`opp44` (`opp-hz`, `opp-microvolt`), recompiled back to `dtb`, verified by round-trip decompilation, and repacked into `vendor_boot.img`.
2. **`vendor_dlkm` kernel module (`mtk_gpufreq_mt6789.ko`)**:
   - Binary-patched across all 45 entries starting at offset `0x0BC10` (48144) with a 24-byte stride (`freq`, `volt`, `vsram`), then verified via `od`.

During every build, `source/` is treated as **read-only**: all work happens inside temporary directories under `Making/generate/`, which are automatically cleaned up when packaging finishes.

---

## Requirements & Environment

- **Shell**: Works in **Termux** (`dash`) and **Android root/MT Manager** (`/system/bin/sh` `mksh`).
- **Root access (KernelSU / Magisk / APatch)**:
  - **Not needed** for patching and generating ZIPs when running in Termux with existing files in `source/`.
  - **Required** for:
    - Dumping `vendor_boot.img` from `/dev/block/...` (`unpack_vendor_boot.sh`)
    - Dumping `mtk_gpufreq_mt6789.ko` from `/vendor_dlkm/lib/modules/` (`dump_ko.sh`)
    - Copying executables to `/data/drtechn/tools` (`setuptools.sh`) for non-Termux root runners
    - Flashing the generated AnyKernel3 `.zip` (ensure `vbmeta` verification is disabled on your device).
- **Important Android storage note**: `/storage/emulated/0` is mounted `noexec`, so invoke scripts with `sh <script>.sh` (do not run `./<script>.sh` directly).

---

## Directory Structure

```text
OverclockingTools/
├── README.md                  # Primary documentation (English)
├── README.id.md               # Indonesian documentation
├── generate.sh                # Main CLI & interactive menu entrypoint
├── generate_1opp.sh           # 1-command shortcut to build 1OPP ZIP
├── generate_45opp.sh          # 1-command shortcut to build 45OPP ZIP
├── unpack_vendor_boot.sh      # Unpack vendor_boot.img -> dtb, ramdisk.cpio, dtb.dts (auto-dd if missing)
├── dump_ko.sh                 # Copy mtk_gpufreq_mt6789.ko from device to source/mtkgpu/ (if missing / --force)
├── setuptools.sh              # Copy tools/ binaries to /data/drtechn/tools (chmod 777) for non-Termux root
│
├── source/                    # Clean source assets (never mutated during builds)
│   ├── anykernel/             # AnyKernel3 flasher template (META-INF/, anykernel.sh, tools/)
│   ├── mtkgpu/
│   │   └── mtk_gpufreq_mt6789.ko
│   └── vendor_boot/
│       ├── vendor_boot.img
│       ├── ramdisk.cpio
│       ├── dtb
│       └── dtb.dts
│
├── Making/
│   ├── conf/                  # User-editable configs & naming templates
│   │   ├── 1opp.conf          # Uniform settings for 1OPP mode (MHZ, VOLT_UV, VSRAM_UV)
│   │   ├── 1opp_name.conf     # 1OPP output ZIP filename template & options
│   │   ├── 1opp_dts.conf      # Auto-synced DTB config for 1OPP (editable if SEPARATE_DTS_CONF=1)
│   │   ├── 45opp.conf         # Per-OPP table (00-44) for 45OPP mode
│   │   ├── 45opp_name.conf    # 45OPP output ZIP filename template & options
│   │   ├── 45opp_dts.conf     # Auto-synced DTB config for 45OPP (editable if SEPARATE_DTS_CONF=1)
│   │   └── calc_oc.sh         # Hex calculator for DTS & KO values
│   ├── stepsource/            # Modular worker scripts
│   │   ├── env.sh             # PATH/LD_LIBRARY_PATH & binary auto-detection (Termux/busybox/7za)
│   │   ├── unpack_vendor_boot.sh
│   │   ├── dump_ko.sh
│   │   ├── patch_1opp_ko.sh
│   │   ├── patch_1opp_dts.sh
│   │   ├── patch_45opp_ko.sh
│   │   └── patch_45opp_dts.sh
│   └── generate/              # Build pipeline & intermediate artifacts
│       ├── build.sh           # End-to-end sandbox builder (`1opp` | `45opp`)
│       ├── build_1opp.sh
│       ├── build_45opp.sh
│       ├── mtkgpu/            # Latest patched .ko
│       └── vendor_boot/       # Latest patched .dts + manual makedtbdts.sh / compiledtbdts.sh helpers
│
├── out/
│   ├── 1opp/                  # Generated 1OPP flashable ZIPs
│   └── 45opp/                 # Generated 45OPP flashable ZIPs
│
└── tools/                     # Core CLI binaries (dtc, magiskboot, busybox, 7za, zip, unzip, awk, od, dd)
```

---

## Quick Start

```sh
cd /storage/emulated/0/OverclockingTools

# 1. (Optional, only if using non-Termux root runner such as MT Manager)
sudo sh setuptools.sh --refresh

# 2. (Optional, runs automatically during build if source files are missing)
sh unpack_vendor_boot.sh
sh dump_ko.sh

# 3. Edit config:
#    - 1OPP mode : Making/conf/1opp.conf  (+ Making/conf/1opp_name.conf)
#    - 45OPP mode: Making/conf/45opp.conf (+ Making/conf/45opp_name.conf)

# 4. Generate flashable AnyKernel3 ZIP:
sh generate_1opp.sh        # or: sh generate.sh 1opp
sh generate_45opp.sh       # or: sh generate.sh 45opp
sh generate.sh all         # build both 1OPP and 45OPP
```

Output ZIPs appear in `out/1opp/` and `out/45opp/` using filenames resolved directly from your config values.

---

## Configuration Guide (`1OPP` vs `45OPP`)

### `1OPP` Mode (Uniform Lock / Single Step Across All 45 OPPs)
Applies the same frequency and voltages to every entry from `OPP00` to `OPP44`.

Edit `Making/conf/1opp.conf`:
```ini
MHZ=1700
VOLT_UV=1093750
VSRAM_UV=1093750
```
- `MHZ`: Target GPU frequency in MHz (`1700` = 1.70 GHz).
- `VOLT_UV`: GPU core voltage in microvolts (`1093750` = 1.09375 V).
- `VSRAM_UV`: GPU SRAM voltage in microvolts (applied to `.ko`; typically `>= VOLT_UV`).

### `45OPP` Mode (Full Per-OPP Curve `00`–`44`)
Allows custom frequency/voltage per OPP index (`00` = highest, `44` = lowest).

Edit `Making/conf/45opp.conf`:
```text
# Format: OPP MHZ VOLT_UV VSRAM_UV
00 1600 1012500 1012500
01 1500 1000000 1000000
...
44 390 675000 750000
```

### Shared vs Separate DTB Config (`SEPARATE_DTS_CONF`)
- By default (`SEPARATE_DTS_CONF=0` in `1opp_name.conf` / `45opp_name.conf`), **`1opp.conf` / `45opp.conf` drives both KO and DTB**, and automatically syncs `1opp_dts.conf` / `45opp_dts.conf` so KO and DTB never go out of sync.
- Set `SEPARATE_DTS_CONF=1` only if you intentionally want `vendor_boot` DTB to use separate values from `1opp_dts.conf` or `45opp_dts.conf`.

---

## Output ZIP Naming Placeholders

Configure output filenames in `Making/conf/1opp_name.conf` or `Making/conf/45opp_name.conf`.

### `1opp_name.conf` placeholders (populated from `1opp.conf`)
| Placeholder | Description | Example |
|---|---|---|
| `{MODE}` | Mode identifier | `1opp` |
| `{MHZ}` | Target frequency | `1700` |
| `{VOLT_UV}` | Core voltage (uV) | `1093750` |
| `{VSRAM_UV}` | SRAM voltage (uV) | `1093750` |
| `{VOLT_MV}` | Core voltage (mV) | `1093.75` |
| `{VSRAM_MV}` | SRAM voltage (mV) | `1093.75` |
| `{TAG}` | Raw `TAG=` value | `v2` |
| `{_TAG}` | `_<TAG>` if non-empty, else blank | `_v2` |
| `{DATE}` | Build date (`YYYYMMDD`) | `20261205` |

### `45opp_name.conf` placeholders (populated from `45opp.conf`)
| Placeholder | Description | Example |
|---|---|---|
| `{MODE}` | Mode identifier | `45opp` |
| `{MAX_MHZ}` / `{MHZ}` | Highest frequency (`OPP00`) | `1600` |
| `{MIN_MHZ}` | Lowest frequency (`OPP44`) | `390` |
| `{VOLT_UV}` | `OPP00` core voltage (uV) | `1012500` |
| `{VSRAM_UV}` | `OPP00` SRAM voltage (uV) | `1012500` |
| `{MIN_VOLT_UV}` | `OPP44` core voltage (uV) | `675000` |
| `{VOLT_MV}` / `{VSRAM_MV}` | `OPP00` voltages (mV) | `1012.5` |
| `{TAG}` / `{_TAG}` / `{DATE}` | Optional tag & build date | `_test` |

### Extra options in `*_name.conf`
- `OVERWRITE=1`: Overwrite existing `.zip` with the same name (`0` appends `_v2`, `_v3`, ...).
- `SEPARATE_DTS_CONF=0`: Use `1opp.conf` / `45opp.conf` for both KO & DTB (`1` uses `*_dts.conf` for DTB).

---

## Source Dumping & Unpacking (`vendor_boot` & `.ko`)

### `unpack_vendor_boot.sh`
Extracts `dtb`, `ramdisk.cpio`, and decompiles `dtb.dts` into `source/vendor_boot/`.
- `sh unpack_vendor_boot.sh`: Uses existing `source/vendor_boot/vendor_boot.img` (skips `dd`); if missing, automatically dumps active slot `vendor_boot` partition via root `dd`.
- `sh unpack_vendor_boot.sh --dd`: Forces a fresh `dd` dump from `/dev/block/.../vendor_boot<slot>`, then unpacks and decompiles.
- `sh unpack_vendor_boot.sh --dd-only [out_img]`: Only performs the `dd` partition dump without unpacking.
- `sh unpack_vendor_boot.sh <custom.img> [out_dir]`: Unpacks & decompiles any custom `vendor_boot.img` into `[out_dir]`.

### `dump_ko.sh`
Fetches `mtk_gpufreq_mt6789.ko` from `/vendor_dlkm/lib/modules/` (fallback `/vendor/lib/modules/`) via root.
- `sh dump_ko.sh`: Skips if `source/mtkgpu/mtk_gpufreq_mt6789.ko` already exists; otherwise dumps it.
- `sh dump_ko.sh --force`: Forces re-copying from the live device.
- `sh dump_ko.sh <out_ko> [--force]`: Dumps to a custom file path.

*(Both `unpack_vendor_boot.sh` and `dump_ko.sh` are also invoked automatically by `build.sh` if `source/` files are missing.)*

---

## CLI & Script Reference

| Command | Action |
|---|---|
| `sh generate.sh` | Launch interactive menu (`1`–`8`, `0` to exit) |
| `sh generate.sh 1opp` (or `sh generate_1opp.sh`) | Build flashable `1OPP` ZIP to `out/1opp/` |
| `sh generate.sh 45opp` (or `sh generate_45opp.sh`) | Build flashable `45OPP` ZIP to `out/45opp/` |
| `sh generate.sh all` | Build both `1OPP` and `45OPP` ZIPs |
| `sh generate.sh verify` | Show active configs, naming templates, and top `source/` OPP rows |
| `sh generate.sh dump` | Dump OPP tables from `source/` into `Making/conf/45opp.conf` & `45opp_dts.conf` |
| `sh generate.sh unpack` | Run `unpack_vendor_boot.sh` |
| `sh generate.sh dd-vb` | Run `unpack_vendor_boot.sh --dd` |
| `sh generate.sh dump-ko` | Run `dump_ko.sh` |
| `sh Making/conf/calc_oc.sh [MHZ] [UV] [VSRAM]` | Calculate DTS & KO little-endian hex values (defaults to `1opp.conf`) |
| `sh Making/stepsource/patch_45opp_ko.sh verify <file.ko>` | Print full 45-entry OPP table from any `.ko` |
| `sh Making/stepsource/patch_45opp_dts.sh verify <file.dts>` | Print full 45-entry `opp-table0` from any `.dts` |
| `sudo sh setuptools.sh --refresh` | Sync trimmed `tools/` (`8.2M`) to `/data/drtechn/tools` |

---

## Technical Reference (Offsets & Formulas)

- **`mtk_gpufreq_mt6789.ko`** (`aarch64` ELF):
  - Table start offset: `0x0BC10` (`48144` bytes)
  - Entry stride: `24` bytes (`0x18`), `45` entries (`OPP00`–`OPP44`)
  - First 12 bytes per entry (3 × `uint32` little-endian):
    - `freq = MHZ * 1000` (kHz)
    - `volt = VOLT_UV / 10` (10 µV units)
    - `vsram = VSRAM_UV / 10` (10 µV units)
- **Device Tree (`opp-table0` in `dtb.dts`)**:
  - `opp-hz = <0xHI 0xLO>;` where `hz = MHZ * 1000000` (64-bit big-endian split)
  - `opp-microvolt = <0xHEX>;` where value = `VOLT_UV`
  - **String-encoded DTB quirk**: `dtc` decompiles `0x000c3500` (`800000` uV) as `opp-microvolt = "", "\f5";`. `patch_45opp_dts.sh` decodes C-escaped string arrays back to 32-bit integers automatically during `dump` and `verify`.

---

## Troubleshooting & Notes

- **`Permission denied` when running `./generate.sh`**: Android `/storage/emulated/0` is mounted `noexec`. Always run scripts using `sh generate.sh` (or `sh generate_1opp.sh`).
- **Running outside Termux (e.g., MT Manager root)**: Run `sudo sh setuptools.sh --refresh` once so static/Termux tools are executable in `/data/drtechn/tools`.
- **Empty `Making/generate/vendor_boot/`**: `build.sh` keeps `dtb_patched.dts` and `Making/generate/mtkgpu/mtk_gpufreq_mt6789_patched.ko` for quick inspection while automatically deleting heavy temporary `work_*` and `staging_*` directories on exit.
- **Always keep a stock backup**: Before testing aggressive clocks/voltages, back up your working `vendor_boot` or keep a safe profile ZIP ready in recovery.
