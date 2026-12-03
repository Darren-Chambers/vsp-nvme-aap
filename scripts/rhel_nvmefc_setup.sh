#!/usr/bin/env bash
# rhel_nvmefc_setup.sh - prepare a RHEL 8/9 host for NVMe/FC to Hitachi VSP One Block
#
# Safe to re-run. Changes only what is not already set, and tells you if a reboot is needed.
# Keeps dm-multipath running for any SCSI FC LUNs: with nvme_core.multipath=Y,
# NVMe namespaces are handled by native NVMe multipath and dm-multipath leaves them alone.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root."; exit 1; }
REBOOT=0
. /etc/os-release
echo "== Host: $(hostname -s)  OS: $PRETTY_NAME  kernel: $(uname -r)"

# 1. Packages
echo "== Installing nvme-cli / libnvme"
dnf -y -q install nvme-cli libnvme

# 2. Host NQN and host ID (nvme-cli normally creates these on install)
[[ -s /etc/nvme/hostnqn ]] || nvme gen-hostnqn > /etc/nvme/hostnqn
[[ -s /etc/nvme/hostid  ]] || uuidgen > /etc/nvme/hostid

# 3. Enable NVMe on the FC HBA driver
if lsmod | grep -q '^lpfc'; then
    cur=$(cat /sys/module/lpfc/parameters/lpfc_enable_fc4_type)
    echo "== Emulex lpfc: lpfc_enable_fc4_type=$cur (3 = FCP + NVMe)"
    if [[ $cur != 3 ]]; then
        echo "options lpfc lpfc_enable_fc4_type=3" > /etc/modprobe.d/lpfc-nvme.conf
        REBOOT=1
    fi
elif lsmod | grep -q '^qla2xxx'; then
    cur=$(cat /sys/module/qla2xxx/parameters/ql2xnvmeenable)
    echo "== QLogic qla2xxx: ql2xnvmeenable=$cur (1 = NVMe enabled)"
    if [[ $cur != 1 ]]; then
        echo "options qla2xxx ql2xnvmeenable=1" > /etc/modprobe.d/qla2xxx-nvme.conf
        REBOOT=1
    fi
else
    echo "!! Neither lpfc nor qla2xxx is loaded - no supported FC HBA driver found."; exit 1
fi

# 4. Native NVMe multipath
modprobe nvme-fabrics 2>/dev/null || true
mp=$(cat /sys/module/nvme_core/parameters/multipath 2>/dev/null || echo "?")
echo "== nvme_core.multipath=$mp"
if [[ $mp != Y ]]; then
    grubby --update-kernel=ALL --args="nvme_core.multipath=Y"
    REBOOT=1
fi

# 5. Round-robin I/O policy for Hitachi subsystems
#    Hitachi docs show the model as both "SVOS-RF-System" and "SVOS RF-System", so match on HITACHI*.
cat > /etc/udev/rules.d/71-nvme-iopolicy-hitachi.rules <<'EOF'
# Round-robin I/O across native NVMe paths for Hitachi VSP NVM subsystems
ACTION=="add|change", SUBSYSTEM=="nvme-subsystem", ATTR{model}=="HITACHI*", ATTR{iopolicy}="round-robin"
EOF
udevadm control --reload-rules
echo "== udev iopolicy rule written"

# 6. Reconnect NVMe/FC subsystems at boot
systemctl enable nvmefc-boot-connections.service 2>/dev/null \
    && echo "== nvmefc-boot-connections enabled" \
    || echo "-- nvmefc-boot-connections.service not present (udev autoconnect still applies)"

# 7. What the storage and SAN side need from this host
echo
echo "== Host NQN (register on the NVM subsystem):"
echo "   $(cat /etc/nvme/hostnqn)"
echo "== FC ports (zone these WWPNs to the NVMe-mode array ports):"
for h in /sys/class/fc_host/host*; do
    printf "   %-7s WWPN %s  %s  %s\n" "${h##*/}" "$(cat "$h"/port_name)" \
        "$(cat "$h"/port_state)" "$(cat "$h"/speed)"
done
echo
if (( REBOOT )); then
    echo "!! Reboot required (driver or kernel parameter changed): systemctl reboot"
else
    echo "== No reboot needed. Host is ready for NVMe/FC."
fi
