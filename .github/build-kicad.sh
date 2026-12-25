#!/usr/bin/env bash
# Run the serial KiCad build in its own systemd cgroup.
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
    --setenv="PATH=$PATH" --setenv="HOME=$HOME" -p MemoryAccounting=yes -p MemoryHigh="$high"M \
    -p MemoryMax="$limit"M -p MemorySwapMax=0 -p OOMPolicy=kill \
    -p KillMode=control-group python3 - "$high" "$limit" "$reserve" "$@" <<'PY'
from pathlib import Path
import hashlib
import shutil
import subprocess
import sys
import time

high, limit, reserve = map(int, sys.argv[1:4])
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

# The CLI does not initialize the library tables on a new runner.
check()
config = Path.home() / ".config/kicad/10.0"
config.mkdir(parents=True, exist_ok=True)
for table in ("fp-lib-table", "sym-lib-table"):
    if not (config / table).exists():
        shutil.copyfile(Path("/usr/share/kicad/template") / table, config / table)

# Match the silkscreen fonts used for local DRC and Gerber export.
fonts = Path.home() / ".local/share/fonts"
fonts.mkdir(parents=True, exist_ok=True)
Path("build").mkdir(exist_ok=True)
commands = [
    ["curl", "-fsSL", "--retry", "3", "--max-time", "60", "-o", "build/droid.tar.bz2",
     "https://distfiles.gentoo.org/distfiles/92/droid-113-r1.tar.bz2"],
    ["tar", "-xjf", "build/droid.tar.bz2", "-C", str(fonts), "droid/DroidSansMono.ttf"],
    ["fc-cache", str(fonts / "droid")],
    ["fc-match", "Droid Sans Mono"],
    ["fc-match", "Noto Sans Mono CJK SC"],
]
if Path.cwd().name != "fpga_candelabra":
    commands = []
targets = ["--target", *sys.argv[4:]] if sys.argv[4:] else []
commands += [
    ["cmake", "-B", "build", "-G", "Ninja"],
    ["cmake", "--build", "build", "--parallel", "1", *targets],
]
for command in commands:
    if command[0] == "tar":
        expected = "fec9b33203abbc2a5f62a44086de4998dce69649bd78c873e6fd44d1b7d1656e"
        if hashlib.sha256(Path("build/droid.tar.bz2").read_bytes()).hexdigest() != expected:
            sys.exit("Unexpected Droid font archive checksum")
    check()
    process = subprocess.Popen(command)
    while process.poll() is None:
        check()
        time.sleep(0.25)
    if process.returncode:
        for report in Path("build").glob("*_drc.*"):
            print(report.read_text())
        sys.exit(process.returncode)
PY
