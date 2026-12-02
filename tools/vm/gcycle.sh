#!/bin/bash
# One VFIO guest cycle with no host reboot.
#
# The host must not have nvidia_rs loaded: rmmod with the device bound leaks the BAR and
# the next guest dies with "Failed to mmap BAR 0: Device or resource busy". This hands the
# device to vfio-pci for the run and gives it back to whatever driver held it afterwards.
#
# Usage: gcycle.sh '<modparams>' '<cmd>'   (run as the invoking user; sudo is used inside)
set -u
cd "$(dirname "$0")/../.." || exit 1
BDF=0000:81:00.0
PREV=$(readlink "/sys/bus/pci/devices/$BDF/driver" 2>/dev/null | xargs -r basename)
PREV=${PREV:-none}

restore() {
  if [ "$PREV" != "none" ] && [ "$PREV" != "vfio-pci" ]; then
    sudo sh -c "echo $BDF > /sys/bus/pci/drivers/$PREV/bind" 2>/dev/null
  fi
}
trap restore EXIT

systemctl --user stop strata-swift-iq3xxs strata-coder-iq1m maya-dsv41 \
  applio-rvc vision-trigger ace-step-api 2>/dev/null
sudo systemctl stop xorg0.service 2>/dev/null
sleep 2
for p in $(sudo lsof /dev/nvidia0 /dev/nvidiactl /dev/nvidia-uvm 2>/dev/null | awk 'NR>1{print $2}' | sort -u); do
  sudo kill -9 "$p" 2>/dev/null
done
sleep 2

case "$PREV" in
  nvidia_rs) # Unbind only: rmmod with the device bound leaks the BAR and the next guest
             # fails to mmap it. Keeping the module loaded leaves the device enabled.
             sudo sh -c "echo $BDF > /sys/bus/pci/drivers/nvidia_rs/unbind" 2>/dev/null; sleep 1 ;;
  nvidia)    sudo sh -c "echo $BDF > /sys/bus/pci/drivers/nvidia/unbind" 2>/dev/null ;;
esac
sudo modprobe vfio-pci 2>/dev/null
# A freshly bound device has its BARs disabled; QEMU reads them during setup.
echo 1 | sudo tee "/sys/bus/pci/devices/$BDF/enable" >/dev/null 2>&1

NV_RS_VM_RAM_MB=${NV_RS_VM_RAM_MB:-8192} timeout "${GCYCLE_TIMEOUT:-240}" \
  python3 tools/vm/run_vfio_guest.py --bdf "$BDF" --driver rust \
  --timeout "${GUEST_TIMEOUT:-120}" --modparams "$1" --cmd "$2" 2>&1 | grep -E '"passed"|clean_unload'
