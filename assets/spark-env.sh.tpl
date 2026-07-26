#!/usr/bin/env bash

# ============================================================
# spark-env.sh - Spark Standalone environment configuration
# Template variables (rendered by spark_installer.py):
#   {{JAVA_HOME}}           - JDK installation path
#   {{SPARK_MASTER_HOST}}   - Master node hostname or IP
#   {{SPARK_WORKER_CORES}}  - Cores per worker (auto-detected if empty)
#   {{SPARK_WORKER_MEMORY}} - Memory per worker (auto-detected if empty)
#   {{SPARK_WORKER_INSTANCES}} - Worker processes per node
#   {{SPARK_DAEMON_MEMORY}} - Daemon JVM memory
#   {{EVENT_LOG_DIR}}       - Spark event log directory (local or HDFS)
#   {{HADOOP_HOME}}         - Hadoop home (YARN mode only)
#   {{SPARK_LOG_DIR}}       - Log directory
# ============================================================

# --- Java ---
export JAVA_HOME="{{JAVA_HOME}}"

# --- Standalone Master ---
export SPARK_MASTER_HOST="{{SPARK_MASTER_HOST}}"
export SPARK_MASTER_PORT=7077
export SPARK_MASTER_WEBUI_PORT=8080

# --- Standalone Workers ---
# Cores per worker: leave empty to use all available cores
export SPARK_WORKER_CORES={{SPARK_WORKER_CORES}}

# Memory per worker: leave empty to use (total_ram - 1GB)
# Format: number + unit, e.g. 4g, 512m
export SPARK_WORKER_MEMORY={{SPARK_WORKER_MEMORY}}

# Number of worker instances per node (default: 1)
export SPARK_WORKER_INSTANCES={{SPARK_WORKER_INSTANCES}}

export SPARK_WORKER_PORT=0          # 0 = random port
export SPARK_WORKER_WEBUI_PORT=8081

# --- Daemon memory (Master, Worker, History Server) ---
export SPARK_DAEMON_MEMORY="{{SPARK_DAEMON_MEMORY}}"
export SPARK_DAEMON_JAVA_OPTS="-Xms{{SPARK_DAEMON_MEMORY}} -Xmx{{SPARK_DAEMON_MEMORY}}"

# --- History Server ---
export SPARK_HISTORY_OPTS="-Dspark.history.fs.logDirectory={{EVENT_LOG_DIR}} -Dspark.history.ui.port=18080 -Dspark.history.retainedApplications=50 -Dspark.history.fs.cleaner.enabled=true -Dspark.history.fs.cleaner.interval=1d -Dspark.history.fs.cleaner.maxAge=7d"

# --- Log directory ---
export SPARK_LOG_DIR="{{SPARK_LOG_DIR}}"

# --- PID directory ---
export SPARK_PID_DIR="/tmp/spark-{{SPARK_MASTER_HOST}}-pids"

# --- Hadoop integration (YARN mode) ---
# Set these when running Spark on YARN
{{#HADOOP_INTEGRATED}}
export HADOOP_HOME="{{HADOOP_HOME}}"
export HADOOP_CONF_DIR="{{HADOOP_HOME}}/etc/hadoop"
export YARN_CONF_DIR="{{HADOOP_HOME}}/etc/hadoop"
export SPARK_DIST_CLASSPATH=$("{{HADOOP_HOME}}/bin/hadoop" classpath)
{{/HADOOP_INTEGRATED}}

# --- Python / PySpark ---
export PYSPARK_PYTHON="{{PYTHON_BIN}}"
export PYSPARK_DRIVER_PYTHON="{{PYTHON_BIN}}"
export PYTHONPATH="{{SPARK_HOME}}/python:{{SPARK_HOME}}/python/lib/py4j-*-src.zip:$PYTHONPATH"

# --- Scala ---
# export SCALA_HOME="/usr/local/scala"

# --- Shuffle service (optional, improves stability) ---
# export SPARK_DAEMON_CLASSPATH+="$SPARK_HOME/extra/spark-3.5.5-yarn-shuffle.jar"
