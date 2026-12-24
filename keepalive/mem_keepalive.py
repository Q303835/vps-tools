#!/usr/bin/env python3
"""Hold MEM_PERCENT (default 30%) of total RAM resident.
Reads MemTotal at start, so it adapts after an instance resize+reboot.
Pages are touched on allocation and re-touched in rotation to stay resident.
"""
import os
import time

PCT = float(os.environ.get("MEM_PERCENT", "30")) / 100.0


def mem_total_bytes():
    with open("/proc/meminfo") as f:
        for line in f:
            if line.startswith("MemTotal:"):
                return int(line.split()[1]) * 1024
    raise RuntimeError("MemTotal not found")


if __name__ == "__main__":
    total = mem_total_bytes()
    target = int(total * PCT)
    print(f"mem-keepalive: total={total/2**30:.1f}GiB target={target/2**30:.2f}GiB ({PCT*100:.0f}%)", flush=True)
    buf = bytearray(target)
    for i in range(0, target, 4096):
        buf[i] = 1
    print("allocated and touched", flush=True)
    chunk = max(4096, target // 16)
    offset = 0
    while True:
        end = min(offset + chunk, target)
        for i in range(offset, end, 4096):
            buf[i] = (buf[i] + 1) & 0xFF
        offset = 0 if end >= target else end
        time.sleep(5)
