# Spark Cluster Auto Installer

[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)
[![Spark Version](https://img.shields.io/badge/Spark-3.5.5-orange)](https://spark.apache.org/downloads.html)

**一键自动化部署 Spark 集群**，支持 Standalone、HA 高可用、YARN 和 Kubernetes 四种模式，兼容 Linux 和 Windows WSL2 环境。

只需一条命令，即可完成环境检测 → 前置安装 → 下载 Spark → 配置生成 → 远程部署 → 集群启动 → 健康检查的全流程。

---

## 特性

- 🚀 **一键安装** — 一条命令完成全流程，无需手动操作
- 🎯 **四种模式** — Standalone / HA 高可用 / YARN / K8s，覆盖所有场景
- 🔌 **生态集成** — 可选安装 Hive on Spark、Kafka Stream、HBase、Delta Lake
- 🖥️ **跨平台** — Ubuntu / CentOS / Debian + Windows WSL2
- 🌐 **远程部署** — SSH 自动部署到多台 Worker 节点
- 🩺 **健康检查** — 7 项检测：进程、Web UI、Pi 计算、SQL、PySpark、资源、日志
- 🔧 **自修复** — 自动检测环境并安装缺失依赖（JDK / Scala / Python / SSH）

## 快速开始

### 单节点 Standalone（最快上手）

```bash
python3 scripts/spark_installer.py --mode standalone
```

执行完成后访问 `http://localhost:8080` 查看集群状态。

### 多节点 Standalone

```bash
python3 scripts/spark_installer.py --mode standalone \
    --nodes "master:192.168.1.10 worker1:192.168.1.11 worker2:192.168.1.12"
```

### HA 高可用（生产推荐）

```bash
python3 scripts/spark_installer.py --mode ha \
    --nodes "m1:10.0.0.1 m2:10.0.0.2 w1:10.0.0.3 w2:10.0.0.4" \
    --master-hosts "m1,m2" --zk-quorum "m1:2181,m2:2181,w1:2181"
```

### YARN 模式（需要已有 Hadoop）

```bash
python3 scripts/spark_installer.py --mode yarn --hadoop-home /opt/hadoop
```

### K8s 模式（需要已有 Kubernetes）

```bash
python3 scripts/spark_installer.py --mode k8s --k8s-master https://10.0.0.1:6443
```

### 集成生态组件

```bash
python3 scripts/spark_installer.py --mode standalone --extras hive,kafka,delta
```

---

## 安装流程

```
┌─────────────────────────────────────────────────────────┐
│              Spark Cluster Auto Installer                │
├─────────────────────────────────────────────────────────┤
│  ① 环境检测  →  ② 前置安装  →  ③ 下载 Spark            │
│  ④ 配置生成  →  ⑤ 远程部署  →  ⑥ 启动集群  →  ⑦ 验证  │
└─────────────────────────────────────────────────────────┘
```

### 各步骤说明

| 步骤 | 脚本 | 功能 |
|------|------|------|
| ① 环境检测 | `scripts/env_detect.sh` | 检测 OS、CPU、内存、Java、Scala、Python、SSH、Hadoop、Docker/K8s |
| ② 前置安装 | `scripts/setup_prereqs.sh` | 安装 JDK 17、Scala 2.12、Python 3、SSH 免密、系统调优 |
| ③ 下载 Spark | `spark_installer.py` | 从 4 个 Apache 镜像下载 Spark 3.5.5 并解压 |
| ④ 配置生成 | `spark_installer.py` | 渲染模板生成 spark-env.sh、spark-defaults.conf、workers、log4j2 |
| ⑤ 远程部署 | `scripts/deploy_remote.sh` | rsync 同步 Spark 到 Worker 节点，配置环境变量 |
| ⑥ 启动集群 | `scripts/start_cluster.sh` | 启动 Master/Workers/History/HA/ZooKeeper |
| ⑦ 健康检查 | `scripts/verify_cluster.sh` | 检查进程、Web UI、Pi 计算、SQL、PySpark、资源、日志 |

## CLI 参数

| 参数 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `--mode` | str | standalone | 集群模式：standalone / ha / yarn / k8s |
| `--nodes` | str | - | 节点列表："主机名:IP 主机名:IP" |
| `--master-hosts` | str | - | Master 主机列表逗号分隔（HA 模式） |
| `--zk-quorum` | str | - | ZooKeeper 地址（HA 模式） |
| `--spark-version` | str | 3.5.5 | Spark 版本 |
| `--java-version` | int | 17 | JDK 版本 |
| `--install-dir` | str | /opt | 安装目录 |
| `--hadoop-home` | str | - | Hadoop 安装路径（YARN 模式） |
| `--k8s-master` | str | - | K8s API 地址（K8s 模式） |
| `--extras` | str | - | 生态组件：hive,kafka,hbase,delta |
| `--skip-prereqs` | flag | false | 跳过前置安装 |
| `--skip-deploy` | flag | false | 跳过远程部署 |
| `--skip-start` | flag | false | 跳过集群启动 |
| `--skip-verify` | flag | false | 跳过健康检查 |
| `--format` | flag | false | 清除已有集群数据 |
| `--dry-run` | flag | false | 仅显示安装计划 |

## 文件结构

```
spark-cluster-auto-installer/
├── SKILL.md                          # WorkBuddy 技能定义
├── scripts/
│   ├── spark_installer.py            # 主编排器
│   ├── env_detect.sh                 # 环境检测
│   ├── setup_prereqs.sh              # 前置安装
│   ├── deploy_remote.sh              # 远程部署
│   ├── start_cluster.sh              # 集群启动（4 种模式）
│   └── verify_cluster.sh             # 健康检查
├── references/
│   ├── cluster_planning.md           # 集群规划指南
│   ├── config_reference.md           # 配置参数参考
│   ├── troubleshooting.md            # 故障排除手册
│   └── ecosystem_setup.md            # 生态组件集成指南
└── assets/
    ├── spark-env.sh.tpl              # 环境变量模板
    ├── spark-defaults.conf.tpl        # 默认配置模板
    ├── spark-defaults-ha.conf.tpl     # HA 配置模板
    ├── workers.tpl                   # Worker 列表模板
    └── log4j2.properties.tpl         # 日志配置模板
```

## 平台支持

| 平台 | 支持 | 说明 |
|------|------|------|
| Ubuntu 20.04+ | ✅ | 完整支持 |
| CentOS 7+ / Rocky 8+ | ✅ | 完整支持 |
| Debian 10+ | ✅ | 完整支持 |
| Windows WSL2 (Ubuntu) | ✅ | 完整支持（含 WSL2 专项调优） |
| MacOS | ⚠️ | 实验性支持 |
| Windows 原生 | ❌ | 不适用（推荐 WSL2） |

## 版本兼容性

| Spark | Java | Scala | Python | Hadoop | Hive |
|-------|------|-------|--------|--------|------|
| 3.5.x | 8/11/17 | 2.12/2.13 | 3.8+ | 3.x | 3.1.x |
| 3.4.x | 8/11/17 | 2.12/2.13 | 3.7+ | 3.x | 3.1.x |

## 常用命令

```bash
# 集群管理
$SPARK_HOME/sbin/start-all.sh           # 启动 Standalone 集群
$SPARK_HOME/sbin/stop-all.sh            # 停止 Standalone 集群
$SPARK_HOME/sbin/start-history-server.sh # 启动 History Server

# 交互式分析
spark-shell --master spark://localhost:7077   # Scala Shell
pyspark --master spark://localhost:7077        # Python Shell
spark-sql --master spark://localhost:7077      # SQL Shell

# 提交作业
spark-submit --class org.apache.spark.examples.SparkPi \
    --master spark://localhost:7077 \
    $SPARK_HOME/examples/jars/spark-examples_*.jar 10

# Web UI
# Master:      http://localhost:8080
# History:     http://localhost:18080
# Application: http://localhost:4040
```

## 获取帮助

- 📖 **配置参考**：`references/config_reference.md`
- 🔧 **故障排除**：`references/troubleshooting.md`
- 📋 **集群规划**：`references/cluster_planning.md`
- 🔌 **生态集成**：`references/ecosystem_setup.md`

---

## 相关项目

- [hadoop-cluster-installer](https://github.com/ohn606/hadoop-cluster-auto-installer) — Hadoop 集群一键安装（配套使用）
