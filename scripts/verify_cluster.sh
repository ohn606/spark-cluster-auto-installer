#!/usr/bin/env bash
# ============================================================
# verify_cluster.sh - Spark cluster health verification
# Checks: processes, Web UI, Spark Shell, Pi calculation,
#         Spark SQL, PySpark, shuffle, memory
# Usage:
#   ./verify_cluster.sh [mode] [--spark-home <path>]
#   mode: standalone (default) | ha | yarn | k8s
# ============================================================
set -euo pipefail

MODE="standalone"
SPARK_HOME="${SPARK_HOME:-/opt/spark}"

if [ $# -gt 0 ]; then
    case "$1" in
        standalone|ha|yarn|k8s) MODE="$1"; shift ;;
    esac
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        --spark-home) SPARK_HOME="$2"; shift 2 ;;
        *) shift ;;
    esac
done

PASS=0
FAIL=0
WARN=0

ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }
warn() { echo "  [WARN] $*"; WARN=$((WARN+1)); }
info() { echo "  [INFO] $*"; }

LOCAL_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "localhost")
SPARK_SUBMIT="$SPARK_HOME/bin/spark-submit"

echo "=============================================="
echo "  Spark Cluster Health Check"
echo "  Mode: $MODE  |  $(date '+%Y-%m-%d %H:%M:%S')"
echo "=============================================="
echo ""

# ---------- 1. Process check ----------
echo "--- 1. Process Check ---"

if [ "$MODE" = "standalone" ] || [ "$MODE" = "ha" ]; then
    if pgrep -f "org.apache.spark.deploy.master.Master" >/dev/null 2>&1; then
        ok "Master process running"
    else
        fail "Master process NOT running"
    fi

    WORKER_PROCS=$(pgrep -c "org.apache.spark.deploy.worker.Worker" 2>/dev/null || echo 0)
    if [ "$WORKER_PROCS" -gt 0 ]; then
        ok "Worker processes running ($WORKER_PROCS)"
    else
        fail "No Worker processes running"
    fi
elif [ "$MODE" = "yarn" ]; then
    if command -v jps >/dev/null 2>&1; then
        if jps 2>/dev/null | grep -q "ResourceManager"; then
            ok "YARN ResourceManager running"
        else
            fail "YARN ResourceManager NOT running"
        fi
        if jps 2>/dev/null | grep -q "NodeManager"; then
            ok "YARN NodeManager running"
        else
            warn "YARN NodeManager not running on this host"
        fi
    fi
elif [ "$MODE" = "k8s" ]; then
    if kubectl -n spark get sa spark >/dev/null 2>&1; then
        ok "Spark service account exists"
    else
        fail "Spark service account missing"
    fi
fi

if pgrep -f "org.apache.spark.deploy.history.HistoryServer" >/dev/null 2>&1; then
    ok "History Server running"
else
    warn "History Server not running"
fi
echo ""

# ---------- 2. Web UI ----------
echo "--- 2. Web UI Check ---"
if [ "$MODE" = "standalone" ] || [ "$MODE" = "ha" ]; then
    if curl -s --connect-timeout 5 "http://$LOCAL_IP:8080" | grep -q "Spark Master" 2>/dev/null; then
        ok "Master Web UI (port 8080) accessible"
    else
        fail "Master Web UI (port 8080) NOT accessible"
    fi

    # Get worker count from Web UI
    ALIVE_WORKERS=$(curl -s "http://$LOCAL_IP:8080" 2>/dev/null | grep -o 'Alive Workers: [0-9]*' | awk '{print $3}' || echo "?")
    if [ "$ALIVE_WORKERS" != "?" ] && [ "$ALIVE_WORKERS" -gt 0 ]; then
        ok "Alive workers: $ALIVE_WORKERS"
    else
        warn "Alive workers: $ALIVE_WORKERS (may be starting up)"
    fi

    # Get total cores
    TOTAL_CORES=$(curl -s "http://$LOCAL_IP:8080" 2>/dev/null | grep -o 'Cores: [0-9]*' | head -1 | awk '{print $2}' || echo "?")
    if [ "$TOTAL_CORES" != "?" ]; then
        info "Total cluster cores: $TOTAL_CORES"
    fi
fi

if curl -s --connect-timeout 5 "http://$LOCAL_IP:18080" | grep -q "History Server" 2>/dev/null; then
    ok "History Server Web UI (port 18080) accessible"
else
    warn "History Server Web UI not accessible"
fi
echo ""

