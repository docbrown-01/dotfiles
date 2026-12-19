#!/bin/sh
# Waybar: NVMe SSD temperature with a color class (normal < 50 °C <= warning < 65 °C <= critical)
for h in /sys/class/hwmon/hwmon*; do
    [ "$(cat "$h/name")" = nvme ] || continue
    t=$(( $(cat "$h/temp1_input") / 1000 ))
    if   [ "$t" -ge 65 ]; then c=critical
    elif [ "$t" -ge 50 ]; then c=warning
    else c=normal; fi
    printf '{"text":"%s","class":"%s","tooltip":"SSD temperature: %s°C"}\n' "$t" "$c" "$t"
    exit 0
done
echo '{"text":"?","tooltip":"SSD sensor not found"}'
