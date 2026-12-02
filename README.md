# OrbStack and Docker Desktop benchmarks on Apple Silicon

English · [简体中文](README.zh-CN.md)

How does Docker VMM compare with OrbStack on the same Mac? We tested OrbStack and two Docker Desktop backends, Apple Virtualization Framework (VZ) and Docker VMM, on a 14-core M3 Max with 36 GiB of memory. The August 2026 run covered the Docker VMM beta. The December run repeated the comparison after general availability (GA).

| Run | macOS | OrbStack | Docker Desktop | Data |
|---|---|---|---|---|
| August 2026 · VMM beta | 27.0 | 2.2.3 | 4.86.0 | [Published summary](data/2026-08/published-summary.json) · [Individual samples](data/2026-08/samples.csv) · [Network](data/2026-08/network.csv) |
| December 2026 · VMM GA | 27.3 | 2.2.5 | 4.101.0 | [Summary](data/2026-12/summary.csv) · [Individual samples](data/2026-12/samples.csv) · [Network](data/2026-12/network.csv) · [Anonymized app startup](data/2026-12/workload-a.csv) |

## December results

Docker VMM completed `git status` on a 50,000-file bind mount in **0.24 seconds**, versus **1.62 seconds** on OrbStack. Searching file contents in the same directory favored OrbStack. Both Desktop backends brought the five-service Compose stack to a healthy state sooner, while OrbStack rebuilt a changed source file faster and delivered higher throughput through a published port.

Each column uses **8 CPUs and 8 GiB of guest memory**. Lower times and higher throughput are better. The dataset also includes OrbStack runs with 14 CPUs and 16 GiB.

| Workload | OrbStack | Apple VZ | Docker VMM |
|---|---:|---:|---:|
| Engine start to Docker API ready (s) | 1.64 | 1.96 | 1.91 |
| Compose startup to all five services healthy (s) | 4.60 | 2.97 | 3.13 |
| Git status on a 50,000-file bind mount (s) | 1.62 | 6.54 | 0.24 |
| Content search on a 50,000-file bind mount (s) | 2.67 | 8.20 | 4.06 |
| Transfer a 50,000-file build context (s) | 12.93 | 8.78 | 8.27 |
| Cold C++ build (s) | 35.78 | 34.46 | 31.97 |
| Rebuild after changing one source file (s) | 14.26 | 15.94 | 16.35 |
| Host to published container port, one TCP stream (Gb/s) | 43.05 | 1.42 | 8.47 |
| Container to container, one TCP stream (Gb/s) | 110.32 | 88.01 | 112.88 |
| Workload A startup to TCP port ready (s) | 1.28 | 1.38 | 1.49 |

**Changes since August.** Docker VMM took 1.42 s for Git status and 6.76 s for content search in August, compared with 0.24 s and 4.06 s in December. The OS, engine versions, and aggregation method also changed. December builds used a dedicated containerized BuildKit builder and exported the resulting image, so compare build times within each run.

**Memory.** About 180 seconds after removing 20 containers, used guest memory remained 9 MiB above baseline on OrbStack, 85 MiB on Apple VZ, and 66 MiB on Docker VMM at the matched allocation. Host memory fluctuated during the test, and the backends account for VM memory differently across processes. These measurements cannot reliably quantify the physical memory returned to macOS.

**Architecture.** The main OrbStack runs used Rosetta disabled. Apple VZ used Rosetta enabled, and a supplemental OrbStack run measured the effect of enabling it. The amd64 SHA-256 throughput depends on the translation path. Its historical raw CSV unit label is `mbps`; the values are decimal **MB/s**.

## Reading the data

- **Configurations.** `orb-default` denotes the machine's historical OrbStack allocation of 14 CPUs and 16 GiB. `orb-fixed`, `dd-vz`, and `dd-vmm` each use 8 CPUs and 8 GiB.
- **August.** The archive contains 2,840 retained samples from individual blocks and 90 network samples. The published means account for warm-ups, separately reported first repetitions, and individual outlier exclusions. Use the August summary JSON when citing those results. Some block numbers correspond to follow-up tests with different sets of metrics.
- **December.** Seven main blocks each contain 258 observations across 52 metrics. The CSV also contains 22 supplemental Rosetta observations under block `actual-default`. The summary takes the median within each block, then the median across blocks for each configuration. Docker VMM had one main block. Retries changed the planned run order, and host CPU utilization was 28.8% during preflight. Treat small differences cautiously.
- **Network.** Each run includes five blocks. Each block tests three directions with one and eight concurrent streams, using three 10-second repetitions per combination. Reverse traffic to the host uses a host-initiated connection. Published-port and same-VM throughput describe local traffic and should not be extrapolated to physical LAN speeds.
- **Memory sampling and app readiness.** For `mem.reclaim*`, repetition indices 0–12 denote nominal offsets of 0–180 seconds in 15-second steps. Workload A is an anonymized real application, measured three times per configuration from container launch until its TCP port accepted a connection. The published data contain timings only.

## Recalculate the summary and try the fixtures

Regenerate the December summary using Python 3 and compare it with the published CSV.

```sh
python3 scripts/summary.py > /tmp/mac-container-summary.csv
diff -u data/2026-12/summary.csv /tmp/mac-container-summary.csv
```

The [synthetic fixtures](fixtures/) include a deterministic file-tree generator, a generator for 48 C++ source files, two Dockerfiles, pinned image digests, and the five-service Compose configuration. This example generates the C++ fixture in a fresh temporary directory and runs one build against your current Docker context.

```sh
work=$(mktemp -d)
bash fixtures/gen_app.sh "$work/app"
cp fixtures/Dockerfile.build "$work/"
. fixtures/images.env
docker build --build-arg "BASE=$IMG_GCC" -f "$work/Dockerfile.build" "$work"
```