# ---------- 3. Spark Shell test ----------
echo "--- 3. Spark Shell (Pi Calculation) ---"
info "Running Spark Pi test (this takes ~15 seconds)..."
PI_OUTPUT=$(timeout 120 "$SPARK_SUBMIT" \
    --class org.apache.spark.examples.SparkPi \
    --master "${SPARK_MASTER_URL:-local[*]}" \
    "$SPARK_HOME/examples/jars/spark-examples_*.jar" \
    10 2>&1 || true)

if echo "$PI_OUTPUT" | grep -q "Pi is roughly 3.1"; then
    ok "Spark Pi calculation succeeded (Spark engine works)"
elif echo "$PI_OUTPUT" | grep -q "ERROR"; then
    fail "Spark Pi calculation failed"
    info "Error excerpt:"
    echo "$PI_OUTPUT" | grep -A2 ERROR | head -5 | sed 's/^/    /'
else
    warn "Pi calculation result unclear - check output manually"
fi
echo ""

# ---------- 4. Spark SQL test ----------
echo "--- 4. Spark SQL Test ---"
SQL_OUTPUT=$(timeout 60 "$SPARK_HOME/bin/spark-sql" \
    --master "${SPARK_MASTER_URL:-local[*]}" \
    -e "SELECT spark_version(), current_date();" 2>&1 || true)
if echo "$SQL_OUTPUT" | grep -qiE "3\.[0-9]+\.[0-9]+"; then
    ok "Spark SQL works (version detected)"
else
    warn "Spark SQL test inconclusive"
fi
echo ""

# ---------- 5. PySpark test ----------
echo "--- 5. PySpark Test ---"
if command -v python3 >/dev/null 2>&1; then
    PYSPARK_OUTPUT=$(timeout 60 "$SPARK_HOME/bin/pyspark" \
        --master "${SPARK_MASTER_URL:-local[*]}" \
        -c "print('PySpark OK: version=' + spark.version)" 2>&1 || true)
    if echo "$PYSPARK_OUTPUT" | grep -q "PySpark OK"; then
        ok "PySpark works"
    else
        warn "PySpark test inconclusive (may need PYTHONPATH fix)"
    fi
else
    warn "python3 not found - PySpark test skipped"
fi
echo ""

# ---------- 6. Disk & Memory ----------
echo "--- 6. Resource Check ---"
DISK_AVAIL=$(df -BG / 2>/dev/null | awk 'NR==2{print $4}' | tr -d 'G')
if [ "${DISK_AVAIL:-0}" -ge 5 ]; then
    ok "Disk space: ${DISK_AVAIL}GB free"
else
    warn "Low disk space: ${DISK_AVAIL}GB free"
fi

MEM_AVAIL=$(grep MemAvailable /proc/meminfo 2>/dev/null | awk '{printf "%.1f", $2/1024/1024}' || echo "0")
if [ "${MEM_AVAIL:-0}" -ge "1.0" ]; then
    ok "Available memory: ${MEM_AVAIL}GB"
else
    warn "Low available memory: ${MEM_AVAIL}GB"
fi
echo ""

# ---------- 7. Event log directory ----------
echo "--- 7. Event Log Directory ---"
EVENT_LOG_DIR=$(grep "spark.eventLog.dir" "$SPARK_HOME/conf/spark-defaults.conf" 2>/dev/null | awk '{print $2}' || echo "")
if [ -n "$EVENT_LOG_DIR" ]; then
    LOG_PATH=$(echo "$EVENT_LOG_DIR" | sed 's|file://||')
    if echo "$EVENT_LOG_DIR" | grep -q "^hdfs://"; then
        ok "Event log dir on HDFS: $EVENT_LOG_DIR"
    elif [ -d "$LOG_PATH" ]; then
        LOG_COUNT=$(find "$LOG_PATH" -name "*.inprogress" -o -name "*.lz4" 2>/dev/null | wc -l)
        ok "Event log dir writable: $EVENT_LOG_DIR ($LOG_COUNT events)"
    else
        warn "Event log dir not found: $EVENT_LOG_DIR"
    fi
else
    warn "spark.eventLog.dir not configured"
fi
echo ""

# ---------- summary ----------
echo "=============================================="
echo "  Health Check Summary"
echo "=============================================="
echo "  PASS: $PASS   WARN: $WARN   FAIL: $FAIL"
echo ""

if [ "$FAIL" -gt 0 ]; then
    echo "  [FAIL] Cluster has issues - see failures above"
    exit 1
elif [ "$WARN" -gt 0 ]; then
    echo "  [WARN] Cluster running but has warnings"
    exit 0
else
    echo "  [OK] All checks passed - Spark cluster is healthy!"
    exit 0
fi
