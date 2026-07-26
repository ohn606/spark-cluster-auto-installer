# Spark 配置参数参考

## 1. spark-env.sh 关键参数

### 1.1 Master 相关

| 参数 | 默认值 | 说明 |
|------|--------|------|
| `SPARK_MASTER_HOST` | - | Master 节点主机名/IP（必须设置） |
| `SPARK_MASTER_PORT` | 7077 | Master RPC 端口 |
| `SPARK_MASTER_WEBUI_PORT` | 8080 | Master Web UI 端口 |
| `SPARK_DAEMON_MEMORY` | 1g | Master/Worker 守护进程内存 |

### 1.2 Worker 相关

| 参数 | 默认值 | 说明 |
|------|--------|------|
| `SPARK_WORKER_CORES` | 全部 | Worker 使用的 CPU 核心数 |
| `SPARK_WORKER_MEMORY` | 物理内存 - 1G | Worker 可用内存 |
| `SPARK_WORKER_INSTANCES` | 1 | 每台机器 Worker 进程数 |
| `SPARK_WORKER_PORT` | 0 (随机) | Worker RPC 端口 |
| `SPARK_WORKER_WEBUI_PORT` | 8081 | Worker Web UI 端口 |

### 1.3 内存调优公式

```bash
# 计算 Worker 内存（预留 1-2GB 给操作系统）
TOTAL_RAM_GB=$(free -g | awk '/^Mem:/{print $2}')
SPARK_WORKER_MEMORY="${TOTAL_RAM_GB}g"

# 多 Worker 场景：每个 Worker 分配的内存
WORKER_MEM_PER_INSTANCE=$((TOTAL_RAM_GB / WORKER_INSTANCES - 1))
```

### 1.4 History Server

| 参数 | 默认值 | 说明 |
|------|--------|------|
| `spark.history.fs.logDirectory` | - | 事件日志目录 |
| `spark.history.ui.port` | 18080 | History Server 端口 |
| `spark.history.retainedApplications` | 50 | 保留的应用数量 |
| `spark.history.fs.cleaner.enabled` | false | 自动清理过期日志 |
| `spark.history.fs.cleaner.maxAge` | 7d | 日志最大保留时间 |

## 2. spark-defaults.conf 关键参数

### 2.1 资源分配

| 参数 | 推荐值 | 说明 |
|------|--------|------|
| `spark.driver.memory` | 1g-4g | Driver 内存 |
| `spark.driver.maxResultSize` | 2g | 收集到 Driver 的最大数据量 |
| `spark.executor.memory` | 1g-8g | 每个 Executor 内存 |
| `spark.executor.memoryOverhead` | executor_mem × 0.2 | 堆外内存 |
| `spark.executor.cores` | 2-4 | 每个 Executor 核心数 |
| `spark.executor.instances` | 2-64 | Executor 实例数 |

### 2.2 序列化

| 参数 | 推荐值 | 说明 |
|------|--------|------|
| `spark.serializer` | KryoSerializer | 使用 Kryo 序列化（比 Java 快 10x） |
| `spark.kryoserializer.buffer.max` | 256m | Kryo 缓冲区最大值 |

### 2.3 Shuffle 调优

| 参数 | 默认值 | 推荐值 | 说明 |
|------|--------|--------|------|
| `spark.shuffle.compress` | true | true | 压缩 shuffle 输出 |
| `spark.shuffle.io.maxRetries` | 3 | 10 | 重试次数 |
| `spark.shuffle.io.retryWait` | 5s | 5s | 重试等待 |
| `spark.reducer.maxBlocksInFlight` | 48 | 48 | 并行获取块数 |
| `spark.shuffle.service.enabled` | false | true | 外部 Shuffle 服务（需单独启动） |

### 2.4 SQL 调优

| 参数 | 默认值 | 推荐值 | 说明 |
|------|--------|--------|------|
| `spark.sql.shuffle.partitions` | 200 | 200-1000 | Shuffle 分区数 |
| `spark.sql.adaptive.enabled` | false | true | AQE 自适应执行 |
| `spark.sql.adaptive.coalescePartitions.enabled` | true | true | 自动合并小分区 |
| `spark.sql.adaptive.skewJoin.enabled` | false | true | 倾斜 Join 优化 |
| `spark.sql.autoBroadcastJoinThreshold` | 10MB | 10-100MB | 广播 Join 阈值 |
| `spark.sql.files.maxPartitionBytes` | 128MB | 128-256MB | 单分区最大读取 |

