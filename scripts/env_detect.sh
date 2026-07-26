#!/usr/bin/env bash
# ============================================================
# env_detect.sh - Spark environment detection
# Detects: OS, hardware, Java, Scala, Python, SSH, network,
#           Hadoop, existing Spark, Docker, Kubernetes
# Usage: ./env_detect.sh [output_file]
# If output_file is given, write JSON; otherwise print to stdout.
# Exit codes: 0 = OK (warnings allowed), 1 = blocking error
# ============================================================
set -euo pipefail

OUTPUT_FILE="${1:-}"

# ---------- helpers ----------
log()   { echo "[$(date +'%H:%M:%S')] $*"; }
ok()    { echo "  [OK]   $*"; }
warn()  { echo "  [WARN] $*"; }
fail()  { echo "  [FAIL] $*"; }

HAS_ERROR=0
HAS_WARN=0

check() {
    if "$@" >/dev/null 2>&1; then
        return 0
    else
        return 1
    fi
}

# ---------- OS detection ----------
detect_os() {
    log "=== Operating System ==="
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        OS_ID="${ID:-unknown}"
        OS_VER="${VERSION_ID:-unknown}"
        OS_PRETTY="${PRETTY_NAME:-unknown}"
        ok "Distribution: $OS_PRETTY"
    else
        # WSL or macOS
        if grep -qi microsoft /proc/version 2>/dev/null; then
            OS_ID="wsl"
            OS_VER="$(uname -r)"
            warn "Running inside WSL2 - Spark works but systemd may be unavailable"
        else
            OS_ID="$(uname -s)"
            OS_VER="$(uname -r)"
            warn "Unknown Linux distribution (no /etc/os-release)"
        fi
    fi

    ARCH="$(uname -m)"
    ok "Architecture: $ARCH"

    if [ "$ARCH" = "aarch64" ]; then
        warn "ARM64 detected - download the aarch64 Spark build"
    fi

    echo "  export _OS_ID=\"$OS_ID\""
    echo "  export _OS_VER=\"$OS_VER\""
    echo "  export _ARCH=\"$ARCH\""
}

# ---------- Hardware ----------
detect_hardware() {
    log "=== Hardware Resources ==="
    CPU_CORES=$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 1)
    TOTAL_MEM_KB=$(grep MemTotal /proc/meminfo 2>/dev/null | awk '{print $2}' || echo 0)
    TOTAL_MEM_GB=$((TOTAL_MEM_KB / 1024 / 1024))
    AVAILABLE_MEM_KB=$(grep MemAvailable /proc/meminfo 2>/dev/null | awk '{print $2}' || echo 0)
    AVAILABLE_MEM_GB=$((AVAILABLE_MEM_KB / 1024 / 1024))

    ok "CPU cores: $CPU_CORES"
    ok "Total memory: ${TOTAL_MEM_GB} GB"
    ok "Available memory: ${AVAILABLE_MEM_GB} GB"

    if [ "$CPU_CORES" -lt 2 ]; then
        warn "Less than 2 CPU cores - Spark will be slow"
        HAS_WARN=1
    fi

    if [ "$TOTAL_MEM_GB" -lt 2 ]; then
        warn "Less than 2GB RAM - not enough for Spark"
        HAS_WARN=1
    fi

    # Disk space
    if [ -f /etc/os-release ]; then
        DISK_AVAIL=$(df -BG / 2>/dev/null | awk 'NR==2{print $4}' | tr -d 'G')
        ok "Available disk on /: ${DISK_AVAIL} GB"
        if [ "$DISK_AVAIL" -lt 5 ]; then
            warn "Less than 5GB free disk space"
            HAS_WARN=1
        fi
    fi

    echo "  export _CPU_CORES=$CPU_CORES"
    echo "  export _TOTAL_MEM_GB=$TOTAL_MEM_GB"
    echo "  export _AVAIL_MEM_GB=$AVAILABLE_MEM_GB"
}

