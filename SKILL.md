---
name: spark-cluster-installer
description: "Automated Spark cluster installer for Linux and WSL2. Supports Standalone, HA (high-availability with ZooKeeper), YARN, and Kubernetes modes. Handles Java/Scala/Python installation, SSH setup, Spark download, config generation, remote deployment, cluster startup, and health verification. Optionally configures Hive on Spark, Kafka streaming, HBase, and Delta Lake. Trigger when user asks to install, set up, deploy, or configure a Spark cluster, Spark SQL, Structured Streaming, PySpark, or related big data compute infrastructure."
---

# Spark Cluster Installer

## Overview

One-command automated Spark cluster installation for any Linux or WSL2 environment. Detects hardware, installs prerequisites, downloads Spark, generates configuration, deploys to worker nodes, starts the cluster, and verifies health — all in a single command.

**Supports 4 modes**: Standalone (single Master), HA (multi-Master + ZooKeeper failover), YARN (on existing Hadoop), K8s (on existing Kubernetes).

**Optional extras**: Hive on Spark, Kafka streaming, HBase connector, Delta Lake.

## When to Use This Skill

**Trigger phrases** (user says any of these):
- "安装 Spark 集群" / "部署 Spark" / "搭建 Spark 环境"
- "install Spark" / "set up Spark" / "deploy Spark cluster"
- "配置 Spark HA" / "Spark 高可用"
- "Spark on YARN" / "Spark on Kubernetes"
- "PySpark 环境" / "Spark SQL" / "Structured Streaming"
- "Spark + Hive" / "Spark + Kafka" / "Delta Lake"

**Do NOT trigger for**:
- Hadoop-only installation (use `hadoop-cluster-installer` skill instead)
- Pure Python data analysis without Spark (no cluster needed)
- Databricks cloud setup (use Databricks platform directly)

## Quick Start

### Step 1: Confirm Requirements

Ask the user (or infer from context):

| Parameter | Options | Default |
|-----------|---------|---------|
| Mode | standalone / ha / yarn / k8s | standalone |
| Nodes | "master:ip worker1:ip worker2:ip" | localhost |
| Spark version | 3.5.5 (recommended) | 3.5.5 |
| Extras | hive, kafka, hbase, delta | none |

### Step 2: Run Installer

```bash
# Standalone single-node (simplest)
python3 scripts/spark_installer.py --mode standalone

# Standalone multi-node
python3 scripts/spark_installer.py --mode standalone \
    --nodes "master:192.168.1.10 worker1:192.168.1.11 worker2:192.168.1.12"

# HA high-availability
python3 scripts/spark_installer.py --mode ha \
    --nodes "m1:10.0.0.1 m2:10.0.0.2 w1:10.0.0.3 w2:10.0.0.4" \
    --master-hosts "m1,m2" --zk-quorum "m1:2181,m2:2181,w1:2181"

# YARN mode (requires existing Hadoop)
python3 scripts/spark_installer.py --mode yarn --hadoop-home /opt/hadoop

# K8s mode (requires existing Kubernetes)
python3 spark_installer.py --mode k8s --k8s-master https://10.0.0.1:6443

# With ecosystem components
python3 scripts/spark_installer.py --mode standalone --extras hive,kafka,delta
```

### Step 3: Verify

```bash
# Check cluster health
bash scripts/verify_cluster.sh standalone --spark-home /opt/spark-3.5.5

# Quick test
$SPARK_HOME/bin/spark-submit --class org.apache.spark.examples.SparkPi \
    --master spark://localhost:7077 \
    $SPARK_HOME/examples/jars/spark-examples_*.jar 10
```

## Installation Pipeline

The installer executes 7 steps in sequence:

1. **Environment Detection** (`scripts/env_detect.sh`)
   - OS, CPU, memory, disk, Java, Scala, Python, SSH, Hadoop, Docker/K8s
   - Exits with warnings (0) or blocking errors (1)

2. **Prerequisites Setup** (`scripts/setup_prereqs.sh`)
   - Installs JDK 17, Scala 2.12, Python 3
   - Configures SSH passwordless login
   - Sets up /etc/hosts, system tuning (swappiness, file limits, THP)

3. **Spark Download**
   - Downloads Spark 3.5.5 from Apache mirrors (tries 4 mirrors)
   - Extracts to `/opt/spark-3.5.5/`

4. **Configuration Generation** (Python template rendering)
   - `spark-env.sh` — Java, Master host, Worker resources
   - `spark-defaults.conf` — Spark runtime config (mode-specific)
   - `workers` — Worker node list (Standalone/HA mode)
   - `log4j2.properties` — Logging configuration

5. **Remote Deployment** (`scripts/deploy_remote.sh`)
   - rsync Spark to each worker via SSH
   - Sets JAVA_HOME and SPARK_HOME in remote .bashrc
   - Only syncs config if Spark already exists on worker

6. **Cluster Startup** (`scripts/start_cluster.sh`)
   - Standalone: start-master.sh → start-workers.sh → start-history-server.sh
   - HA: start ZooKeeper → start Masters on each node → start Workers
   - YARN: ensure YARN running → start History Server
   - K8s: create namespace, ServiceAccount, RBAC → start History Server

7. **Health Verification** (`scripts/verify_cluster.sh`)
   - Process check (Master/Worker/HistoryServer)
   - Web UI accessibility (port 8080, 18080)
   - Spark Pi calculation test
   - Spark SQL test
   - PySpark test
   - Disk/memory check
   - Event log directory check