### 2.5 动态分配

| 参数 | 默认值 | 推荐值 | 说明 |
|------|--------|--------|------|
| `spark.dynamicAllocation.enabled` | false | true | 动态 Executor 分配 |
| `spark.dynamicAllocation.minExecutors` | 0 | 2 | 最小 Executor 数 |
| `spark.dynamicAllocation.maxExecutors` | 64 | 64-256 | 最大 Executor 数 |
| `spark.dynamicAllocation.initialExecutors` | 4 | 4-8 | 初始 Executor 数 |
| `spark.dynamicAllocation.executorIdleTimeout` | 60s | 60-300s | 空闲超时 |

> **注意**: 动态分配需要启用 External Shuffle Service。

### 2.6 YARN 专用参数

| 参数 | 说明 |
|------|------|
| `spark.yarn.jars` | Spark JAR 在 HDFS 的路径，避免每次上传 |
| `spark.yarn.am.memory` | ApplicationMaster 内存 |
| `spark.yarn.am.cores` | ApplicationMaster 核心数 |
| `spark.yarn.queue` | YARN 队列名 |
| `spark.yarn.maxAppAttempts` | 最大重试次数 |

### 2.7 Kubernetes 专用参数

| 参数 | 说明 |
|------|------|
| `spark.kubernetes.container.image` | Spark 容器镜像 |
| `spark.kubernetes.namespace` | K8s 命名空间 |
| `spark.kubernetes.authenticate.driver.serviceAccountName` | ServiceAccount |
| `spark.kubernetes.executor.request.cores` | Executor CPU 请求 |
| `spark.kubernetes.executor.limit.cores` | Executor CPU 上限 |

## 3. HA 专用参数

| 参数 | 说明 |
|------|------|
| `spark.deploy.recoveryMode` | 设为 ZOOKEEPER |
| `spark.deploy.zookeeper.url` | ZK 集群地址 |
| `spark.deploy.zookeeper.dir` | ZK 中存储 Spark 状态的路径 |
| `spark.worker.timeout` | Worker 超时时间（秒），超时后被认为挂掉 |

## 4. 日志参数

### log4j2.properties

| 配置 | 说明 |
|------|------|
| `rootLogger.level` | 根日志级别 (INFO/WARN/ERROR/DEBUG) |
| `logger.spark.scheduler.level` | 调度器日志 |
| `logger.spark.storage.level` | 存储日志（设为 WARN 减少噪音） |
| `logger.spark.network.level` | 网络日志（设为 WARN） |

## 5. 常用 spark-submit 参数

```bash
spark-submit \
  --master spark://master:7077 \           # 集群地址
  --deploy-mode cluster \                   # 部署模式 (client/cluster)
  --driver-memory 4g \                      # Driver 内存
  --executor-memory 8g \                    # Executor 内存
  --executor-cores 4 \                      # Executor 核心数
  --num-executors 10 \                      # Executor 数量
  --conf spark.sql.shuffle.partitions=500 \ # Shuffle 分区数
  --conf spark.sql.adaptive.enabled=true \  # 自适应执行
  --conf spark.serializer=org.apache.spark.serializer.KryoSerializer \
  --class com.example.MyApp \
  /path/to/app.jar \
  arg1 arg2
```

## 6. 性能调优清单

- [ ] 启用 Kryo 序列化
- [ ] 调整 shuffle 分区数（`spark.sql.shuffle.partitions`）
- [ ] 启用 AQE 自适应执行
- [ ] 配置合理的 Executor 内存和核心数
- [ ] 启用动态分配（配合 External Shuffle Service）
- [ ] 设置 `spark.driver.maxResultSize` 防止 OOM
- [ ] 启用事件日志记录
- [ ] 配置 History Server
- [ ] 调整网络超时参数
- [ ] 压缩 shuffle 数据
