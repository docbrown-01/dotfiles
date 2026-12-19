#!/bin/bash
# Recovery installer: reinstalls Arch + Hyprland with your saved setup.
# Run as root from the live ISO. It ERASES the disk you choose.
set -euo pipefail

R=/root/recovery
USERNAME=yourname          # your login name
HOSTNAME=myhost            # your computer name
TIMEZONE=Region/City       # e.g. Europe/London; see /usr/share/zoneinfo
LOCALE=en_US.UTF-8
MIN_DISK_GB=100

say()  { printf '\n\e[1;36m==> %s\e[0m\n' "$*"; }
warn() { printf '\e[1;33m%s\e[0m\n' "$*"; }
die()  { printf '\e[1;31mERROR: %s\e[0m\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "Run this as root (the live ISO logs you in as root)."
[ -d /sys/firmware/efi ] || die "Not booted in UEFI mode. Turn off legacy/CSM boot in the BIOS."

# --- Internet -------------------------------------------------------------
say "Checking internet"
until ping -c1 -W3 archlinux.org >/dev/null 2>&1; do
    warn "No internet. In another console (Alt+F2) connect with:"
    warn "  iwctl station wlan0 connect \"Network Name\""
    read -rp "Press Enter to try again (Ctrl+C to quit)... " _
done
timedatectl set-ntp true

# --- Pick the disk --------------------------------------------------------
say "Disks on this machine"
lsblk -dpo NAME,SIZE,TRAN,MODEL | grep -vE '^/dev/(loop|sr|zram)'
warn "The USB stick you booted from is also listed. Do NOT pick it."
read -rp "Disk to ERASE and install to (for example /dev/nvme0n1): " DISK
[ -b "$DISK" ] || die "$DISK is not a disk."
[ "$(lsblk -dno TYPE "$DISK")" = disk ] || die "$DISK is a partition. Give the whole disk."
size_gb=$(( $(blockdev --getsize64 "$DISK") / 1000000000 ))
[ "$size_gb" -ge "$MIN_DISK_GB" ] || die "$DISK is only ${size_gb} GB; need at least ${MIN_DISK_GB} GB."
if findmnt -rno SOURCE | grep -q "^$DISK"; then die "$DISK is in use (is it the USB stick?)."; fi

echo; lsblk -po NAME,SIZE,FSTYPE,LABEL "$DISK"; echo
warn "EVERYTHING on $DISK (${size_gb} GB) will be erased."
read -rp "Type the disk name again to confirm: " confirm
[ "$confirm" = "$DISK" ] || die "Not confirmed. Nothing was changed."

# --- Password -------------------------------------------------------------
say "Password for $USERNAME (also used for sudo)"
while :; do
    read -rsp "Password: " PW1; echo
    read -rsp "Again:    " PW2; echo
    [ -n "$PW1" ] && [ "$PW1" = "$PW2" ] && break
    warn "Empty or didn't match. Try again."
done

# --- Partition (same layout as the original: 1G EFI, 75G root, 16G swap, rest /home)
say "Partitioning $DISK"
part() { case "$DISK" in *[0-9]) echo "${DISK}p$1" ;; *) echo "${DISK}$1" ;; esac; }
swapoff -a 2>/dev/null || true
wipefs -af "$DISK"
sgdisk --zap-all "$DISK"
sgdisk -n1:0:+1G  -t1:ef00 -c1:EFI \
       -n2:0:+75G -t2:8300 -c2:root \
       -n3:0:+16G -t3:8200 -c3:swap \
       -n4:0:0    -t4:8300 -c4:home "$DISK"
partprobe "$DISK"; udevadm settle; sleep 2

mkfs.fat -F32 -n EFI "$(part 1)"
mkfs.ext4 -F -L root "$(part 2)"
mkswap -L swap "$(part 3)"
mkfs.ext4 -F -L home "$(part 4)"

mount "$(part 2)" /mnt
mount --mkdir "$(part 1)" /mnt/boot
mount --mkdir "$(part 4)" /mnt/home
swapon "$(part 3)"

# --- Packages -------------------------------------------------------------
say "Picking fast mirrors"
reflector --protocol https --latest 20 --number 10 --sort rate --save /etc/pacman.d/mirrorlist || warn "reflector failed; using default mirrors"
pacman -Sy --noconfirm archlinux-keyring

say "Installing packages (this takes a while)"
mapfile -t wanted < <(grep -vE '^\s*(#|$)' "$R/pkglist-repo.txt")
wanted+=(base linux linux-firmware intel-ucode grub efibootmgr sudo)
available=$(pacman -Slq | sort -u)
pkgs=(); missing=()
for p in $(printf '%s\n' "${wanted[@]}" | sort -u); do
    if grep -qxF "$p" <<<"$available" || pacman -Sgq "$p" >/dev/null 2>&1; then pkgs+=("$p"); else missing+=("$p"); fi
