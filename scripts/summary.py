"""Summarize the December run, giving each block equal weight."""
import csv
import sys
from collections import defaultdict
from pathlib import Path
from statistics import median

data = Path(__file__).resolve().parents[1] / "data" / "2026-12"
blocks = defaultdict(list)
for filename in ("samples.csv", "network.csv", "workload-a.csv"):
    with (data / filename).open() as stream:
        for row in csv.DictReader(stream):
            if filename == "samples.csv":
                metric, unit, value = row["metric"], row["unit"], row["value"]
                if metric.startswith("mem.reclaim"):
                    metric += f".t{15 * int(row['rep'])}s"
                if metric.startswith("amd64.sha256_"):
                    unit = "MB/s"
            elif filename == "network.csv":
                metric = f"net.{row['metric']}.P{row['streams']}"
                unit, value = "Gb/s", row["gbps"]
            else:
                metric, unit, value = "workload_a.ready", "s", row["ready_seconds"]
            blocks[metric, unit, row["arm"], row.get("block", "1")].append(float(value))

groups = defaultdict(lambda: defaultdict(list))
for (metric, unit, arm, block), values in blocks.items():
    groups[metric, unit][arm].append(median(values))

arms = ("orb-default", "orb-fixed", "dd-vz", "dd-vmm")
writer = csv.writer(sys.stdout, lineterminator="\n")
writer.writerow(("metric", "unit", *arms))
for (metric, unit), measurements in sorted(groups.items()):
    writer.writerow([metric, unit, *[
        round(median(measurements[arm]), 5) if arm in measurements else ""
        for arm in arms
    ]])
