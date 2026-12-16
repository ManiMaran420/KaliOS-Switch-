#!/usr/bin/env bash
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"
for script in scripts/*.sh tests/*.sh files/kalios-firstboot files/initramfs-init; do bash -n "$script"; done
python3 -B tests/test_bsp.py
python3 -B tests/test_upstream.py
python3 -B tests/test_compat.py
python3 -B tests/test_assemble.py
python3 -B - <<'PY'
from configparser import ConfigParser
p=ConfigParser(interpolation=None)
assert p.read('config/hekate-kalios.ini')
s=p['KaliOS (Mariko)']
assert s['l4t']=='1'
assert s['boot_prefixes']=='/switchroot/kalios/'
assert s['id']=='SWR-KALI'
assert s['rootfstype']=='ext4'
assert s['emmc']=='0'
print('Hekate ini contract validated')
PY
echo 'All source checks passed. No device boot or full rootfs build tested.'
