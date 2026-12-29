#!/usr/bin/env bash
set -u
cd /mnt/pixelOS
export PATH="$HOME/.local/bin:$PATH"
echo "==== rebuild start $(date) ===="
source build/envsetup.sh
breakfast dagu
GOMEMLIMIT=8GiB GOGC=100 make systemimage out/target/product/dagu/vbmeta_system.img -j8
rc=$?
echo "==== rebuild end $(date) rc=$rc ===="
exit $rc
