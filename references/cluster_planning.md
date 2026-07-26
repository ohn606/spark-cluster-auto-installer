# Spark 集群规划指南

## 1. 集群模式选择

| 模式 | 适用场景 | 依赖 | 最低资源 | 推荐场景 |
|------|---------|------|---------|---------|
| **Standalone** | 学习/开发/中小型生产 | 无 | 2C2G | 快速搭建、独立运行 |
| **Standalone HA** | 生产环境高可用 | ZooKeeper | 4C8G × 3 | 不能容忍单点故障 |
| **YARN** | 已有 Hadoop 生态 | Hadoop 3.x | 4C8G | 统一资源管理 |
| **K8s** | 云原生环境 | Kubernetes 1.20+ | 按需 | 容器化、弹性伸缩 |

## 2. 节点角色与规划

### 2.1 Standalone 模式（单 Master）

```
┌─────────────────────────────────┐
│         Master Node             │
│  - Master (资源调度)             │
│  - Worker (执行任务)             │
│  - History Server (历史日志)    │
│  Web UI: :8080 / :18080         │
└─────────────────────────────────┘
         │ SSH
┌────────┴────────┐
│   Worker Nodes    │
│  - Worker        │
│  - Executor      │
└──────────────────┘
```

### 2.2 HA 模式（多 Master + ZooKeeper）

```
┌──────────┐  ┌──────────┐
│ Master 1 │  │ Master 2 │   ← ZooKeeper 选举 Active/Standby
│ (Active) │  │(Standby) │
└────┬─────┘  └────┬─────┘
     │              │
     └──────┬───────┘
            │
   ┌────────┴────────┐
   │  Worker Nodes    │
   └─────────────────┘
```

### 2.3 YARN 模式

```
┌─────────────────────────────────┐
│        YARN ResourceManager      │
│  (Spark 作为 YARN 应用提交)      │
└──────────────┬──────────────────┘
               │
   ┌───────────┴───────────┐
   │   NodeManager Nodes    │
   │  - Spark Executor      │
   └────────────────────────┘
```

## 3. 资源分配建议

### 3.1 单节点（伪分布式/学习）

| 参数 | 2C2G | 4C4G | 8C16G |
|------|------|------|-------|
| SPARK_WORKER_CORES | 1 | 2 | 6 |
| SPARK_WORKER_MEMORY | 1g | 2g | 12g |
| EXECUTOR_MEMORY | 512m | 1g | 4g |
| EXECUTOR_CORES | 1 | 1 | 2 |

### 3.2 多节点集群

| 节点角色 | CPU | 内存 | 磁盘 | 数量 |
|---------|-----|------|------|------|
| Master | 4C | 8G | 50G | 1-2 |
| Worker | 8C+ | 16G+ | 100G+ | 2+ |
| ZooKeeper (HA) | 2C | 4G | 20G | 3 |

### 3.3 内存分配公式

```
Worker 总内存 = 物理内存 - 2GB (留给 OS)

建议分配:
  SPARK_WORKER_MEMORY  = Worker 总内存 × 0.8
  EXECUTOR_MEMORY      = SPARK_WORKER_MEMORY / Executor 数量
  EXECUTOR_MEMORY_OVERHEAD = EXECUTOR_MEMORY × 0.2
  DRIVER_MEMORY        = min(2g, Worker 总内存 × 0.25)
```

## 4. 端口规划

| 服务 | 端口 | 说明 |
|------|------|------|
| Master RPC | 7077 | Spark Master 通信端口 |
| Master Web UI | 8080 | Master 状态页面 |
| Worker Web UI | 8081 | Worker 状态页面 |
| History Server | 18080 | 历史应用日志 |
| Spark UI | 4040 | 运行中应用 Web UI |
| YARN RM | 8088 | YARN ResourceManager |
| ZooKeeper | 2181 | ZK 客户端端口 |
| Kafka | 9092 | Kafka Broker |

## 5. 版本兼容矩阵

| Spark 版本 | Java | Scala | Python | Hadoop | Hive |
|-----------|------|-------|--------|--------|------|
| 3.5.x | 8/11/17 | 2.12/2.13 | 3.8+ | 3.x | 3.1.x |
| 3.4.x | 8/11/17 | 2.12/2.13 | 3.7+ | 3.x | 3.1.x |
| 3.3.x | 8/11/17 | 2.12/2.13 | 3.7+ | 3.x | 3.1.x |

## 6. 目录规划

```
/opt/spark-3.5.5/              # Spark 安装目录
  ├── bin/                      # 可执行命令
  ├── sbin/                     # 集群管理脚本
  ├── conf/                     # 配置文件
  │   ├── spark-env.sh
  │   ├── spark-defaults.conf
  │   ├── workers
  │   └── log4j2.properties
  ├── jars/                     # Spark JAR 包
  ├── examples/                 # 示例程序
  └── python/                   # PySpark 库

/tmp/spark-<host>-logs/         # 运行日志
/tmp/spark-<host>-events/       # 事件日志
/tmp/spark-<host>-pids/         # PID 文件
```

## 7. 网络拓扑建议

### 7.1 单机部署

```
localhost (127.0.0.1)
  └── Master + Worker + History Server
```

### 7.2 小型集群（3 节点）

```
Node 1 (Master + Worker)    192.168.1.10
Node 2 (Worker)              192.168.1.11
Node 3 (Worker)              192.168.1.12
```

### 7.3 HA 集群（5 节点）

```
Master 1 + ZK               10.0.0.1
Master 2 + ZK               10.0.0.2
Worker 1 + ZK               10.0.0.3
Worker 2                    10.0.0.4
Worker 3                    10.0.0.5
```
