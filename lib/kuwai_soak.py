import argparse
import json
import math
import os
import subprocess
import sys
import time
from pathlib import Path


def read_proc_sample(pid, proc_root="/proc", clk_tck=None):
    base = Path(proc_root) / str(pid)
    smaps = (base / "smaps_rollup").read_text(encoding="utf-8", errors="replace")
    fields = {}
    for line in smaps.splitlines():
        key, _, rest = line.partition(":")
        parts = rest.split()
        if parts and parts[0].isdigit():
            fields[key.strip()] = int(parts[0])
    stat = (base / "stat").read_text(encoding="utf-8", errors="replace")
    rparen = stat.rfind(")")
    tail = stat[rparen + 2:].split() if rparen >= 0 else []
    if len(tail) < 20 or tail[0] in ("Z", "X") or "Pss_Anon" not in fields:
        raise ValueError("Incomplete process sample")
    ticks = int(tail[11]) + int(tail[12])
    hz = clk_tck or (os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100)
    return {
        "ts": time.time(),
        "start_ticks": int(tail[19]),
        "pss_anon_mb": round(fields.get("Pss_Anon", 0) / 1024.0, 2),
        "pss_mb": round(fields.get("Pss", 0) / 1024.0, 2),
        "swap_mb": round(fields.get("Swap", 0) / 1024.0, 2),
        "rss_mb": round(fields.get("Rss", 0) / 1024.0, 2),
        "cpu_ticks": ticks,
        "clk_tck": hz,
    }


def sample_time(sample):
    return sample.get("elapsed_s", sample["ts"])


def linear_slope_mb_per_hour(samples):
    if len(samples) < 2:
        return 0.0
    t0 = sample_time(samples[0])
    xs = [(sample_time(s) - t0) / 3600.0 for s in samples]
    ys = [s["pss_anon_mb"] + s.get("swap_mb", 0.0) for s in samples]
    n = len(xs)
    mx = sum(xs) / n
    my = sum(ys) / n
    den = sum((x - mx) ** 2 for x in xs)
    if den <= 1e-12:
        return 0.0
    num = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    return round(num / den, 3)


