#!/usr/bin/env bash
# Run the serial KiCad release build in its own systemd cgroup.
set -euo pipefail

available=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo)
reserve=$((available / 4 + 1024))
limit=$((available - reserve))
if (( limit < 4608 )); then
    echo "Insufficient available memory for KiCad ($available MiB)" >&2
    exit 1
fi
if (( limit > 8192 )); then limit=8192; fi
high=$((limit * 4 / 5))
echo "KiCad memory budget: high=$high MiB, max=$limit MiB, reserve=$reserve MiB"

sudo systemd-run --wait --pipe --collect --same-dir --uid="$(id -u)" \
    --setenv="HOME=$HOME" -p MemoryAccounting=yes -p MemoryHigh="$high"M \
    -p MemoryMax="$limit"M -p MemorySwapMax=0 -p OOMPolicy=kill \
    -p KillMode=control-group python3 - "$high" "$limit" "$reserve" <<'PY'
from pathlib import Path
import subprocess
import sys
import time

high, limit, reserve = map(int, sys.argv[1:])
group = Path("/sys/fs/cgroup") / Path("/proc/self/cgroup").read_text().split("::")[1].strip().lstrip("/")
for name, mib in [("memory.high", high), ("memory.max", limit)]:
    if int((group / name).read_text()) != mib * 1024**2:
        sys.exit(f"Could not verify {name}")

def check():
    used = int((group / "memory.current").read_text()) // 1024**2
    free = int(Path("/proc/meminfo").read_text().split("MemAvailable:")[1].split()[0]) // 1024
    pressure = float(Path("/proc/pressure/memory").read_text().split("full avg10=")[1].split()[0])
    if used >= limit - 128 or free < reserve // 2 or pressure > 5:
        # Exiting the service terminates its entire process group.
        sys.exit(f"Memory guard stopped KiCad: used={used} MiB, available={free} MiB, full PSI={pressure}")

for command in [["cmake", "-B", "build", "-G", "Ninja"], ["cmake", "--build", "build", "--parallel", "1"]]:
    check()
    process = subprocess.Popen(command)
    while process.poll() is None:
        check()
        time.sleep(0.25)
    if process.returncode:
        sys.exit(process.returncode)
PY