done
[ ${#missing[@]} -eq 0 ] || warn "Skipping packages no longer in the repos: ${missing[*]}"
pacstrap -K /mnt "${pkgs[@]}"
genfstab -U /mnt >> /mnt/etc/fstab

# --- System config files from the backup ---------------------------------
say "Restoring system settings"
cp -a "$R/etc/." /mnt/etc/
cp /etc/pacman.d/mirrorlist /mnt/etc/pacman.d/mirrorlist
for f in "$R"/usr-local-bin/*; do
    if [ -f "$f" ]; then install -Dm755 "$f" "/mnt/usr/local/bin/$(basename "$f")"; fi
done
# Hibernation: the saved GRUB settings name the OLD swap partition. Point them at the new one.
SWAP_UUID=$(blkid -s UUID -o value "$(part 3)")
[ -n "$SWAP_UUID" ] || die "Could not read the new swap partition's UUID."
sed -i "s/resume=UUID=[0-9A-Fa-f-]*/resume=UUID=$SWAP_UUID/" /mnt/etc/default/grub
# Login screen: Hyprland also ships a "uwsm-managed" session that closes at once without uwsm,
# and ly may preselect it. Remove it, and keep pacman from putting it back on updates.
if [ ! -x /mnt/usr/bin/uwsm ]; then
    rm -f /mnt/usr/share/wayland-sessions/hyprland-uwsm.desktop
    if ! grep -q '^NoExtract.*hyprland-uwsm' /mnt/etc/pacman.conf; then
        sed -i '0,/^\[options\]/s||[options]\nNoExtract = usr/share/wayland-sessions/hyprland-uwsm.desktop|' /mnt/etc/pacman.conf
    fi
fi
mkdir -p /mnt/root/aur
cp "$R"/aur/*.pkg.tar.zst /mnt/root/aur/ 2>/dev/null || warn "No prebuilt AUR packages found on the ISO."

arch-chroot /mnt /bin/bash -e <<CHROOT
ln -sf /usr/share/zoneinfo/$TIMEZONE /etc/localtime
hwclock --systohc
grep -q '^$LOCALE' /etc/locale.gen || echo '$LOCALE UTF-8' >> /etc/locale.gen
locale-gen
echo 'LANG=$LOCALE' > /etc/locale.conf
[ -f /etc/vconsole.conf ] || echo 'KEYMAP=us' > /etc/vconsole.conf
echo '$HOSTNAME' > /etc/hostname

useradd -m -G wheel,users -s /bin/bash $USERNAME
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
passwd -l root

if ls /root/aur/*.pkg.tar.zst >/dev/null 2>&1; then
    pacman -U --noconfirm --needed /root/aur/*.pkg.tar.zst
fi
rm -rf /root/aur

mkinitcpio -P
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB
grub-mkconfig -o /boot/grub/grub.cfg

if [ -f /etc/ufw/ufw.conf ]; then sed -i 's/^ENABLED=.*/ENABLED=yes/' /etc/ufw/ufw.conf; fi
for u in NetworkManager.service bluetooth.service power-profiles-daemon.service ufw.service \
         systemd-timesyncd.service fstrim.timer reflector.timer paccache.timer upower.service \
         battery-charge-limit.service power-profile-auto.service; do
    systemctl list-unit-files "\$u" >/dev/null 2>&1 && systemctl enable "\$u" || true
done
systemctl disable getty@tty2.service 2>/dev/null || true
systemctl enable ly@tty2.service 2>/dev/null || systemctl enable ly.service 2>/dev/null || true
CHROOT

printf '%s:%s\n' "$USERNAME" "$PW1" | arch-chroot /mnt chpasswd
unset PW1 PW2

# --- Dotfiles ----------------------------------------------------------------
say "Restoring your configs (Hyprland, Waybar, kitty, rofi, backup scripts...)"
tar -xzf "$R/dotfiles.tar.gz" -C "/mnt/home/$USERNAME"
arch-chroot /mnt chown -R "$USERNAME:$USERNAME" "/home/$USERNAME"
install -Dm755 "$R/recovery-restore" /mnt/usr/local/bin/recovery-restore

say "Done!"
cat <<EOF

  Next steps:
    1. Remove the USB stick and reboot:   umount -R /mnt && reboot
    2. Log in as $USERNAME at the ly login screen.
    3. Open kitty (Super+Q) and run:      recovery-restore
       It links Dropbox, asks for your backup password, and restores your home folder.
    4. Install the rest of your AUR apps:  yay -S --needed - < ~/.local/share/system-backup/pkglist-aur.txt

EOF
