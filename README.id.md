# OverclockingTools Sandbox — MT6789 (MediaTek Helio G99)

**Bahasa:** [English](README.md) (Default) | **Bahasa Indonesia**

Sandbox mandiri untuk overclocking dan undervolting GPU pada perangkat **MediaTek MT6789 (Helio G99)** (teruji pada **Infinix X6837 / Infinix Hot 40 Pro**).

Toolkit ini mem-patch **kedua** tabel frekuensi/voltase GPU secara serempak dari file sumber bersih, memverifikasi ulang seluruh entri hasil compile, lalu mengemasnya menjadi file `.zip` **AnyKernel3** siap flash (mendukung partisi `vendor_dlkm` format `ext4` maupun `EROFS`, serta `vendor_boot`).

---

## Daftar Isi

1. [Cara Kerja](#cara-kerja)
2. [Persyaratan & Lingkungan](#persyaratan--lingkungan)
3. [Struktur Folder](#struktur-folder)
4. [Mulai Cepat](#mulai-cepat)
5. [Panduan Konfigurasi (`1OPP` vs `45OPP`)](#panduan-konfigurasi-1opp-vs-45opp)
6. [Placeholder Penamaan File ZIP](#placeholder-penamaan-file-zip)
7. [Dump & Unpack Sumber (`vendor_boot` & `.ko`)](#dump--unpack-sumber-vendor_boot--ko)
8. [Referensi Perintah & Script](#referensi-perintah--script)
9. [Referensi Teknis (Offset & Rumus)](#referensi-teknis-offset--rumus)
10. [Pemecahan Masalah & Catatan](#pemecahan-masalah--catatan)

---

## Cara Kerja

Pada MediaTek MT6789, tabel OPP GPU (`OPP00`–`OPP44`, total 45 entri) tersimpan di dua tempat yang harus selaras:

1. **`vendor_boot.img` (Device Tree `opp-table0`)**:
   - Di-unpack memakai `magiskboot`, di-decompile dengan `dtc`, di-patch pada `opp00`–`opp44` (`opp-hz`, `opp-microvolt`), di-compile ulang menjadi `dtb`, diverifikasi dengan round-trip decompile, lalu di-repack ke `vendor_boot.img`.
2. **Modul kernel `vendor_dlkm` (`mtk_gpufreq_mt6789.ko`)**:
   - Di-patch secara biner pada seluruh 45 entri mulai offset `0x0BC10` (48144) dengan stride 24 byte (`freq`, `volt`, `vsram`), lalu diverifikasi langsung via `od`.

Selama build, folder `source/` **tidak pernah diubah**; seluruh proses berjalan di folder kerja sementara di bawah `Making/generate/` yang otomatis dibersihkan setelah ZIP selesai dibuat.

---

## Persyaratan & Lingkungan

- **Shell**: Dapat dijalankan dari **Termux** (`dash`) maupun **root shell / MT Manager** (`/system/bin/sh` `mksh`).
- **Akses root (KernelSU / Magisk / APatch)**:
  - **Tidak diperlukan** saat sekadar build ZIP di Termux bila file di `source/` sudah tersedia.
  - **Diperlukan** untuk:
    - Dump `vendor_boot.img` dari `/dev/block/...` (`unpack_vendor_boot.sh`)
    - Menyalin `mtk_gpufreq_mt6789.ko` dari `/vendor_dlkm/lib/modules/` (`dump_ko.sh`)
    - Menyalin binary ke `/data/drtechn/tools` (`setuptools.sh`) untuk eksekusi non-Termux
    - Flashing file `.zip` AnyKernel3 (pastikan verifikasi `vbmeta` sudah dinonaktifkan).
- **Catatan penyimpanan Android**: `/storage/emulated/0` ter-mount sebagai `noexec`, jadi selalu jalankan script dengan `sh <nama_script>.sh` (bukan `./<nama_script>.sh`).

---

## Struktur Folder

```text
OverclockingTools/
├── README.md                  # Dokumentasi utama (English)
├── README.id.md               # Dokumentasi Bahasa Indonesia
├── generate.sh                # Entrypoint utama CLI & menu interaktif
├── generate_1opp.sh           # Shortcut 1-perintah untuk build ZIP mode 1OPP
├── generate_45opp.sh          # Shortcut 1-perintah untuk build ZIP mode 45OPP
├── unpack_vendor_boot.sh      # Unpack vendor_boot.img -> dtb, ramdisk.cpio, dtb.dts (auto-dd jika kosong)
├── dump_ko.sh                 # Ambil mtk_gpufreq_mt6789.ko dari HP ke source/mtkgpu/ (jika kosong / --force)
├── setuptools.sh              # Salin binary tools/ ke /data/drtechn/tools (chmod 777) untuk non-Termux root
│
├── source/                    # Aset sumber bersih (tidak dimodifikasi saat build)
│   ├── anykernel/             # Template flasher AnyKernel3 (META-INF/, anykernel.sh, tools/)
│   ├── mtkgpu/
│   │   └── mtk_gpufreq_mt6789.ko
│   └── vendor_boot/
│       ├── vendor_boot.img
│       ├── ramdisk.cpio
│       ├── dtb
│       └── dtb.dts
│
├── Making/
│   ├── conf/                  # Semua file config & template penamaan yang diedit user
│   │   ├── 1opp.conf          # Nilai seragam mode 1OPP (MHZ, VOLT_UV, VSRAM_UV)
│   │   ├── 1opp_name.conf     # Template penamaan ZIP output 1OPP & opsi
│   │   ├── 1opp_dts.conf      # Config DTB 1OPP auto-sinkron (aktif terpisah bila SEPARATE_DTS_CONF=1)
│   │   ├── 45opp.conf         # Tabel per-OPP (00-44) mode 45OPP
│   │   ├── 45opp_name.conf    # Template penamaan ZIP output 45OPP & opsi
│   │   ├── 45opp_dts.conf     # Config DTB 45OPP auto-sinkron (aktif terpisah bila SEPARATE_DTS_CONF=1)
│   │   └── calc_oc.sh         # Kalkulator hex DTS & KO
│   ├── stepsource/            # Script modular
│   │   ├── env.sh             # Setup PATH/LD_LIBRARY_PATH & deteksi binary (Termux/busybox/7za)
│   │   ├── unpack_vendor_boot.sh
│   │   ├── dump_ko.sh
│   │   ├── patch_1opp_ko.sh
│   │   ├── patch_1opp_dts.sh
│   │   ├── patch_45opp_ko.sh
│   │   └── patch_45opp_dts.sh
│   └── generate/              # Pipeline build & hasil antara
│       ├── build.sh           # Builder sandbox end-to-end (`1opp` | `45opp`)
│       ├── build_1opp.sh
│       ├── build_45opp.sh
│       ├── mtkgpu/            # Hasil .ko ter-patch terakhir
│       └── vendor_boot/       # Hasil .dts ter-patch terakhir + helper makedtbdts.sh / compiledtbdts.sh
│
├── out/
│   ├── 1opp/                  # Hasil ZIP mode 1OPP siap flash
│   └── 45opp/                 # Hasil ZIP mode 45OPP siap flash
│
└── tools/                     # 9 binary inti (dtc, magiskboot, busybox, 7za, zip, unzip, awk, od, dd)
```

---

## Mulai Cepat

```sh
cd /storage/emulated/0/OverclockingTools

# 1. (Opsional, hanya jika menjalankan dari runner root non-Termux seperti MT Manager)
sudo sh setuptools.sh --refresh

# 2. (Opsional, berjalan otomatis saat build bila file source/ belum ada)
sh unpack_vendor_boot.sh
sh dump_ko.sh

# 3. Edit config:
#    - Mode 1OPP : Making/conf/1opp.conf  (+ Making/conf/1opp_name.conf)
#    - Mode 45OPP: Making/conf/45opp.conf (+ Making/conf/45opp_name.conf)

# 4. Generate ZIP AnyKernel3 siap flash:
sh generate_1opp.sh        # atau: sh generate.sh 1opp
sh generate_45opp.sh       # atau: sh generate.sh 45opp
sh generate.sh all         # build 1OPP dan 45OPP sekaligus
```

File `.zip` otomatis tersimpan di `out/1opp/` atau `out/45opp/` dengan nama yang diambil langsung dari isi config.

---

## Panduan Konfigurasi (`1OPP` vs `45OPP`)

### Mode `1OPP` (Seluruh 45 OPP Seragam)
Mengisi seluruh entri `OPP00` hingga `OPP44` dengan frekuensi dan voltase yang sama.

Edit `Making/conf/1opp.conf`:
```ini
MHZ=1700
VOLT_UV=1093750
VSRAM_UV=1093750
```
- `MHZ`: Frekuensi target GPU dalam MHz (`1700` = 1.70 GHz).
- `VOLT_UV`: Voltase core GPU dalam mikrovolt (`1093750` = 1.09375 V).
- `VSRAM_UV`: Voltase SRAM GPU dalam mikrovolt (diterapkan ke `.ko`; umumnya `>= VOLT_UV`).

### Mode `45OPP` (Tabel Per-OPP `00`–`44`)
Mengatur frekuensi dan voltase tiap tingkat OPP secara bebas (`00` = tertinggi, `44` = terendah).

Edit `Making/conf/45opp.conf`:
```text
# Format: OPP MHZ VOLT_UV VSRAM_UV
00 1600 1012500 1012500
01 1500 1000000 1000000
...
44 390 675000 750000
```

### Sinkronisasi DTB & KO (`SEPARATE_DTS_CONF`)
- Secara default (`SEPARATE_DTS_CONF=0` di `1opp_name.conf` / `45opp_name.conf`), **`1opp.conf` / `45opp.conf` dipakai untuk KO sekaligus DTB**, dan otomatis menyinkronkan `1opp_dts.conf` / `45opp_dts.conf` agar keduanya selalu sama.
- Ubah ke `SEPARATE_DTS_CONF=1` hanya jika memang ingin nilai DTB di `vendor_boot` berbeda dari `.ko`.

---

## Placeholder Penamaan File ZIP

Atur format nama file ZIP di `Making/conf/1opp_name.conf` atau `Making/conf/45opp_name.conf`.

### Placeholder `1opp_name.conf` (diambil dari `1opp.conf`)
| Placeholder | Keterangan | Contoh |
|---|---|---|
| `{MODE}` | Nama mode | `1opp` |
| `{MHZ}` | Frekuensi target | `1700` |
| `{VOLT_UV}` | Voltase core (uV) | `1093750` |
| `{VSRAM_UV}` | Voltase SRAM (uV) | `1093750` |
| `{VOLT_MV}` | Voltase core (mV) | `1093.75` |
| `{VSRAM_MV}` | Voltase SRAM (mV) | `1093.75` |
| `{TAG}` | Nilai mentah `TAG=` | `v2` |
| `{_TAG}` | `_<TAG>` bila `TAG` diisi, kosong bila tidak | `_v2` |
| `{DATE}` | Tanggal build (`YYYYMMDD`) | `20261205` |

### Placeholder `45opp_name.conf` (diambil dari `45opp.conf`)
| Placeholder | Keterangan | Contoh |
|---|---|---|
| `{MODE}` | Nama mode | `45opp` |
| `{MAX_MHZ}` / `{MHZ}` | Frekuensi tertinggi (`OPP00`) | `1600` |
| `{MIN_MHZ}` | Frekuensi terendah (`OPP44`) | `390` |
| `{VOLT_UV}` | Voltase core `OPP00` (uV) | `1012500` |
| `{VSRAM_UV}` | Voltase SRAM `OPP00` (uV) | `1012500` |
| `{MIN_VOLT_UV}` | Voltase core `OPP44` (uV) | `675000` |
| `{VOLT_MV}` / `{VSRAM_MV}` | Voltase `OPP00` (mV) | `1012.5` |
| `{TAG}` / `{_TAG}` / `{DATE}` | Tag opsional & tanggal build | `_test` |

### Opsi tambahan di `*_name.conf`
- `OVERWRITE=1`: Timpa file `.zip` jika nama sama sudah ada (`0` menambah `_v2`, `_v3`, dst.).
- `SEPARATE_DTS_CONF=0`: Satu config untuk KO & DTB (`1` memisahkan DTB ke `*_dts.conf`).

---

## Dump & Unpack Sumber (`vendor_boot` & `.ko`)

### `unpack_vendor_boot.sh`
Mengekstrak `dtb`, `ramdisk.cpio`, dan men-decompile `dtb.dts` ke `source/vendor_boot/`.
- `sh unpack_vendor_boot.sh`: Memakai `source/vendor_boot/vendor_boot.img` yang ada (skip `dd`); jika belum ada, otomatis dump partisi `vendor_boot` aktif via root `dd`.
- `sh unpack_vendor_boot.sh --dd`: Paksa dump ulang (`dd`) dari `/dev/block/.../vendor_boot<slot>`, lalu unpack & decompile.
- `sh unpack_vendor_boot.sh --dd-only [out_img]`: Hanya dump `dd` tanpa unpack.
- `sh unpack_vendor_boot.sh <custom.img> [out_dir]`: Unpack & decompile file `vendor_boot.img` tertentu ke `[out_dir]`.

### `dump_ko.sh`
Menyalin `mtk_gpufreq_mt6789.ko` dari `/vendor_dlkm/lib/modules/` (fallback `/vendor/lib/modules/`) via root.
- `sh dump_ko.sh`: Skip jika `source/mtkgpu/mtk_gpufreq_mt6789.ko` sudah ada; ambil otomatis jika belum ada.
- `sh dump_ko.sh --force`: Paksa ambil ulang dari perangkat aktif.
- `sh dump_ko.sh <out_ko> [--force]`: Simpan ke path target tertentu.

*(Keduanya juga dipanggil otomatis oleh `build.sh` jika file di `source/` belum tersedia.)*

---

## Referensi Perintah & Script

| Perintah | Fungsi |
|---|---|
| `sh generate.sh` | Buka menu interaktif (`1`–`8`, `0` keluar) |
| `sh generate.sh 1opp` (atau `sh generate_1opp.sh`) | Build ZIP `1OPP` ke `out/1opp/` |
| `sh generate.sh 45opp` (atau `sh generate_45opp.sh`) | Build ZIP `45OPP` ke `out/45opp/` |
| `sh generate.sh all` | Build ZIP `1OPP` dan `45OPP` sekaligus |
| `sh generate.sh verify` | Tampilkan config aktif, penamaan, dan isi awal `source/` |
| `sh generate.sh dump` | Dump tabel OPP dari `source/` ke `45opp.conf` & `45opp_dts.conf` |
| `sh generate.sh unpack` | Jalankan `unpack_vendor_boot.sh` |
| `sh generate.sh dd-vb` | Jalankan `unpack_vendor_boot.sh --dd` |
| `sh generate.sh dump-ko` | Jalankan `dump_ko.sh` |
| `sh Making/conf/calc_oc.sh [MHZ] [UV] [VSRAM]` | Hitung nilai hex DTS & KO (default membaca `1opp.conf`) |
| `sh Making/stepsource/patch_45opp_ko.sh verify <file.ko>` | Lihat seluruh 45 entri OPP dari file `.ko` |
| `sh Making/stepsource/patch_45opp_dts.sh verify <file.dts>` | Lihat seluruh 45 entri `opp-table0` dari file `.dts` |
| `sudo sh setuptools.sh --refresh` | Sinkronkan ulang `tools/` (`8.2M`) ke `/data/drtechn/tools` |

---

## Referensi Teknis (Offset & Rumus)

- **`mtk_gpufreq_mt6789.ko`** (`aarch64` ELF):
  - Offset awal tabel: `0x0BC10` (`48144` desimal)
  - Jarak antar entri (stride): `24` byte (`0x18`), total `45` entri (`OPP00`–`OPP44`)
  - 12 byte pertama tiap entri (3 × `uint32` little-endian):
    - `freq = MHZ * 1000` (kHz)
    - `volt = VOLT_UV / 10` (satuan 10 µV)
    - `vsram = VSRAM_UV / 10` (satuan 10 µV)
- **Device Tree (`opp-table0` di `dtb.dts`)**:
  - `opp-hz = <0xHI 0xLO>;` dengan `hz = MHZ * 1000000` (64-bit big-endian)
  - `opp-microvolt = <0xHEX>;` dengan nilai = `VOLT_UV`
  - **Catatan `800000` uV**: `dtc` men-decompile `0x000c3500` (`800000`) sebagai array string `opp-microvolt = "", "\f5";`. `patch_45opp_dts.sh` sudah menangani dekode string C-escaped ini secara otomatis saat `dump` maupun `verify`.

---

## Pemecahan Masalah & Catatan

- **`Permission denied` saat menjalankan `./generate.sh`**: Partisi `/storage/emulated/0` ter-mount sebagai `noexec`. Jalankan selalu dengan `sh generate.sh`.
- **Menjalankan di luar Termux (mis. MT Manager root)**: Jalankan `sudo sh setuptools.sh --refresh` sekali agar binary siap dieksekusi dari `/data/drtechn/tools`.
- **Folder kerja `Making/generate/vendor_boot/`**: `build.sh` mempertahankan `dtb_patched.dts` dan `Making/generate/mtkgpu/mtk_gpufreq_mt6789_patched.ko` untuk inspeksi, sementara folder sementara `work_*` dan `staging_*` otomatis dihapus setelah selesai.
- **Simpan cadangan stock**: Selalu simpan backup `vendor_boot` atau profil aman sebelum mencoba frekuensi/voltase ekstrem.