# ---------- Java ----------
detect_java() {
    log "=== Java ==="
    if command -v java >/dev/null 2>&1; then
        JAVA_VER=$(java -version 2>&1 | head -1 | awk -F\" '{print $2}')
        JAVA_MAJOR=$(echo "$JAVA_VER" | awk -F. '{if($1=="1") print $2; else print $1}')
        ok "Java found: $JAVA_VER"

        if [ "$JAVA_MAJOR" -lt 8 ] 2>/dev/null; then
            fail "Java < 8 is too old for Spark 3.5"
            HAS_ERROR=1
        elif [ "$JAVA_MAJOR" -eq 8 ]; then
            warn "Java 8 works but Java 11/17 recommended for Spark 3.5"
        else
            ok "Java $JAVA_MAJOR is compatible with Spark 3.5"
        fi

        JAVA_HOME_CMD=$(java -XshowSettings:properties -version 2>&1 | grep 'java.home' | awk '{print $3}')
        echo "  export _JAVA_HOME=\"$JAVA_HOME_CMD\""
        echo "  export _JAVA_MAJOR=$JAVA_MAJOR"
    else
        warn "Java not found - will install JDK 17"
        echo "  export _JAVA_HOME=\"\""
        echo "  export _JAVA_MAJOR=0"
        HAS_WARN=1
    fi
}

# ---------- Scala ----------
detect_scala() {
    log "=== Scala ==="
    if command -v scala >/dev/null 2>&1; then
        SCALA_VER=$(scala -version 2>&1 | head -1 | awk '{print $NF}')
        ok "Scala found: $SCALA_VER"
        SCALA_MAJOR=$(echo "$SCALA_VER" | cut -d. -f1,2)
        if [ "$SCALA_MAJOR" != "2.12" ] && [ "$SCALA_MAJOR" != "2.13" ]; then
            warn "Scala $SCALA_MAJOR - Spark 3.5 needs 2.12 or 2.13"
            HAS_WARN=1
        fi
        echo "  export _SCALA_VER=\"$SCALA_VER\""
    else
        warn "Scala not found (optional for running Spark, needed for dev)"
        echo "  export _SCALA_VER=\"\""
    fi
}

# ---------- Python ----------
detect_python() {
    log "=== Python / PySpark ==="
    for PY in python3 python; do
        if command -v "$PY" >/dev/null 2>&1; then
            PY_VER=$("$PY" -c 'import sys;print(".".join(map(str,sys.version_info[:3])))' 2>/dev/null)
            if [ -n "$PY_VER" ]; then
                PY_MAJOR=$(echo "$PY_VER" | cut -d. -f1)
                PY_MINOR=$(echo "$PY_VER" | cut -d. -f2)
                if [ "$PY_MAJOR" -ge 3 ] && [ "$PY_MINOR" -ge 8 ]; then
                    ok "Python $PY_VER ($PY) - compatible with PySpark 3.5"
                    PY_BIN=$(command -v "$PY")
                    echo "  export _PYTHON_BIN=\"$PY_BIN\""
                    echo "  export _PYTHON_VER=\"$PY_VER\""
                    return
                else
                    warn "Python $PY_VER is too old (need 3.8+)"
                    HAS_WARN=1
                fi
            fi
        fi
    done
    warn "Python 3.8+ not found - PySpark will not work"
    echo "  export _PYTHON_BIN=\"\""
    echo "  export _PYTHON_VER=\"\""
    HAS_WARN=1
}

# ---------- SSH ----------
detect_ssh() {
    log "=== SSH ==="
    if command -v sshd >/dev/null 2>&1 || [ -d /etc/ssh ]; then
        ok "SSH server detected"
    else
        warn "SSH server not detected - needed for multi-node"
        echo "  export _SSH_OK=0"
        HAS_WARN=1
        return
    fi

    if check ssh localhost exit; then
        ok "Local SSH login works"
    else
        warn "Cannot SSH to localhost - need to enable sshd"
    fi

    if [ -f ~/.ssh/id_rsa ] || [ -f ~/.ssh/id_ed25519 ]; then
        ok "SSH keypair exists"
    else
        warn "No SSH keypair - will generate during setup"
    fi
    echo "  export _SSH_OK=1"
}

# ---------- Network ----------
detect_network() {
    log "=== Network ==="
    HOSTNAME_VAL=$(hostname 2>/dev/null || echo unknown)
    ok "Hostname: $HOSTNAME_VAL"

    if [ -f /etc/os-release ]; then
        LOCAL_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "")
    else
        LOCAL_IP=""
    fi

    if [ -z "$LOCAL_IP" ]; then
        LOCAL_IP=$(ip route get 1 2>/dev/null | awk '{print $7;exit}' || echo "127.0.0.1")
    fi
    ok "Primary IP: $LOCAL_IP"

    # /etc/hosts check
    if grep -q "$HOSTNAME_VAL" /etc/hosts 2>/dev/null; then
        ok "Hostname is in /etc/hosts"
    else
        warn "Hostname not in /etc/hosts - cluster communication may fail"
        HAS_WARN=1
    fi

    echo "  export _HOSTNAME=\"$HOSTNAME_VAL\""
    echo "  export _LOCAL_IP=\"$LOCAL_IP\""
}

