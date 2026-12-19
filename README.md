# Hyprland + Waybar dotfiles

My Hyprland and Waybar setup on Arch Linux. The Hyprland config uses the Lua format and is split into modules.

Also included: an AirVPN (WireGuard) toggle, Transmission that only runs behind the VPN with a two-layer kill switch, and my Tor Browser settings.

There is also a recipe for a [recovery USB stick](#recovery-usb-stick) that reinstalls Arch with your own packages and settings.

Tested with Hyprland 0.57.2 and Waybar 0.16.0.

## What's here

```
hypr/
  hyprland.lua           loads the modules below
  modules/               binds, look and feel, layout, input, window rules, autostart...
waybar/
  config.jsonc           bar layout and modules
  style.css              colors and spacing
  power_menu.xml         suspend / log out / reboot / shut down menu
  scripts/
    launch.sh            restart Waybar (Super+R)
    ssd-temp.sh          NVMe temperature with warning colors
    vpn.sh               VPN tile, shown only while the tunnel is up
bin/                     → ~/.local/bin
  vpn-toggle             VPN on/off (Super+Shift+N or click the Waybar tile)
  transmission-vpn       start Transmission behind the VPN (Super+Shift+T)
applications/
  transmission-gtk.desktop  → ~/.local/share/applications, so .torrent files and magnet links also go through the VPN
transmission/
  settings.json          → ~/.config/transmission (bound to the tunnel address)
torbrowser/
  settings.json          → ~/.config/torbrowser (torbrowser-launcher)
  user.js                → your Tor Browser profile folder (download folder)
airvpn/
  AirVPN.conf.example    WireGuard profile template, fill in your own keys
recovery-iso/            → ~/recovery-iso
  build.sh               collect your package list and settings, then build the ISO
  test-vm.sh             try the ISO in a virtual machine
  recovery-restore       restore your home folder from a restic backup in Dropbox
  profile/               my changes to Arch's standard ISO template, including install.sh
```

## Requirements

- `hyprland`, `waybar`, `kitty`, `rofi`
- Fonts: `otf-font-awesome`, `ttf-jetbrains-mono-nerd`
- Wallpaper and clipboard: `awww`, `cliphist`, `wl-clipboard`
- Screenshots: `hyprshot` (saved to `~/Pictures/Screenshots`)
- Keys and bar: `brightnessctl`, `playerctl`, `pavucontrol`, `power-profiles-daemon`, `networkmanager`, `libnotify`
- VPN, torrents and Tor: an AirVPN account, `wireguard-tools`, `transmission-gtk`, `torbrowser-launcher`

The app shortcuts in `hypr/modules/binds.lua` (Opera, Thunderbird, VSCodium, yazi, Tor Browser and others) are my choices. Change them to yours.

## Install

Back up your own config first, then copy the folders into place:

```sh
cp -r hypr waybar ~/.config/
```

## Things you'll want to change

- **Temperature:** `waybar/config.jsonc` reads the CPU temperature from `coretemp` (Intel). On AMD, change `hwmon-path-abs`.
- **Theme names:** `hypr/modules/env.lua` still has placeholder cursor and GTK theme names.

## VPN, Transmission and Tor

1. Generate a WireGuard config in AirVPN's Client Area, fill in `airvpn/AirVPN.conf.example` (or just use the generated file), and import it with the commands at the top of that file. The scripts expect the connection to be named `AirVPN`.
2. Copy `bin/*` to `~/.local/bin` and make them executable.
3. In `~/.local/bin/transmission-vpn`, set `VPN_IP` to your tunnel IPv4 address.
4. With Transmission closed, copy `transmission/settings.json` to `~/.config/transmission/` and replace:
   - `YOUR_TUNNEL_IPV4` / `YOUR_TUNNEL_IPV6` with your tunnel addresses
   - `peer-port` with the port you forwarded in AirVPN's Client Area
   - `/home/USER` with your home folder
5. Copy the `.desktop` file to `~/.local/share/applications/` (change `/home/USER` there too), then open the port in your firewall, e.g. `sudo ufw allow <port>`.

How the kill switch works: Transmission is bound to the tunnel address, so it can't reach peers without the VPN even if started another way. On top of that, `transmission-vpn` closes Transmission if the tunnel drops, and turns the VPN off when you close Transmission (unless you turned it on yourself).

While the VPN is up, all your traffic goes through it, not just Transmission.

## Recovery USB stick

`recovery-iso/` builds a bootable USB stick for a wiped or broken machine. Its installer sets up Arch with your package list and settings, then `recovery-restore` brings back your home folder from a [restic](https://restic.net) backup in Dropbox.

> **Warning: `install.sh` erases the whole disk you choose.** It asks you to type the disk name twice, but it can't tell whether you picked the right one. Test it in a virtual machine first, and have a backup you've actually restored from.
>
> **Don't share the ISO you build.** It contains your package list, settings, username and computer name.

I tested the installer in a virtual machine and boot-tested the stick on my laptop. It's written for my setup, so read `install.sh` before you rely on it.

### What it expects

- UEFI, an Intel CPU (on AMD, change `intel-ucode` in `install.sh`), and a disk of at least 100 GB
- GRUB as the boot loader and `ly` as the login screen, with both in your installed packages
- Fixed partitions, all unencrypted: 1 GB EFI, 75 GB root, 16 GB swap, and the rest for `/home`
- For `recovery-restore`: a restic backup of your home folder in Dropbox, made through `rclone`, and your own `restic-backup.timer` user unit. My backup job isn't included here. Without one, you can still use the installer and skip `recovery-restore`.

### Build it

1. Install the tools:

   ```sh
   sudo pacman -S --needed archiso base-devel git gendesk
   ```

2. From this repo, put my files on top of Arch's standard ISO template:

   ```sh
   mkdir ~/recovery-iso
   cp -r /usr/share/archiso/configs/releng ~/recovery-iso/profile
   cp -r recovery-iso/. ~/recovery-iso/
   ```

3. Edit these files in `~/recovery-iso`:
   - `profile/airootfs/root/recovery/install.sh`: set `USERNAME`, `HOSTNAME`, `TIMEZONE` and `LOCALE`. Use your current login name, or `recovery-restore` won't find your files.
   - `recovery-restore`: set `RESTIC_REPOSITORY` to your backup's location.
   - `build.sh`: check the `items` list, which is what gets copied from your home folder. The script only looks for my restic password and rclone login files, so make sure nothing else on the list holds a password. `AUR_PKGS` is the list of AUR packages to include.

4. Build it. The ISO ends up in `~/recovery-iso/out`:

   ```sh
   ~/recovery-iso/build.sh
   ```

### Test it in a virtual machine

This uses a virtual disk file and never touches your real disks.

```sh
sudo pacman -S --needed qemu-desktop edk2-ovmf
~/recovery-iso/test-vm.sh install
```

In the window, run `/root/recovery/install.sh` and choose `/dev/vda`. When it finishes, type `umount -R /mnt; poweroff`, then start the installed system:

```sh
~/recovery-iso/test-vm.sh run
```

Don't run `recovery-restore` in the virtual machine. It would connect to your real backup and turn on a second backup job that writes to it. Use `test-vm.sh delete` to remove the virtual disk when you're done.

### Use it

1. Write the ISO to a USB stick. `build.sh` prints the command and lists the USB drives it can see. This erases the stick.
2. Boot from the stick, connect to the internet, and run `/root/recovery/install.sh`.
3. Reboot without the stick, log in, and run `recovery-restore`.

You'll need your Dropbox login and restic password, and neither is on the stick. Keep them somewhere you can reach without the computer you're recovering.

Rebuild the stick every few months, or after big changes to your setup.

## Keybindings (Super = Windows key)

| Keys | Action |
|---|---|
| Super+Q | Terminal (kitty) |
| Super+Enter | Close window |
| Super+D | App launcher (rofi) |
| Super+V | Toggle floating |
| Super+Shift+V | Clipboard history |
| Super+R | Restart Waybar |
| Super+1…0 | Switch workspace |
| Super+Shift+1…0 | Move window to workspace |
| Super+S | Scratchpad |
| Print / Shift+Print / Ctrl+Print | Screenshot area / window / screen |
| Super+M | Exit Hyprland |
| Super+Shift+N | VPN on/off |
| Super+Shift+T | Transmission (behind the VPN) |
| Super+Shift+O | Tor Browser |
