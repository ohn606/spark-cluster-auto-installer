# ============================================================
# spark-defaults.conf (HA mode) - High-availability configuration
# Used when --mode ha is specified. Multiple Master nodes with
# ZooKeeper-based leader election and automatic failover.
# Template variables:
#   {{ZK_QUORUM}}         - ZooKeeper quorum (zk1:2181,zk2:2181,zk3:2181)
#   {{ZK_SPARK_PATH}}     - ZooKeeper node path for Spark (/spark)
#   {{MASTER_HOSTS}}      - Comma-separated master host list
#   {{DRIVER_MEMORY}}    - Driver memory
#   {{EXECUTOR_MEMORY}}   - Executor memory
#   {{EXECUTOR_CORES}}   - Cores per executor
#   {{EVENT_LOG_DIR}}     - Event log directory
# ============================================================

# --- Master (HA: multiple masters behind ZooKeeper) ---
spark.master                     spark://{{MASTER_HOSTS}}
spark.deploy.recoveryMode        ZOOKEEPER
spark.deploy.zookeeper.url        {{ZK_QUORUM}}
spark.deploy.zookeeper.dir       {{ZK_SPARK_PATH}}
spark.deploy.recovery.zk.path     {{ZK_SPARK_PATH}}

# --- Worker ---
spark.worker.timeout             60
spark.worker.deathClockLimit      15
spark.network.timeout             300s

# --- Memory ---
spark.driver.memory              {{DRIVER_MEMORY}}
spark.driver.maxResultSize       2g
spark.executor.memory            {{EXECUTOR_MEMORY}}
spark.executor.memoryOverhead    {{EXECUTOR_MEMORY_OVERHEAD}}
spark.executor.cores             {{EXECUTOR_CORES}}
spark.executor.instances         4

# --- Serialization ---
spark.serializer                 org.apache.spark.serializer.KryoSerializer
spark.kryoserializer.buffer.max  256m

# --- Event logging ---
spark.eventLog.enabled           true
spark.eventLog.dir               {{EVENT_LOG_DIR}}
spark.eventLog.compress          true
spark.history.fs.logDirectory    {{EVENT_LOG_DIR}}
spark.history.ui.port            18080
spark.history.retainedApplications 50
spark.history.fs.cleaner.enabled true
spark.history.fs.cleaner.maxAge  7d

# --- HA-specific tuning ---
spark.worker.decommission.enabled true
spark.worker.decommission.timeout  60s
spark.deploy.recoveryScannerInitialDelay 1s
spark.deploy.recoveryScannerPeriod 5s

# --- SQL ---
spark.sql.warehouse.dir          {{SPARK_WAREHOUSE_DIR}}
spark.sql.shuffle.partitions     200
spark.sql.adaptive.enabled        true

# --- Network ---
spark.rpc.message.maxSize        256
spark.rpc.askTimeout             300s

# --- Python ---
spark.pyspark.python             {{PYTHON_BIN}}
spark.pyspark.driver.python     {{PYTHON_BIN}}