## File Structure

```
spark-cluster-installer/
├── SKILL.md                          # This file
├── scripts/
│   ├── spark_installer.py            # Main orchestrator (Python)
│   ├── env_detect.sh                 # Environment detection
│   ├── setup_prereqs.sh              # Prerequisites installer
│   ├── deploy_remote.sh              # Remote SSH deployment
│   ├── start_cluster.sh              # Cluster startup (4 modes)
│   └── verify_cluster.sh             # Health verification
├── references/
│   ├── cluster_planning.md           # Cluster topology & resource planning
│   ├── config_reference.md            # All configuration parameters
│   ├── troubleshooting.md            # 8 categories of common issues
│   └── ecosystem_setup.md            # Hive/Kafka/HBase/Delta integration
└── assets/
    ├── spark-env.sh.tpl              # Standalone environment template
    ├── spark-defaults.conf.tpl       # Standalone/YARN/K8s config template
    ├── spark-defaults-ha.conf.tpl    # HA config template (with ZooKeeper)
    ├── workers.tpl                   # Worker list template
    └── log4j2.properties.tpl         # Logging config template
```

## Configuration Parameters

Key CLI parameters for `spark_installer.py`:

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `--mode` | str | standalone | Cluster mode: standalone/ha/yarn/k8s |
| `--nodes` | str | - | Node list: "name:ip name:ip" |
| `--master-hosts` | str | - | Comma-separated Master hosts (HA) |
| `--zk-quorum` | str | - | ZooKeeper quorum (HA) |
| `--spark-version` | str | 3.5.5 | Spark version |
| `--java-version` | int | 17 | JDK version |
| `--scala-version` | str | 2.12.18 | Scala version |
| `--install-dir` | str | /opt | Install base directory |
| `--hadoop-home` | str | - | HADOOP_HOME (YARN mode) |
| `--k8s-master` | str | - | K8s API server URL (K8s mode) |
| `--ssh-user` | str | current | SSH user for remote deploy |
| `--extras` | str | - | Ecosystem: hive,kafka,hbase,delta |
| `--skip-prereqs` | flag | false | Skip prerequisite installation |
| `--skip-deploy` | flag | false | Skip remote deployment |
| `--skip-start` | flag | false | Skip cluster startup |
| `--skip-verify` | flag | false | Skip health verification |
| `--format` | flag | false | Wipe existing Spark data |
| `--dry-run` | flag | false | Print plan without executing |

## Resources

### scripts/

- `spark_installer.py` — Main orchestrator. Parses args, calls Shell scripts, downloads Spark, renders config templates, handles extras. **Run this first.**
- `env_detect.sh` — Detects OS, hardware, Java, Python, SSH, Hadoop, Docker/K8s. Outputs environment variables for config generation.
- `setup_prereqs.sh` — Installs JDK, Scala, Python, SSH, system tuning. Supports `--skip-*` flags to skip specific steps.
- `deploy_remote.sh` — rsync Spark to remote workers via SSH. Sets JAVA_HOME and SPARK_HOME on remote machines.
- `start_cluster.sh` — Starts cluster in the specified mode. Handles Master/Worker/HistoryServer/ZooKeeper orchestration.
- `verify_cluster.sh` — Runs 7 health checks: processes, Web UI, Pi calc, Spark SQL, PySpark, resources, event logs.

### references/

- `cluster_planning.md` — Cluster topology diagrams, resource allocation formulas, port planning, version compatibility matrix. **Read before planning a multi-node cluster.**
- `config_reference.md` — Detailed parameter explanations for spark-env.sh, spark-defaults.conf, HA, YARN, K8s configs. **Read when tuning performance.**
- `troubleshooting.md` — 8 categories of common issues with step-by-step solutions, including WSL2-specific fixes. **Read when encountering errors.**
- `ecosystem_setup.md` — Hive on Spark, Kafka streaming, HBase connector, Delta Lake integration guides with code examples.

### assets/

- `spark-env.sh.tpl` — Template for `conf/spark-env.sh`. Variables: JAVA_HOME, SPARK_MASTER_HOST, Worker resources, Hadoop integration.
- `spark-defaults.conf.tpl` — Template for `conf/spark-defaults.conf`. Contains Standalone/YARN/K8s conditional blocks.
- `spark-defaults-ha.conf.tpl` — HA-specific config with ZooKeeper recovery mode and multi-Master URLs.
- `workers.tpl` — Template for `conf/workers` (worker hostname list).
- `log4j2.properties.tpl` — Template for `conf/log4j2.properties` with Spark package-specific log levels.

## Post-Install

After successful installation:

```bash
# Set environment (or source ~/.bashrc)
export SPARK_HOME=/opt/spark-3.5.5
export PATH=$SPARK_HOME/bin:$SPARK_HOME/sbin:$PATH

# Spark Shell (Scala)
spark-shell --master spark://localhost:7077

# PySpark (Python)
pyspark --master spark://localhost:7077

# Spark SQL
spark-sql --master spark://localhost:7077

# Submit a job
spark-submit --master spark://localhost:7077 \
    --class org.apache.spark.examples.SparkPi \
    $SPARK_HOME/examples/jars/spark-examples_*.jar 10

# Web UIs
# Master:      http://<master>:8080
# History:     http://<master>:18080
# App (live):  http://<driver>:4040
```
