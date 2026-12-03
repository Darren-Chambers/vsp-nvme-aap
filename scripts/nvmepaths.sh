#!/usr/bin/env bash
# nvmepaths.sh - native NVMe multipath view, one block per namespace (like multipath -ll)
for ns in $(ls /sys/block | grep -E '^nvme[0-9]+n[0-9]+$'); do
  sub=$(basename "$(readlink -f /sys/block/$ns/device)")
  printf "%s  %s  %s\n" "$ns" "$(lsblk -dno SIZE /dev/$ns)" "$(cat /sys/block/$ns/device/model 2>/dev/null)"
  for ctrl in $(ls /sys/class/nvme-subsystem/$sub 2>/dev/null | grep -E '^nvme[0-9]+$'); do
    printf "   %-6s %-12s %-6s %s\n" "$ctrl" \
      "$(nvme list-subsys /dev/$ns | awk -v c="$ctrl" '$2==c {print $NF}')" \
      "$(cat /sys/class/nvme/$ctrl/state)" \
      "$(sed 's/,host_traddr=/  via /' /sys/class/nvme/$ctrl/address)"
  done
done
