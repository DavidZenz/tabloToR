"""Compare installed builds on one trusted, read-only scenario and TABLO file."""
import argparse
import csv
import hashlib
import fcntl
import itertools
import os
from pathlib import Path
import random
import statistics
import subprocess
import time

CHILD = Path(__file__).with_name("compare_builds.R")


def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def identity(lib):
    pkg = lib / "GEModelR"
    files = ("DESCRIPTION", "R/GEModelR.rdb", "R/GEModelR.rdx", "libs/GEModelR.so")
    return hashlib.sha256("".join(digest(pkg / f) for f in files).encode()).hexdigest()


def topology(cpu):
    root = Path("/sys/devices/system/cpu/cpu%d" % cpu)
    if cpu not in os.sched_getaffinity(0) or not root.exists():
        raise ValueError("CPU unavailable")
    cores = set()
    for part in (root / "topology/thread_siblings_list").read_text().strip().split(","):
        span = list(map(int, part.split("-")))
        cores.update(range(span[0], span[-1] + 1))
    return sorted(cores)


def state(cores):
    ticks = {}
    for line in Path("/proc/stat").read_text().splitlines():
        k, *v = line.split()
        if k.startswith("cpu") and k[3:].isdigit() and int(k[3:]) in cores:
            t = list(map(int, v[:8]))
            ticks[int(k[3:])] = (sum(t), t[3] + t[4])
    swap = sum(int(s.split()[1]) for s in Path("/proc/vmstat").read_text().splitlines()
               if s.startswith(("pswpin ", "pswpout ")))
    free = next(int(s.split()[1]) for s in Path("/proc/meminfo").read_text().splitlines()
                if s.startswith("MemAvailable:")) / 1024
    return ticks, swap, free


def busy(a, b, core):
    total, idle = (j - i for i, j in zip(a[0][core], b[0][core]))
    return 1 - idle / max(1, total)


def record(path, row):
    first = not path.exists()
    with path.open("a", newline="") as out:
        w = csv.DictWriter(out, fieldnames=row)
        if first:
            w.writeheader()
        w.writerow(row)


def frequency(cpu):
    path = Path("/sys/devices/system/cpu/cpu%d/cpufreq/scaling_cur_freq" % cpu)
    return int(path.read_text()) / 1000 if path.is_file() else 0


