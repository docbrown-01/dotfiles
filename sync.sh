#!/bin/bash
# Copy the shareable config files into this repo and scrub personal details.
# Only files listed here are copied; everything else stays private.
# Never add: ~/.config/airvpn/AirVPN.conf (keys), rclone, restic, browser profiles.
set -euo pipefail
cd "$(dirname "$0")"
TB="$HOME/.local/share/torbrowser/tbb/x86_64/tor-browser/Browser/TorBrowser/Data/Browser/profile.default"
# source | path in repo
FILES=(
  "$HOME/.config/hypr/hyprland.lua|hypr/hyprland.lua"
  "$HOME/.config/hypr/modules/autostart.lua|hypr/modules/autostart.lua"
  "$HOME/.config/hypr/modules/binds.lua|hypr/modules/binds.lua"
  "$HOME/.config/hypr/modules/env.lua|hypr/modules/env.lua"
  "$HOME/.config/hypr/modules/input.lua|hypr/modules/input.lua"
  "$HOME/.config/hypr/modules/layers.lua|hypr/modules/layers.lua"
  "$HOME/.config/hypr/modules/layout.lua|hypr/modules/layout.lua"
  "$HOME/.config/hypr/modules/look-feel.lua|hypr/modules/look-feel.lua"
  "$HOME/.config/hypr/modules/misc.lua|hypr/modules/misc.lua"
  "$HOME/.config/hypr/modules/monitors.lua|hypr/modules/monitors.lua"
  "$HOME/.config/hypr/modules/permissions.lua|hypr/modules/permissions.lua"
  "$HOME/.config/hypr/modules/window-rules.lua|hypr/modules/window-rules.lua"
  "$HOME/.config/waybar/config.jsonc|waybar/config.jsonc"
  "$HOME/.config/waybar/style.css|waybar/style.css"
  "$HOME/.config/waybar/power_menu.xml|waybar/power_menu.xml"
  "$HOME/.config/waybar/scripts/launch.sh|waybar/scripts/launch.sh"
  "$HOME/.config/waybar/scripts/ssd-temp.sh|waybar/scripts/ssd-temp.sh"
  "$HOME/.config/waybar/scripts/vpn.sh|waybar/scripts/vpn.sh"
  "$HOME/.local/bin/vpn-toggle|bin/vpn-toggle"
  "$HOME/.local/bin/transmission-vpn|bin/transmission-vpn"
  "$HOME/.local/share/applications/transmission-gtk.desktop|applications/transmission-gtk.desktop"
  "$HOME/.config/transmission/settings.json|transmission/settings.json"
  "$HOME/.config/torbrowser/settings.json|torbrowser/settings.json"
  "$TB/user.js|torbrowser/user.js"
  "$HOME/recovery-iso/build.sh|recovery-iso/build.sh"
  "$HOME/recovery-iso/recovery-restore|recovery-iso/recovery-restore"
  "$HOME/recovery-iso/test-vm.sh|recovery-iso/test-vm.sh"
  "$HOME/recovery-iso/profile/profiledef.sh|recovery-iso/profile/profiledef.sh"
  "$HOME/recovery-iso/profile/packages.x86_64|recovery-iso/profile/packages.x86_64"
  "$HOME/recovery-iso/profile/airootfs/etc/motd|recovery-iso/profile/airootfs/etc/motd"
  "$HOME/recovery-iso/profile/airootfs/root/recovery/install.sh|recovery-iso/profile/airootfs/root/recovery/install.sh"
)
DIRS=(hypr waybar bin applications transmission torbrowser airvpn recovery-iso)
rm -rf hypr waybar bin applications transmission torbrowser recovery-iso/build.sh recovery-iso/recovery-restore recovery-iso/profile
for e in "${FILES[@]}"; do
  src=${e%%|*}; dst=${e#*|}
  if [[ $dst == *.sh || $dst == bin/* || $dst == */recovery-restore ]]; then m=755; else m=644; fi
  install -D -m "$m" "$src" "$dst"
done

# Files that can't use ~ (JSON, .desktop, Firefox prefs): home path -> /home/USER
sed -i "s#$HOME#/home/USER#g" transmission/settings.json applications/transmission-gtk.desktop torbrowser/user.js
# Transmission: tunnel addresses, forwarded port and RPC password hash are tied to the VPN account
sed -i -E \
  -e 's/("bind-address-ipv4": )"[^"]*"/\1"YOUR_TUNNEL_IPV4"/' \
  -e 's/("bind-address-ipv6": )"[^"]*"/\1"YOUR_TUNNEL_IPV6"/' \
  -e 's/("peer-port": )[0-9]+/\151413/' \
  -e 's/("rpc-password": )"[^"]*"/\1""/' \
  transmission/settings.json
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' transmission/settings.json
sed -i -E 's/^VPN_IP=.*/VPN_IP=YOUR_TUNNEL_IPV4   # the Address from your AirVPN config, without \/32/' bin/transmission-vpn
sed -i -E 's/^\/\/ [A-Za-z]+'"'"'s Tor Browser/\/\/ Tor Browser/' torbrowser/user.js
# Drop the personal home page (Tor Browser falls back to its own start page)
sed -i -E '/^\/\/ Start page and Home button/d; /"browser\.startup\.(page|homepage)"/d' torbrowser/user.js

# Recovery ISO recipe: personal values -> settings to fill in
RI=recovery-iso
sed -i -E \
  -e 's/^USERNAME=.*/USERNAME=yourname          # your login name/' \
  -e 's/^HOSTNAME=.*/HOSTNAME=myhost            # your computer name/' \
  -e 's|^TIMEZONE=.*|TIMEZONE=Region/City       # e.g. Europe/London; see /usr/share/zoneinfo|' \
  -e "s/^# [A-Za-z]+ recovery installer: reinstalls Arch \+ Hyprland with .*/# Recovery installer: reinstalls Arch + Hyprland with your saved setup./" \
  "$RI/profile/airootfs/root/recovery/install.sh"
sed -i -E \
  -e 's/^iso_name=.*/iso_name="my-recovery"/' \
  -e 's/^iso_label=.*/iso_label="MY_RECOVERY"/' \
  -e 's/^iso_publisher=.*/iso_publisher="me"/' \
  -e 's/^iso_application=.*/iso_application="Personal recovery installer"/' \
  "$RI/profile/profiledef.sh"
sed -i -E 's/[A-Z]+ RECOVERY$/MY RECOVERY/; s/^(  )=+$/\1===========/' "$RI/profile/airootfs/etc/motd"
sed -i -E "s/^# Rebuild the [A-Za-z]+ recovery ISO/# Rebuild the recovery ISO/; s/^# Run as [a-z]+ \(not root\)/# Run as your normal user (not root)/" "$RI/build.sh"
sed -i -E \
  -e "s#^\# Restore /home/[a-z]+ from#\# Restore your home folder from#" \
  -e "s/^\# Run as [a-z]+ \(not root\)/\# Run as your normal user (not root)/" \
  -e 's#dropbox:Backups/[A-Za-z0-9_-]+#dropbox:Backups/restic#' \
  "$RI/recovery-restore"

# Everything else: home path -> ~, account/location details -> generic
grep -rlZ . hypr waybar bin recovery-iso | xargs -0 sed -i \
  -e "s#$HOME#~#g" \
  -e 's#github\.com/docbrown-01#github.com#g' \
  -e 's#GitHub (docbrown-01)#GitHub#g' \
  -e 's#connected ([A-Za-z ]*)#connected#g; s#Connected ([A-Za-z ]*)\.#Connected.#g' \
  -e 's#"timezone": "[A-Za-z_]*/[A-Za-z_]*"#"timezone": "Region/City"#g'

# Safety check 1: personal names, host, email addresses
HOST=$(cat /etc/hostname 2>/dev/null || true)
# Extra private words (surname, city...), one regex per line, kept outside this public repo
WORDS="$HOME/.config/dotfiles-sync/private-words"
[ -s "$WORDS" ] || { echo "sync.sh: $WORDS is missing, can't check for private words" >&2; exit 1; }
PATTERN="$USER|docbrown|@[a-z0-9.-]+\\.(com|net|org)|$(grep -v '^$' "$WORDS" | paste -sd'|')"
[ -n "$HOST" ] && PATTERN="$PATTERN|$HOST"
if grep -rniE "$PATTERN" "${DIRS[@]}" README.md 2>/dev/null; then
  echo "sync.sh: personal details found above, not safe to publish" >&2; exit 1
fi
# Safety check 2: VPN keys, addresses, endpoint, port and Tor home page (values are never printed)
SECRETS=$(mktemp); trap 'rm -f "$SECRETS"' EXIT
if [ -r "$HOME/.config/airvpn/AirVPN.conf" ]; then
  sed -nE 's/^ *(PrivateKey|PublicKey|PresharedKey|Endpoint) *= *([^ ]+).*/\2/p; s/^ *Address *= *//p' \
    "$HOME/.config/airvpn/AirVPN.conf" | tr ',' '\n' | sed -E 's#/[0-9]+$##; s/:[0-9]+$//; s/^ +//' | grep . >> "$SECRETS" || true
  # the IPv6 prefix of the tunnel address (first four groups) is tied to the account too
  sed -nE 's/^ *Address *= *.*,([0-9a-f]+:[0-9a-f]+:[0-9a-f]+:[0-9a-f]+):.*/\1/p' "$HOME/.config/airvpn/AirVPN.conf" >> "$SECRETS"
fi
python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["peer-port"])' "$HOME/.config/transmission/settings.json" >> "$SECRETS"
# your real Tor Browser home page, if set
sed -nE 's/.*"browser\.startup\.homepage", *"([^"]+)".*/\1/p' "$TB/user.js" 2>/dev/null | sed -E 's#^https?://##; s#^www\.##; s#/.*##' >> "$SECRETS" || true
if grep -rlF -f "$SECRETS" "${DIRS[@]}" README.md 2>/dev/null; then
  echo "sync.sh: a private value (VPN key, address, port or home page) is in the file(s) above, not safe to publish" >&2; exit 1
fi
echo "sync.sh: copied ${#FILES[@]} files, both safety checks passed"
