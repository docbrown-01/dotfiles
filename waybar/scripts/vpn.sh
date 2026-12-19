#!/bin/bash
# Waybar: show a VPN tile only while the AirVPN tunnel is up.
if ip -4 -br addr show dev AirVPN 2>/dev/null | grep -q .; then
    printf '{"text":"%s AirVPN","class":"connected","tooltip":"AirVPN connected\\nTransmission traffic is protected"}\n' "$(printf '\U000f0582')"
else
    echo '{"text":"","class":"disconnected"}'
fi
