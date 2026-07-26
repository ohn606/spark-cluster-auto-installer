#!/usr/bin/env bash
# ============================================================
# start_cluster.sh - Start Spark Standalone cluster
# Supports: standalone, standalone-ha, yarn, k8s
# Usage:
#   ./start_cluster.sh [mode] [options]
#   mode: standalone (default) | ha | yarn | k8s
# Options:
#   --spark-home <path>     SPARK_HOME (default: $SPARK_HOME or /opt/spark)
#   --master-hosts <list>   Comma-separated master hosts (HA mode)
#   --worker-list <file>    Worker list file (Standalone mode)
#   --hadoop-home <path>    HADOOP_HOME (YARN mode)
#   --k8s-master <url>       K8s API server URL (K8s mode)
#   --zk-quorum <list>       ZooKeeper quorum (HA mode)
# ============================================================
set -euo pipefail

# ---------- defaults ----------
MODE="standalone"
SPARK_HOME="${SPARK_HOME:-/opt/spark}"
MASTER_HOSTS=""
WORKER_LIST=""
HADOOP_HOME_VAL=""
K8S_MASTER_URL=""
ZK_QUORUM=""

# ---------- parse args ----------
if [ $# -gt 0 ]; then
    case "$1" in
        standalone|ha|yarn|k8s) MODE="$1"; shift ;;
    esac
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        --spark-home)    SPARK_HOME="$2"; shift 2 ;;
        --master-hosts) MASTER_HOSTS="$2"; shift 2 ;;
        --worker-list)  WORKER_LIST="$2"; shift 2 ;;
        --hadoop-home)  HADOOP_HOME_VAL="$2"; shift 2 ;;
        --k8s-master)   K8S_MASTER_URL="$2"; shift 2 ;;
        --zk-quorum)    ZK_QUORUM="$2"; shift 2 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

log()  { echo "[start] $*"; }
ok()   { echo "  [OK]  $*"; }
warn() { echo "  [WARN] $*"; }
fail() { echo "  [FAIL] $*"; }

# ---------- validate ----------
if [ ! -x "$SPARK_HOME/bin/spark-submit" ]; then
    fail "SPARK_HOME invalid: $SPARK_HOME/bin/spark-submit not found"
    fail "Set --spark-home or \$SPARK_HOME env var"
    exit 1
fi

export SPARK_HOME
SBIN="$SPARK_HOME/sbin"
CONF_DIR="$SPARK_HOME/conf"

log "Starting Spark cluster in $MODE mode..."
log "  SPARK_HOME: $SPARK_HOME"

# ---------- start_zookeeper (HA prerequisite) ----------
start_zookeeper() {
    if [ -z "$ZK_QUORUM" ]; then
        return 0
    fi
    # If ZK installed locally, start it
    if command -v zkServer >/dev/null 2>&1; then
        if ! zkServer status >/dev/null 2>&1; then
            log "Starting local ZooKeeper..."
            zkServer start
            ok "Local ZooKeeper started"
        else
            ok "ZooKeeper already running"
        fi
    elif [ -x /opt/zookeeper/bin/zkServer.sh ]; then
        if ! /opt/zookeeper/bin/zkServer.sh status >/dev/null 2>&1; then
            log "Starting local ZooKeeper..."
            /opt/zookeeper/bin/zkServer.sh start
            ok "Local ZooKeeper started"
        fi
    fi
}

# ---------- start_standalone ----------
start_standalone() {
    log "=== Standalone Mode ==="

    # 1. Start Master
    log "Starting Master..."
    "$SBIN/start-master.sh"
    sleep 3

    MASTER_PID=$(cat "$SPARK_HOME/conf/spark-master.pid" 2>/dev/null || \
                 pgrep -f "org.apache.spark.deploy.master.Master" | head -1)
    if [ -n "$MASTER_PID" ] && kill -0 "$MASTER_PID" 2>/dev/null; then
        ok "Master started (PID: $MASTER_PID)"
    else
        fail "Master failed to start"
        exit 1
    fi

    # 2. Start Workers
    if [ -n "$WORKER_LIST" ] && [ -f "$WORKER_LIST" ]; then
        cp "$WORKER_LIST" "$CONF_DIR/workers" 2>/dev/null || true
    fi

    log "Starting Workers..."
    "$SBIN/start-workers.sh"
    sleep 3

    # Count running workers
    WORKER_COUNT=$(pgrep -c "org.apache.spark.deploy.worker.Worker" 2>/dev/null || echo 0)
    if [ "$WORKER_COUNT" -gt 0 ]; then
        ok "Started $WORKER_COUNT Worker(s)"
    else
        warn "No workers started - check workers file and SSH"
    fi

    # 3. Start History Server
    start_history_server

    # 4. Show Web UI
    LOCAL_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "localhost")
    echo ""
    log "=== Spark Master Web UI ==="
    log "  Master:        http://$LOCAL_IP:8080"
    log "  History Server: http://$LOCAL_IP:18080"
}

