#!/bin/bash
# Try the recovery ISO in a virtual machine. Runs as a normal user, never with sudo.
# The VM only gets the files in ~/recovery-iso/vm-test: no real disk or USB stick is attached.
#   test-vm.sh install   boot the newest ISO with a blank virtual disk
#   test-vm.sh run       boot the installed virtual disk, without the ISO
#   test-vm.sh delete    remove the virtual disk
set -euo pipefail

D="$HOME/recovery-iso"
V="$D/vm-test"
DISK="$V/disk.qcow2"
VARS="$V/OVMF_VARS.fd"
CODE=/usr/share/edk2/x64/OVMF_CODE.4m.fd
VARS_SRC=/usr/share/edk2/x64/OVMF_VARS.4m.fd

[ "$(id -u)" -ne 0 ] || { echo "Run as your normal user, not root."; exit 1; }

boot() {
    exec qemu-system-x86_64 \
        -name "Recovery test" -machine q35,accel=kvm -cpu host -smp 8 -m 6G \
        -drive "if=pflash,format=raw,readonly=on,file=$CODE" \
        -drive "if=pflash,format=raw,file=$VARS" \
        -drive "if=none,id=hd,format=qcow2,file=$DISK,discard=unmap" \
        -device virtio-blk-pci,drive=hd,bootindex=2 \
        -nic user,model=virtio-net-pci \
        -device virtio-vga-gl -display gtk,gl=on \
        -device qemu-xhci -device usb-tablet "$@"
}

case "${1:-}" in
install)
    iso=$(ls -t "$D"/out/*.iso | head -1)
    if [ -e "$DISK" ]; then echo "A test disk already exists. Run: $0 delete"; exit 1; fi
    mkdir -p "$V"
    qemu-img create -q -f qcow2 "$DISK" 120G      # grows as needed, starts almost empty
    cp "$VARS_SRC" "$VARS"
    echo "Booting $iso"
    boot -drive "if=none,id=cd,media=cdrom,readonly=on,format=raw,file=$iso" \
         -device ide-cd,drive=cd,bootindex=1
    ;;
run)
    [ -e "$DISK" ] || { echo "No test disk yet. Run: $0 install"; exit 1; }
    boot
    ;;
delete)
    rm -f -- "$DISK" "$VARS"
    if [ -d "$V" ]; then rmdir -- "$V"; fi
    echo "Virtual machine removed."
    ;;
*)
    sed -n '2,6s/^# \{0,1\}//p' "$0"; exit 1
    ;;
esac
