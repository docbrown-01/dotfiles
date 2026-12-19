#!/bin/bash
# Rebuild the recovery ISO with current package lists, configs and AUR packages.
# Run as your normal user (not root); it asks for sudo only for the final ISO build.
# Usage: ~/recovery-iso/build.sh
set -euo pipefail

D="$HOME/recovery-iso"
P="$D/profile"
R="$P/airootfs/root/recovery"
AUR_PKGS=(yay-bin dropbox opera)   # prebuilt so a fresh install can reach Dropbox right away

say() { printf '\n\e[1;36m==> %s\e[0m\n' "$*"; }
[ "$(id -u)" -ne 0 ] || { echo "Run as your normal user, not root."; exit 1; }

say "Package lists"
mkdir -p "$R/etc" "$R/aur"
pacman -Qqen > "$R/pkglist-repo.txt"
pacman -Qqem > "$R/pkglist-aur.txt"
wc -l "$R"/pkglist-*.txt

say "System config files"
rm -rf "$R/etc" "$R/usr-local-bin"; mkdir -p "$R/etc" "$R/usr-local-bin"
for f in pacman.conf makepkg.conf mkinitcpio.conf default/grub xdg/reflector/reflector.conf locale.gen \
         UPower/UPower.conf systemd/system/battery-charge-limit.service \
         systemd/system/power-profile-auto.service udev/rules.d/99-power-profile-auto.rules; do
    if [ -r "/etc/$f" ]; then install -Dm644 "/etc/$f" "$R/etc/$f"; else echo "  Note: /etc/$f not found, skipped."; fi
done
# Own scripts that live outside $HOME
for f in power-profile-auto; do
    if [ -r "/usr/local/bin/$f" ]; then install -m755 "/usr/local/bin/$f" "$R/usr-local-bin/$f"; fi
done

say "Dotfiles (no passwords or login tokens)"
cd "$HOME"
items=(.bashrc .bash_profile .config/hypr .config/waybar .config/kitty .config/rofi .config/autostart
       .config/gtk-3.0 .config/gtk-4.0 .config/mimeapps.list .config/user-dirs.dirs .config/user-dirs.locale
       .config/pavucontrol.ini .config/yay .config/systemd .config/restic/env .config/restic/excludes
       .local/bin/restic-backup .local/bin/restic-check .local/share/system-backup)
existing=(); for i in "${items[@]}"; do [ -e "$i" ] && existing+=("$i"); done
tar -czf "$R/dotfiles.tar.gz" --exclude='.config/restic/password' --exclude='.config/rclone' "${existing[@]}"
if tar -tzf "$R/dotfiles.tar.gz" | grep -qE 'restic/password|rclone\.conf'; then
    echo "Secret found in dotfiles tarball. Aborting."; rm -f "$R/dotfiles.tar.gz"; exit 1
fi
install -m755 "$D/recovery-restore" "$R/recovery-restore"

say "Prebuilding AUR packages: ${AUR_PKGS[*]}"
rm -f "$R"/aur/*.pkg.tar.zst
for pkg in "${AUR_PKGS[@]}"; do
    dir="$D/aur-build/$pkg"
    fetched=no
    for try in 1 2 3; do
        if [ -d "$dir/.git" ]; then git -C "$dir" pull -q && fetched=yes; else git clone -q "https://aur.archlinux.org/$pkg.git" "$dir" && fetched=yes; fi
        [ $fetched = yes ] && break
        echo "  AUR unreachable (try $try/3), waiting 10s..."; sleep 10
    done
    if [ $fetched = no ]; then
        ls "$dir"/*.pkg.tar.zst >/dev/null 2>&1 || { echo "Can't reach the AUR and no earlier build of $pkg. Try again later."; exit 1; }
        echo "  Using the earlier build of $pkg."
    else
        ( cd "$dir"
          keys=$(bash -c 'source PKGBUILD >/dev/null 2>&1; echo "${validpgpkeys[@]}"')
          [ -n "$keys" ] && gpg --recv-keys $keys >/dev/null 2>&1 || true
          rc=0; makepkg --noconfirm -d >/dev/null 2> >(grep -v -e 'already been built' -e 'use -f to overwrite' >&2) || rc=$?
          [ $rc -eq 0 ] || [ $rc -eq 13 ] || exit $rc )   # 13 = already built, up to date
    fi
    newest=$(ls -t "$dir"/"$pkg"-[0-9]*.pkg.tar.zst | head -1)
    cp "$newest" "$R/aur/"
    find "$R/aur" -name "$pkg-debug-*" -delete
done
ls -lh "$R/aur"

[ "${1:-}" = "--prep-only" ] && { say "Prep done (skipped ISO build)"; exit 0; }

say "Building ISO (needs sudo)"
sudo rm -rf "$D/work"
sudo mkarchiso -v -w "$D/work" -o "$D/out" "$P"
sudo rm -rf "$D/work"
sudo chown -R "$USER:" "$D/out"
# keep only the newest ISO
ls -t "$D"/out/*.iso | tail -n +2 | xargs -r rm -f --
ls -lh "$D/out"
echo
iso=$(ls -t "$D"/out/*.iso | head -1)
echo "USB drives plugged in now:"
lsblk -dpno NAME,SIZE,TRAN,MODEL | awk '$3=="usb"' | sed 's/^/  /'
echo "Write the ISO by replacing DEVICE below with the USB drive's name from that list (e.g. /dev/sda):"
echo "  sudo dd if=$iso of=DEVICE bs=4M status=progress oflag=sync"
