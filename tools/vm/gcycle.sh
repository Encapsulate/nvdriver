#!/bin/bash
# Free the GPU on the host, then run one VFIO guest cycle with given modparams + cmd.
# Keeps host reboots out of the iteration loop. Usage: gcycle.sh '<modparams>' '<cmd>'
cd /home/archivect/Projects/nvdriver
systemctl --user stop strata-swift-iq3xxs strata-coder-iq1m maya-dsv41 applio-rvc vision-trigger ace-step-api 2>/dev/null
sudo systemctl stop xorg0.service 2>/dev/null; sleep 2
for p in $(sudo lsof /dev/nvidia0 /dev/nvidiactl /dev/nvidia-uvm 2>/dev/null | awk 'NR>1{print $2}' | sort -u); do
  sudo kill -9 "$p" 2>/dev/null
done
sleep 2
# Unbind first: rmmod with the device still bound leaks the BAR and the next guest
# fails with "Failed to mmap BAR 0: Device or resource busy".
sudo sh -c 'echo 0000:81:00.0 > /sys/bus/pci/drivers/nvidia_rs/unbind' 2>/dev/null
sleep 1
sudo rmmod nvidia_rs_drm nvidia_rs_modeset_bridge nvidia_rs_uvm_bridge nvidia_rs 2>/dev/null
echo "host modules left: $(sudo lsmod | grep -cE '^nvidia_rs')"
NV_RS_VM_RAM_MB=8192 timeout 220 python3 tools/vm/run_vfio_guest.py --bdf 0000:81:00.0 --driver rust \
  --timeout 90 --modparams "$1" --cmd "$2" 2>&1 | grep -E '"passed"|clean_unload'