def analyze_samples(samples, budget_mb=450.0, max_growth_mb=40.0, max_slope_mb_hr=4.0, *,
                    min_samples=3, min_coverage=0.9, target_s=None, elapsed_s=None,
                    pid_changes=0, exit_reason="completed"):
    duration_s = max(0.0, sample_time(samples[-1]) - sample_time(samples[0])) if samples else 0.0
    elapsed = duration_s if elapsed_s is None else elapsed_s
    coverage = min(1.0, max(0.0, elapsed / target_s)) if target_s else float(elapsed > 0)
    if exit_reason == "completed":
        if pid_changes:
            exit_reason = "pid-changed"
        elif len(samples) < min_samples:
            exit_reason = "insufficient-samples" if samples else "no-samples"
        elif coverage < min_coverage:
            exit_reason = "insufficient-coverage"
    stats = {"samples": len(samples), "coverage_pct": round(coverage * 100, 2),
             "pid_changes": pid_changes, "exit_reason": exit_reason}
    reasons = [] if exit_reason == "completed" else [exit_reason]
    if not samples:
        return {**stats, "ok": False, "reason": exit_reason, "reasons": reasons}
    totals = [s["pss_anon_mb"] + s.get("swap_mb", 0.0) for s in samples]
    start_mb = totals[0]
    end_mb = totals[-1]
    peak_mb = max(totals)
    growth_mb = round(end_mb - start_mb, 2)
    slope = linear_slope_mb_per_hour(samples) if duration_s >= 60.0 else 0.0
    cpus = []
    for a, b in zip(samples, samples[1:]):
        dt = sample_time(b) - sample_time(a)
        if dt > 0 and b.get("clk_tck", 100) > 0:
            pct = ((b["cpu_ticks"] - a["cpu_ticks"]) / b.get("clk_tck", 100)) / dt * 100.0
            cpus.append(max(0.0, pct))
    cpus.sort()
    median_cpu = round(cpus[len(cpus) // 2], 2) if cpus else 0.0
    if peak_mb > budget_mb:
        reasons.append(f"peak {peak_mb:.1f} MiB > budget {budget_mb:.1f} MiB")
    if growth_mb > max_growth_mb:
        reasons.append(f"growth {growth_mb:.1f} MiB > limit {max_growth_mb:.1f} MiB")
    if duration_s >= 600.0 and slope > max_slope_mb_hr:
        reasons.append(f"slope {slope:.2f} MiB/h > limit {max_slope_mb_hr:.2f} MiB/h")
    return {
        "ok": not reasons,
        "reasons": reasons,
        **stats,
        "duration_s": round(duration_s, 1),
        "start_mb": round(start_mb, 2),
        "end_mb": round(end_mb, 2),
        "peak_mb": round(peak_mb, 2),
        "growth_mb": growth_mb,
        "slope_mb_hr": slope,
        "median_cpu_pct": median_cpu,
    }


def discover_shell_pid():
    raw = subprocess.check_output(["qs", "list", "--all", "--json"], text=True, timeout=5)
    for item in json.loads(raw):
        if isinstance(item, dict) and str(item.get("config_path", "")).endswith("/shell/shell.qml"):
            return int(item["pid"])
    return None


def main(argv=None):
    p = argparse.ArgumentParser(description="Sample kuwai shell memory/swap/CPU slope over time.")
    p.add_argument("--pid", type=int, default=0)
    p.add_argument("--duration", type=float, default=1800.0)
    p.add_argument("--hours", type=float, default=0.0)
    p.add_argument("--interval", type=float, default=60.0)
    p.add_argument("--min-samples", type=int, default=3)
    p.add_argument("--min-coverage", type=float, default=0.9)
    p.add_argument("--budget-mb", type=float, default=450.0)
    p.add_argument("--max-growth-mb", type=float, default=40.0)
    p.add_argument("--max-slope-mb-hr", type=float, default=4.0)
    p.add_argument("--out", default="")
    p.add_argument("--proc-root", default="/proc")
    args = p.parse_args(argv)

    duration = args.hours * 3600.0 if args.hours > 0 else args.duration
    if not math.isfinite(duration) or duration <= 0 or args.min_samples < 2 or not 0 < args.min_coverage <= 1:
        p.error("require positive duration, at least two samples and coverage in (0, 1]")
    interval = max(0.1, args.interval)
    pid = args.pid
    pid_changes = 0
    exit_reason = "completed"
    elapsed = 0.0
    samples = []
    out_fh = open(args.out, "a", encoding="utf-8") if args.out else None
    first = time.monotonic()
    deadline = first + duration
    try:
        while True:
            try:
                current = args.pid or discover_shell_pid()
                if not current:
                    exit_reason = "pid-exited" if pid else "no-shell"
                    break
                if pid and pid != current:
                    pid_changes += 1
                    exit_reason = "pid-changed"
                    break
                pid = current
                sample = read_proc_sample(pid, proc_root=args.proc_root)
            except FileNotFoundError:
                exit_reason = "pid-exited" if pid else "no-shell"
                break
            except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
                exit_reason = "unreadable"
                break
            if samples and sample.get("start_ticks") != samples[0].get("start_ticks"):
                pid_changes += 1
                exit_reason = "pid-changed"
                break
            now = time.monotonic()
            if not samples:
                first = now
            elapsed = now - first
            sample["elapsed_s"] = elapsed
            samples.append(sample)
            if out_fh:
                out_fh.write(json.dumps(sample) + "\n")
                out_fh.flush()
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            time.sleep(min(interval, remaining))
    finally:
        if out_fh:
            out_fh.close()
    summary = analyze_samples(
        samples,
        target_s=duration, elapsed_s=elapsed, min_samples=args.min_samples,
        min_coverage=args.min_coverage, pid_changes=pid_changes, exit_reason=exit_reason,
        budget_mb=args.budget_mb,
        max_growth_mb=args.max_growth_mb,
        max_slope_mb_hr=args.max_slope_mb_hr,
    )
    print(json.dumps(summary))
    return 0 if summary["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
