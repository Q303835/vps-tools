#!/usr/bin/env python3
"""Keep total CPU utilization fluctuating between CPU_MIN_PERCENT and
CPU_MAX_PERCENT (default 23-45%) of all cores, instead of a flat line.
One worker process per core; the main process random-walks the target
every 45-90 seconds. The floor stays above Oracle's 20% idle threshold,
so the 95th percentile stays safely over it.
Recomputes core count at start, so it adapts after an instance resize+reboot.
"""
import multiprocessing as mp
import os
import random
import time

MIN_PCT = float(os.environ.get("CPU_MIN_PERCENT", "23")) / 100.0
MAX_PCT = float(os.environ.get("CPU_MAX_PERCENT", "45")) / 100.0
PERIOD = 1.0  # seconds per duty cycle


def worker(target):
    x = 0
    while True:
        pct = target.value
        start = time.perf_counter()
        busy_until = start + PERIOD * pct
        while time.perf_counter() < busy_until:
            x += 1
            x = (x * 1103515245 + 12345) & 0x7FFFFFFF
        rest = PERIOD - (time.perf_counter() - start)
        if rest > 0:
            time.sleep(rest)


if __name__ == "__main__":
    cores = os.cpu_count() or 1
    target = mp.Value("d", (MIN_PCT + MAX_PCT) / 2)
    print(f"cpu-keepalive: cores={cores} fluctuating "
          f"{MIN_PCT*100:.0f}-{MAX_PCT*100:.0f}% of total", flush=True)
    procs = [mp.Process(target=worker, args=(target,), daemon=True)
             for _ in range(cores)]
    for p in procs:
        p.start()
    while True:
        time.sleep(random.uniform(45, 90))
        new = target.value + random.uniform(-0.06, 0.06)
        target.value = max(MIN_PCT, min(MAX_PCT, new))
        print(f"cpu target -> {target.value*100:.0f}%", flush=True)