# ---------- start_ha ----------
start_ha() {
    log "=== HA Mode (multiple Masters + ZooKeeper) ==="

    if [ -z "$MASTER_HOSTS" ]; then
        fail "HA mode requires --master-hosts (comma-separated master hostnames)"
        exit 1
    fi
    if [ -z "$ZK_QUORUM" ]; then
        fail "HA mode requires --zk-quorum"
        exit 1
    fi

    start_zookeeper

    IFS=',' read -ra MASTERS <<< "$MASTER_HOSTS"
    log "Starting ${#MASTERS[@]} Master(s)..."

    for master in "${MASTERS[@]}"; do
        log "  Starting Master on $master..."
        if [ "$master" = "$(hostname)" ] || [ "$master" = "localhost" ]; then
            "$SBIN/start-master.sh"
        else
            ssh "$master" "$SBIN/start-master.sh" 2>/dev/null || \
            "$SBIN/start-master.sh" -h "$master"
        fi
        sleep 2
    done

    # Start workers
    if [ -n "$WORKER_LIST" ] && [ -f "$WORKER_LIST" ]; then
        cp "$WORKER_LIST" "$CONF_DIR/workers" 2>/dev/null || true
    fi
    log "Starting Workers..."
    "$SBIN/start-workers.sh"
    sleep 3

    start_history_server

    ACTIVE_MASTER=$(curl -s "http://${MASTERS[0]}:8080" | grep -o 'Status: [A-Z]*' | head -1 | awk '{print $2}' 2>/dev/null || echo "unknown")
    echo ""
    log "=== HA Cluster Started ==="
    log "  Masters: ${MASTERS[@]/#/http://} (port 8080)"
    log "  ZooKeeper: $ZK_QUORUM"
    log "  Active leader: $ACTIVE_MASTER (auto-elected by ZK)"
    log "  Standby Masters will failover automatically"
}

# ---------- start_yarn ----------
start_yarn() {
    log "=== YARN Mode ==="

    if [ -z "$HADOOP_HOME_VAL" ]; then
        HADOOP_HOME_VAL="${HADOOP_HOME:-}"
    fi
    if [ -z "$HADOOP_HOME_VAL" ] || [ ! -x "$HADOOP_HOME_VAL/bin/yarn" ]; then
        fail "YARN mode requires HADOOP_HOME (--hadoop-home or env var)"
        fail "Use the hadoop-cluster-installer skill to install Hadoop first"
        exit 1
    fi

    export HADOOP_HOME="$HADOOP_HOME_VAL"
    export HADOOP_CONF_DIR="$HADOOP_HOME_VAL/etc/hadoop"
    export SPARK_DIST_CLASSPATH=$("$HADOOP_HOME/bin/hadoop" classpath)

    # Ensure YARN is running
    RM_UP=$(jps 2>/dev/null | grep -c "ResourceManager" || echo 0)
    if [ "$RM_UP" -eq 0 ]; then
        warn "ResourceManager not running locally"
        log "Starting YARN..."
        "$HADOOP_HOME/sbin/start-yarn.sh" 2>/dev/null || \
        warn "Could not start YARN - start it manually with start-yarn.sh"
        sleep 3
    else
        ok "ResourceManager already running"
    fi

    # History Server
    start_history_server

    echo ""
    log "=== YARN Mode Ready ==="
    log "  Submit jobs with: spark-submit --master yarn ..."
    log "  ResourceManager UI: http://$(hostname -I 2>/dev/null | awk '{print $1}' || echo localhost):8088"
    log "  Spark History:      http://$(hostname -I 2>/dev/null | awk '{print $1}' || echo localhost):18080"
}

# ---------- start_k8s ----------
start_k8s() {
    log "=== Kubernetes Mode ==="

    if ! command -v kubectl >/dev/null 2>&1; then
        fail "kubectl not found - install Kubernetes CLI first"
        exit 1
    fi

    if ! kubectl cluster-info >/dev/null 2>&1; then
        fail "Kubernetes cluster not reachable"
        exit 1
    fi

    K8S_NS="spark"
    log "Creating Spark namespace (if not exists)..."
    kubectl get ns "$K8S_NS" >/dev/null 2>&1 || \
    kubectl create ns "$K8S_NS"
    ok "Namespace: $K8S_NS"

    # Create service account and RBAC
    log "Creating Spark service account and RBAC..."
    kubectl -n "$K8S_NS" apply -f - <<'EOF' 2>/dev/null
apiVersion: v1
kind: ServiceAccount
metadata:
  name: spark
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: spark-role
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: edit
subjects:
  - kind: ServiceAccount
    name: spark
    namespace: spark
EOF
    ok "RBAC configured"

    # Start History Server on K8s (optional)
    start_history_server

    echo ""
    log "=== K8s Mode Ready ==="
    log "  Submit jobs with:"
    log "    spark-submit --master k8s://<api-server-url> \\"
    log "      --conf spark.kubernetes.namespace=spark \\"
    log "      --conf spark.kubernetes.authenticate.driver.serviceAccountName=spark \\"
    log "      <your-app.jar>"
}

# ---------- start_history_server ----------
start_history_server() {
    log "Starting History Server..."
    if pgrep -f "org.apache.spark.deploy.history.HistoryServer" >/dev/null 2>&1; then
        ok "History Server already running"
        return 0
    fi
    "$SBIN/start-history-server.sh" 2>/dev/null && ok "History Server started" || \
    warn "History Server failed to start (check spark.eventLog.dir)"
}

# ---------- execute ----------
case "$MODE" in
    standalone) start_standalone ;;
    ha)         start_ha ;;
    yarn)       start_yarn ;;
    k8s)        start_k8s ;;
    *)          fail "Unknown mode: $MODE"; exit 1 ;;
esac

echo ""
log "Cluster startup complete!"
log "Run verify_cluster.sh to check health."
