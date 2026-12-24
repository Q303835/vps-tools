#!/usr/bin/env python3
"""Keep total CPU utilization at CPU_PERCENT (default 30%) of all cores.
One worker process per core, each busy CPU_PERCENT of the time.
Recomputes core count at start, so it adapts after an instance resize+reboot.
"""
import multiprocessing as mp
import os
import time

PCT = float(os.environ.get("CPU_PERCENT", "30")) / 100.0
PERIOD = 1.0  # seconds per duty cycle


def worker():
    x = 0
    while True:
        start = time.perf_counter()
        busy_until = start + PERIOD * PCT
        while time.perf_counter() < busy_until:
            x += 1
            x = (x * 1103515245 + 12345) & 0x7FFFFFFF
        rest = PERIOD - (time.perf_counter() - start)
        if rest > 0:
            time.sleep(rest)


if __name__ == "__main__":
    cores = os.cpu_count() or 1
    print(f"cpu-keepalive: cores={cores} target_total={PCT*100:.0f}%", flush=True)
    procs = [mp.Process(target=worker, daemon=True) for _ in range(cores)]
    for p in procs:
        p.start()
    while True:
        time.sleep(3600)
