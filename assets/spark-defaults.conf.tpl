# ============================================================
# spark-defaults.conf - Spark default configuration
# Template variables (rendered by spark_installer.py):
#   {{SPARK_MASTER_URL}}  - Master URL (spark://host:7077 / yarn / k8s://...)
#   {{DRIVER_MEMORY}}    - Driver memory
#   {{EXECUTOR_MEMORY}}  - Executor memory
#   {{EXECUTOR_CORES}}   - Cores per executor
#   {{EXECUTOR_INSTANCES}} - Default executor count
#   {{EVENT_LOG_DIR}}     - Event log directory
#   {{SPARK_WAREHOUSE_DIR}} - Hive warehouse directory
#   {{HADOOP_HOME}}       - Hadoop home (YARN mode)
# ============================================================

# --- Master ---
spark.master                     {{SPARK_MASTER_URL}}

# --- Memory ---
spark.driver.memory              {{DRIVER_MEMORY}}
spark.driver.maxResultSize       2g
spark.executor.memory            {{EXECUTOR_MEMORY}}
spark.executor.memoryOverhead    {{EXECUTOR_MEMORY_OVERHEAD}}
spark.executor.cores             {{EXECUTOR_CORES}}
spark.executor.instances         {{EXECUTOR_INSTANCES}}

# --- Serialization ---
spark.serializer                 org.apache.spark.serializer.KryoSerializer
spark.kryoserializer.buffer.max  256m

# --- Event logging & History ---
spark.eventLog.enabled           true
spark.eventLog.dir               {{EVENT_LOG_DIR}}
spark.eventLog.compress         true
spark.history.fs.logDirectory    {{EVENT_LOG_DIR}}
spark.history.ui.port            18080
spark.history.retainedApplications 50
spark.history.fs.cleaner.enabled true
spark.history.fs.cleaner.interval 1d
spark.history.fs.cleaner.maxAge  7d
spark.ui.retainedJobs            200
spark.ui.retainedStages          500
spark.ui.retainedTasks           1000

# --- Shuffle ---
spark.shuffle.service.enabled    false
spark.shuffle.compress           true
spark.shuffle.io.maxRetries      10
spark.shuffle.io.retryWait       5s
spark.shuffle.io.numConnectionPerPeer 4
spark.reducer.maxBlocksInFlight  48
spark.reducer.maxReqsInFlight    32
spark.reducer.maxBlocksInFlightPerAddress 5

# --- SQL / Hive ---
spark.sql.warehouse.dir          {{SPARK_WAREHOUSE_DIR}}
spark.sql.shuffle.partitions     200
spark.sql.adaptive.enabled        true
spark.sql.adaptive.coalescePartitions.enabled true
spark.sql.adaptive.skewJoin.enabled true
spark.sql.adaptive.advisoryPartitionSizeInBytes 64m
spark.sql.broadcastTimeout       600
spark.sql.autoBroadcastJoinThreshold 10485760
spark.sql.files.maxPartitionBytes 134217728

# --- Python / PySpark ---
spark.python.profile             false
spark.python.worker.reuse        true
spark.pyspark.python             {{PYTHON_BIN}}
spark.pyspark.driver.python     {{PYTHON_BIN}}

# --- Dynamic allocation (requires shuffle service) ---
spark.dynamicAllocation.enabled  false
spark.dynamicAllocation.minExecutors 0
spark.dynamicAllocation.maxExecutors 64
spark.dynamicAllocation.initialExecutors 4
spark.dynamicAllocation.executorIdleTimeout 60s
spark.dynamicAllocation.cachedExecutorIdleTimeout 300s
spark.dynamicAllocation.schedulerBacklogTimeout 5s

# --- Network / RPC ---
spark.rpc.message.maxSize        256
spark.rpc.askTimeout             300s
spark.rpc.lookupTimeout          240s
spark.network.timeout            300s

# --- Speculative execution ---
spark.speculation               false

{{#YARN_MODE}}
# --- YARN-specific ---
spark.yarn.jars                 {{SPARK_HOME}}/jars
spark.yarn.am.memory            2g
spark.yarn.am.cores             2
spark.yarn.historyServer.address {{SPARK_MASTER_HOST}}:18080
spark.yarn.queue                default
spark.yarn.appMasterEnv.HADOOP_CONF_DIR {{HADOOP_HOME}}/etc/hadoop
spark.yarn.appMasterEnv.HADOOP_HDFS_HOME {{HADOOP_HOME}}
spark.yarn.maxAppAttempts        2
spark.yarn.submit.waitAppCompletion true
{{/YARN_MODE}}

{{#K8S_MODE}}
# --- Kubernetes-specific ---
spark.kubernetes.authenticate.driver.serviceAccountName spark
spark.kubernetes.container.image {{SPARK_IMAGE}}
spark.kubernetes.container.image.pullPolicy IfNotPresent
spark.kubernetes.namespace       spark
spark.kubernetes.executor.request.cores {{EXECUTOR_CORES}}
spark.kubernetes.executor.limit.cores {{EXECUTOR_CORES}}
spark.kubernetes.executor.memory {{EXECUTOR_MEMORY}}
spark.kubernetes.executor.memoryOverhead {{EXECUTOR_MEMORY_OVERHEAD}}
spark.kubernetes.driver.memory {{DRIVER_MEMORY}}
spark.kubernetes.authenticate.submission.caCertFile {{K8S_CA_CERT}}
{{/K8S_MODE}}
