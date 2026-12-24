#!/usr/bin/env python3
"""Hold memory utilization fluctuating between MEM_MIN_PERCENT and
MEM_MAX_PERCENT (default 23-38%) of total RAM, instead of a flat line.
Memory is held in 1%-of-total chunks that are added/released gradually
as the target random-walks every few minutes. The floor stays above
Oracle's 20% idle threshold. Pages are touched and re-touched in
rotation to stay resident.
Reads MemTotal at start, so it adapts after an instance resize+reboot.
"""
import os
import random
import time

MIN_PCT = float(os.environ.get("MEM_MIN_PERCENT", "23"))
MAX_PCT = float(os.environ.get("MEM_MAX_PERCENT", "38"))


def mem_total_bytes():
    with open("/proc/meminfo") as f:
        for line in f:
            if line.startswith("MemTotal:"):
                return int(line.split()[1]) * 1024
    raise RuntimeError("MemTotal not found")


def make_chunk(size):
    buf = bytearray(size)
    for i in range(0, size, 4096):
        buf[i] = 1
    return buf


if __name__ == "__main__":
    total = mem_total_bytes()
    chunk_size = int(total * 0.01)  # 1% of total RAM per chunk
    print(f"mem-keepalive: total={total/2**30:.1f}GiB fluctuating "
          f"{MIN_PCT:.0f}-{MAX_PCT:.0f}%", flush=True)

    chunks = []
    desired = (MIN_PCT + MAX_PCT) / 2
    next_walk = time.time() + random.uniform(180, 360)
    touch_idx = 0
    while True:
        current = len(chunks)  # each chunk is ~1%
        if current < desired:
            chunks.append(make_chunk(chunk_size))
            print(f"mem -> {len(chunks):.0f}% (target {desired:.0f}%)", flush=True)
        elif current > desired + 1:
            chunks.pop()
            print(f"mem -> {len(chunks):.0f}% (target {desired:.0f}%)", flush=True)

        # Re-touch one chunk per loop to keep pages resident.
        if chunks:
            buf = chunks[touch_idx % len(chunks)]
            for i in range(0, len(buf), 4096):
                buf[i] = (buf[i] + 1) & 0xFF
            touch_idx += 1

        if len(chunks) < MIN_PCT:
            continue  # ramp up to the floor quickly on startup

        if time.time() >= next_walk:
            desired = max(MIN_PCT, min(MAX_PCT,
                                       desired + random.uniform(-6, 6)))
            next_walk = time.time() + random.uniform(180, 360)
            print(f"mem target -> {desired:.0f}%", flush=True)
        time.sleep(20)
