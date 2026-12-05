### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers

properties() { '
kernel.string=GPU OPTIMIZED BY DRTECH (LITE FLASHER)
do.devicecheck=0
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
'; } 

block=boot
is_slot_device=1
ramdisk_compression=auto
patch_vbmeta_flag=auto

. tools/ak3-core.sh

ui_print " "
ui_print "-> Memulai proses instalasi..."

########## FLASH VENDOR_DLKM START ##########
ui_print "-> Memproses partisi vendor_dlkm..."

extract_erofs() {
    local img_file=$1
    local out_dir=$2
    "${bin}"/extract.erofs -i "$img_file" -x -T8 -o "$out_dir" &> /dev/null
    return $?
}

mkfs_erofs() {
    local work_dir=$1
    local out_file=$2
    local partition_name=$(basename "$work_dir")

    "${bin}"/mkfs.erofs \
        --mount-point /"${partition_name}" \
        --fs-config-file "${work_dir}"/../config/"${partition_name}"_fs_config \
        --file-contexts  "${work_dir}"/../config/"${partition_name}"_file_contexts \
        "$out_file" "$work_dir" &> /dev/null
}

# Dump vendor_dlkm bawaan dari HP
dd if=/dev/block/mapper/vendor_dlkm"${slot}" of="${home}"/vendor_dlkm.img 2>/dev/null

extract_vendor_dlkm_dir=${home}/_extract_vendor_dlkm
mkdir -p "$extract_vendor_dlkm_dir"

# Cek apakah formatnya ext4 atau EROFS, lalu suntikkan modul
if mount "${home}"/vendor_dlkm.img "$extract_vendor_dlkm_dir" -o ro -t ext4 2>/dev/null; then
    ui_print "   - Format ext4 terdeteksi."
    umount "$extract_vendor_dlkm_dir"

    # Resize dan Mount
    "${bin}"/e2fsck -f -y "${home}"/vendor_dlkm.img >/dev/null
    vendor_dlkm_current_size_mb=$(du -bm "${home}"/vendor_dlkm.img | awk '{print $1}')
    vendor_dlkm_target_size_mb=$((vendor_dlkm_current_size_mb + 10))
    "${bin}"/resize2fs "${home}"/vendor_dlkm.img "${vendor_dlkm_target_size_mb}M" >/dev/null
    "${bin}"/e2fsck -f -y "${home}"/vendor_dlkm.img >/dev/null

    mount "${home}"/vendor_dlkm.img "$extract_vendor_dlkm_dir" -o rw -t ext4
    cp "${home}"/_vendor_dlkm_modules/* "${extract_vendor_dlkm_dir}"/lib/modules/
    
    set_perm 0 0 0644 "${extract_vendor_dlkm_dir}"/lib/modules/*
    chcon u:object_r:vendor_file:s0 "${extract_vendor_dlkm_dir}"/lib/modules/* 2>/dev/null || true
    umount "$extract_vendor_dlkm_dir"
else
    ui_print "   - Format EROFS terdeteksi."
    rm -rf "$extract_vendor_dlkm_dir"
    mkdir -p "$extract_vendor_dlkm_dir"

    extract_erofs "${home}"/vendor_dlkm.img "$extract_vendor_dlkm_dir"
    
    cp "${home}"/_vendor_dlkm_modules/* "${extract_vendor_dlkm_dir}"/vendor_dlkm/lib/modules/
    
    set_perm 0 0 0644 "${extract_vendor_dlkm_dir}"/vendor_dlkm/lib/modules/*
    chcon u:object_r:vendor_file:s0 "${extract_vendor_dlkm_dir}"/vendor_dlkm/lib/modules/* 2>/dev/null || true

    rm -f "${home}"/vendor_dlkm.img
    ui_print "   - Repacking EROFS..."
    mkfs_erofs "${extract_vendor_dlkm_dir}/vendor_dlkm" "${home}"/vendor_dlkm.img
fi

# Flash kembali vendor_dlkm ke sistem
ui_print "-> Flashing vendor_dlkm..."
flash_generic vendor_dlkm
########## FLASH VENDOR_DLKM END ##########

########## FLASH VENDOR_BOOT START ##########
ui_print "-> Flashing vendor_boot..."
if [ -f "${home}/vendor_boot.img" ]; then
    flash_generic vendor_boot
else
    ui_print "! vendor_boot.img tidak ditemukan di dalam ZIP!"
fi
########## FLASH VENDOR_BOOT END ##########

ui_print " "
ui_print "-> Pemasangan selesai! Pastikan VBMETA sudah di-disable."