# ---------- Hadoop ----------
detect_hadoop() {
    log "=== Hadoop (YARN mode prerequisite) ==="
    if [ -n "${HADOOP_HOME:-}" ] && [ -x "$HADOOP_HOME/bin/hadoop" ]; then
        HADOOP_VER=$("$HADOOP_HOME/bin/hadoop" version 2>/dev/null | head -1 | awk '{print $2}')
        ok "Hadoop found: $HADOOP_VER (HADOOP_HOME=$HADOOP_HOME)"
        HADOOP_MAJOR=$(echo "$HADOOP_VER" | cut -d. -f1)
        if [ "$HADOOP_MAJOR" -ge 3 ]; then
            ok "Hadoop $HADOOP_MAJOR.x compatible with Spark 3.5 YARN"
        else
            warn "Hadoop 2.x - Spark 3.5 prefers Hadoop 3.x"
            HAS_WARN=1
        fi
        echo "  export _HADOOP_HOME=\"$HADOOP_HOME\""
        echo "  export _HADOOP_VER=\"$HADOOP_VER\""
    else
        warn "Hadoop not found - YARN mode unavailable (Standalone still works)"
        echo "  export _HADOOP_HOME=\"\""
        echo "  export _HADOOP_VER=\"\""
    fi
}

# ---------- Existing Spark ----------
detect_spark() {
    log "=== Existing Spark ==="
    if [ -n "${SPARK_HOME:-}" ] && [ -x "$SPARK_HOME/bin/spark-submit" ]; then
        SPARK_VER=$("$SPARK_HOME/bin/spark-submit" --version 2>&1 | grep version | head -1 | awk '{print $NF}' || echo "unknown")
        warn "Spark already installed: $SPARK_VER at $SPARK_HOME"
        echo "  export _SPARK_HOME=\"$SPARK_HOME\""
        echo "  export _SPARK_VER=\"$SPARK_VER\""
    else
        ok "No existing Spark installation"
        echo "  export _SPARK_HOME=\"\""
        echo "  export _SPARK_VER=\"\""
    fi
}

# ---------- Docker / K8s ----------
detect_containers() {
    log "=== Docker / Kubernetes (K8s mode) ==="
    if command -v docker >/dev/null 2>&1; then
        ok "Docker found: $(docker --version 2>/dev/null)"
        echo "  export _DOCKER_OK=1"
    else
        warn "Docker not found - K8s mode needs it to build Spark images"
        echo "  export _DOCKER_OK=0"
    fi

    if command -v kubectl >/dev/null 2>&1; then
        K8S_OK=$(kubectl cluster-info >/dev/null 2>&1 && echo 1 || echo 0)
        if [ "$K8S_OK" = "1" ]; then
            ok "Kubernetes cluster reachable"
        else
            warn "kubectl found but cluster unreachable"
        fi
        echo "  export _K8S_OK=$K8S_OK"
    else
        warn "kubectl not found - K8s mode unavailable"
        echo "  export _K8S_OK=0"
    fi
}

# ---------- main ----------
echo "=============================================="
echo "  Spark Environment Detection Report"
echo "  $(date '+%Y-%m-%d %H:%M:%S')"
echo "=============================================="

detect_os
detect_hardware
detect_java
detect_scala
detect_python
detect_ssh
detect_network
detect_hadoop
detect_spark
detect_containers

echo ""
echo "=============================================="
if [ "$HAS_ERROR" -eq 1 ]; then
    fail "Blocking errors detected - fix before installing Spark"
    exit 1
elif [ "$HAS_WARN" -eq 1 ]; then
    warn "Warnings detected - review above. Spark may still install."
    exit 0
else
    ok "All checks passed - ready to install Spark!"
    exit 0
fi
