# Apple Silicon 上的 OrbStack 与 Docker Desktop 实测

[English](README.md) · 简体中文

在同一台 M3 Max（14 核 CPU、36 GiB 内存）上，分别于 2026 年 8 月和 12 月对比 OrbStack、Docker Desktop 的 Apple Virtualization Framework（VZ）及 Docker VMM。公开数据包括每次重复测量、网络吞吐、匿名应用启动耗时，以及两期各自的统计结果。

| 测试期 | macOS | OrbStack | Docker Desktop | 结果 |
|---|---|---|---|---|
| 2026-08 · VMM Beta | 27.0 | 2.2.3 | 4.86.0 | [当期汇总](data/2026-08/published-summary.json) · [分轮样本](data/2026-08/samples.csv) · [网络](data/2026-08/network.csv) |
| 2026-12 · VMM GA | 27.3 | 2.2.5 | 4.101.0 | [当期汇总](data/2026-12/summary.csv) · [分轮样本](data/2026-12/samples.csv) · [网络](data/2026-12/network.csv) · [匿名应用](data/2026-12/workload-a.csv) |

## 12 月结果

三列均配置 8 核、8 GiB，时间越短越好，吞吐越高越好。数据集中另收录 OrbStack 14 核、16 GiB 的测量。对于主要等待 Compose 启动、Git 状态和构建上下文传输的项目，Docker VMM 表现较好。若主要等待全文搜索、增量构建或频繁通过发布端口传输大量数据，OrbStack 在本机更快。

| 任务 | OrbStack | Apple VZ | Docker VMM |
|---|---:|---:|---:|
| 引擎启动至 API 可用（秒） | 1.64 | 1.96 | 1.91 |
| 五服务 Compose 全部健康（秒） | 4.60 | 2.97 | 3.13 |
| 宿主共享目录 Git 状态，5 万文件（秒） | 1.62 | 6.54 | 0.24 |
| 宿主共享目录全文搜索，5 万文件（秒） | 2.67 | 8.20 | 4.06 |
| 传输 5 万文件构建上下文（秒） | 12.93 | 8.78 | 8.27 |
| C++ 冷构建（秒） | 35.78 | 34.46 | 31.97 |
| 修改一个源文件后重建（秒） | 14.26 | 15.94 | 16.35 |
| 宿主机到容器发布端口，单 TCP 流（Gb/s） | 43.05 | 1.42 | 8.47 |
| 容器间通信，单 TCP 流（Gb/s） | 110.32 | 88.01 | 112.88 |
| 匿名工作负载 A 启动至 TCP 端口就绪（秒） | 1.28 | 1.38 | 1.49 |

**历史变化。** 8 月 VMM 的共享目录 Git 状态与全文搜索分别为 1.42 和 6.76 秒，12 月为 0.24 和 4.06 秒。两期系统、引擎及汇总方法都有变化。12 月还改用独立的容器化 BuildKit builder 并导出镜像，构建耗时宜在同一期内比较。

**内存与架构。** 12 月同配额下，移除 20 个容器后约 180 秒，guest 已用内存相对基线的差值分别为 OrbStack +9、VZ +85、VMM +66 MiB。宿主系统整体内存波动较大，进程统计也随虚拟化实现变化，无法可靠推算返回给 macOS 的物理内存。OrbStack 主轮关闭 Rosetta，Apple VZ 开启 Rosetta，另有 OrbStack 开启 Rosetta 的补测。amd64 SHA-256 的单项吞吐对翻译方式很敏感，原始 CSV 中该项的历史单位标签为 mbps，数值实际为十进制 MB/s。

## 如何读数据

- 配置字段为 `orb-default`（本机历史配额 14 核、16 GiB）、`orb-fixed`、`dd-vz` 和 `dd-vmm`。后面三组都是 8 核、8 GiB。
- 8 月公开的是保留的 2,840 条分轮样本及 90 条网络样本。原报告的均值包含预热处理、首轮拆分和个别异常点排除；引用当期结果请用当期 JSON。不同编号段包括专项补测，并非每个块都包含相同指标。
- 12 月主测试共七轮，每轮 52 项、258 条记录。CSV 另含 22 条开启 Rosetta 的补测，块编号为 `actual-default`。汇总先取轮内中位数，再取同一配置各轮中位数。VMM 只有一个主测试块，故障补跑改变了实际运行顺序。预检时宿主机 CPU 背景负载为 28.8%，小幅差异宜作参考。
- 网络测试每期五轮，每轮三种方向、两档并发（1 或 8 条流）、三次重复，各 10 秒。容器对宿主机的反向传输沿用宿主机发起的连接。访问本机发布端口及同一 VM 内的吞吐与物理局域网速率不是同一指标。
- `mem.reclaim*` 的重复编号 0–12 表示 0–180 秒的标称采样位置，每步 15 秒。匿名工作负载 A 是实际应用的脱敏启动测量，每个配置三次，只测容器启动至端口接受连接。应用本体和生产配置不随数据分发。

## 复算与试跑

只需 Python 3 即可重算 12 月的汇总表。

```sh
python3 scripts/summary.py > /tmp/mac-container-summary.csv
diff -u data/2026-12/summary.csv /tmp/mac-container-summary.csv
```

[合成测试素材](fixtures/)包含确定性文件树、48 个 C++ 源文件的生成器、两个 Dockerfile、测试镜像摘要和五服务 Compose 配置。下例在新临时目录中生成构建素材，对当前 Docker context 做一次编译试跑。单次试跑不含整套跨后端统计流程。

```sh
work=$(mktemp -d)
bash fixtures/gen_app.sh "$work/app"
cp fixtures/Dockerfile.build "$work/"
. fixtures/images.env
docker build --build-arg "BASE=$IMG_GCC" -f "$work/Dockerfile.build" "$work"
```