def main():
    p = argparse.ArgumentParser(description=__doc__)
    for name in ("reference", "candidate", "case", "tablo", "output"):
        p.add_argument("--" + name, type=Path, required=True)
    p.add_argument("--profile", action="store_true", help="Collect 10 ms R profiles in a separate run")
    p.add_argument("--intermediate", type=Path)
    p.add_argument("--cpu", type=int, required=True)
    p.add_argument("--regions", type=int, required=True)
    p.add_argument("--pairs", type=int)
    p.add_argument("--seed", type=int, default=20261218)
    args = p.parse_args()
    large = args.regions >= 48
    count = args.pairs if args.pairs is not None else (4 if large else 6)
    if count < 2 or count % 2 or args.regions < 1:
        p.error("Use positive regions and an even number of pairs")
    libs = dict(reference=args.reference, candidate=args.candidate)
    if args.intermediate:
        libs["intermediate"] = args.intermediate
    ids = {k: identity(v) for k, v in libs.items()}
    if len(set(ids.values())) != len(ids):
        p.error("Repeated build identity")
    cores = topology(args.cpu)
    out = args.output.resolve()
    out.mkdir(mode=0o700, parents=True, exist_ok=False)
    # All children, including the comparison process, must run the same code.
    child = out / "worker.R"
    child.write_bytes(CHILD.read_bytes())
    worker = digest(child)
    case = [args.case, args.tablo]
    source = [digest(f) for f in case]
    for k in libs:
        record(out / "builds.csv", dict(build=k, sha256=ids[k], case=source[0], tablo=source[1],
                                        worker=worker, cpu=args.cpu, siblings=str(cores), seed=args.seed))
    env = dict(os.environ, OMP_NUM_THREADS="1", OPENBLAS_NUM_THREADS="1", MKL_NUM_THREADS="1")
    cmd = ["taskset", "-c", str(args.cpu), "Rscript", "--vanilla", str(child)]
    rng = random.Random(args.seed)
    orders = list(itertools.permutations(libs))
    if len(libs) == 3 and count % 6:
        p.error("Three builds require a multiple of six blocks")
    orders *= count // len(orders)
    rng.shuffle(orders)
    env["GE_COMPARE_REGIONS"] = str(args.regions)
    env["GE_COMPARE_PROFILE"] = "1" if args.profile else "0"
    if large:
        # Keep the descriptor open through all blocks. Never change CPU or
        # scheduling settings for other users on the host.
        lock = Path(__file__).open()
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            (out / "deferred.txt").write_text("Another large run holds the runner lock\n")
            return
    for i, order in enumerate(orders, 1):
        block = {}
        for j, name in enumerate(order, 1):
            prefix = out / ("%02d-%s" % (i, name))
            if digest(child) != worker or source != [digest(f) for f in case] or ids[name] != identity(libs[name]):
                raise ValueError("Changed inputs or library")
            if large:
                before = state(cores)
                time.sleep(10)
                after = state(cores)
                load = max(busy(before, after, c) for c in cores)
                headroom = {48: 9000, 64: 13000}.get(args.regions, 18500)
                if (load > .05 or before[1] != after[1] or after[2] < headroom or
                        not frequency(args.cpu) or os.getloadavg()[0] >= 1.0):
                    (out / "deferred.txt").write_text(
                        "Isolation failed. Busy %.3f, free MiB %.0f, swap delta %d, load %.2f, MHz %.1f\n"
                        % (load, after[2], after[1] - before[1], os.getloadavg()[0], frequency(args.cpu)))
                    return
            print(time.asctime(), prefix.name, flush=True)
            freq = []
            available = []
            loads = []
            start = state(cores)
            t0 = time.monotonic()
            with prefix.with_suffix(".log").open("w") as log:
                with subprocess.Popen(cmd + ["run", libs[name], *case, prefix], env=env,
                                      stdout=log, stderr=subprocess.STDOUT) as proc:
                    while proc.poll() is None:
                        freq.append(frequency(args.cpu))
                        loads.append(os.getloadavg()[0])
                        available.append(state(cores)[2])
                        try:
                            proc.wait(timeout=1)
                        except subprocess.TimeoutExpired:
                            continue
                    if proc.returncode:
                        raise RuntimeError("Run failed, see " + str(prefix))
            end = state(cores)
            if digest(child) != worker or source != [digest(f) for f in case] or ids[name] != identity(libs[name]):
                raise ValueError("Worker, inputs or library changed during run")
            with prefix.with_suffix(".csv").open() as f:
                row = next(csv.DictReader(f))
            sibling = max([busy(start, end, c) for c in cores if c != args.cpu] or [0])
            if not freq:
                raise RuntimeError("Missing CPU measurements")
            mean = statistics.mean(freq)
            cv = statistics.pstdev(freq) / mean if mean else 1
            issues = []
            if sibling > .05:
                issues.append("sibling busy")
            if start[1] != end[1]:
                issues.append("swap")
            if large and (min(available) < 4096 or max(loads) > 1.5):
                issues.append("memory or host load")
            if cv > .10:
                issues.append("frequency")
            row.update(block=i, build=name, sequence=j, busy=busy(start, end, args.cpu),
                       sibling=sibling, MHz=mean, frequencyCV=cv, freeMiB=start[2], minFreeMiB=min(available),
                       maxLoad=max(loads), profiled=args.profile,
                       wall=time.monotonic() - t0, issues="|".join(issues))
            record(out / "samples.csv", row)
            block[name] = (row, prefix.with_suffix(".rds"))
        a, lhs = block["reference"]
        for name in libs:
            if name == "reference":
                continue
            b, rhs = block[name]
            if a["inputs"] != b["inputs"] or a["equations"] != b["equations"]:
                raise ValueError("Scenario or equation mismatch")
            gap = float(subprocess.check_output(cmd + ["compare", lhs, rhs], env=env))
            reasons = "|".join(filter(None, [a["issues"], b["issues"]]))
            ratios = {k: float(b[k]) / float(a[k]) for k in ("solve", "cpu", "total", "peak")}
            record(out / "pairs.csv", dict(block=i, build=name, gap=gap, **ratios,
                                            issues=reasons, usable=not args.profile and (not large or not reasons)))
        for _, path in block.values():
            path.unlink()
        if large and any(r["issues"] for r, _ in block.values()):
            (out / "deferred.txt").write_text("Isolation lost during measurement. See samples.csv\n")
            return


if __name__ == "__main__":
    main()
