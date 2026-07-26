#!/usr/bin/env bash
# ============================================================
# deploy_remote.sh - Deploy Spark to remote worker nodes via SSH
# Usage:
#   ./deploy_remote.sh <spark_home> <worker_list_file> [ssh_user] [remote_base]
#   spark_home       - Local SPARK_HOME path
#   worker_list_file - File containing worker hostnames (one per line)
#   ssh_user         - SSH username (default: current user)
#   remote_base      - Remote base directory (default: same as local)
# Example:
#   ./deploy_remote.sh /opt/spark workers.txt hadoop /opt
# ============================================================
set -euo pipefail

SPARK_HOME_LOCAL="${1:?Usage: deploy_remote.sh <spark_home> <worker_list> [ssh_user] [remote_base]}"
WORKER_LIST_FILE="${2:?Worker list file required}"
SSH_USER="${3:-$(whoami)}"
REMOTE_BASE="${4:-$(dirname "$SPARK_HOME_LOCAL")}"

log()  { echo "[deploy] $*"; }
ok()   { echo "  [OK]  $*"; }
fail() { echo "  [FAIL] $*"; }

# Read worker list (skip comments and blank lines)
WORKERS=()
while IFS= read -r line || [ -n "$line" ]; do
    line=$(echo "$line" | tr -d '[:space:]')
    [[ "$line" =~ ^# ]] && continue
    [ -z "$line" ] && continue
    WORKERS+=("$line")
done < "$WORKER_LIST_FILE"

if [ ${#WORKERS[@]} -eq 0 ]; then
    fail "No workers in list file: $WORKER_LIST_FILE"
    exit 1
fi

log "Deploying Spark to ${#WORKERS[@]} worker(s):"
for w in "${WORKERS[@]}"; do echo "  - $w"; done
echo ""

# Spark directory name (basename of SPARK_HOME)
SPARK_DIR_NAME=$(basename "$SPARK_HOME_LOCAL")
REMOTE_SPARK_HOME="$REMOTE_BASE/$SPARK_DIR_NAME"

# ---------- per-worker deployment ----------
deploy_worker() {
    local worker="$1"
    log "=== Deploying to $worker ==="

    # 1. Test SSH connectivity
    if ! ssh -o BatchMode=yes -o ConnectTimeout=10 "${SSH_USER}@${worker}" "echo ok" >/dev/null 2>&1; then
        fail "Cannot SSH to ${SSH_USER}@${worker}"
        return 1
    fi
    ok "SSH connection OK"

    # 2. Create remote directories
    ssh "${SSH_USER}@${worker}" "
        mkdir -p '$REMOTE_BASE'
        mkdir -p /tmp/spark-$worker-logs
        mkdir -p /tmp/spark-$worker-events
        mkdir -p /tmp/spark-$worker-pids
    " 2>/dev/null
    ok "Remote directories created"

    # 3. Check if Spark already exists remotely; if not, rsync
    REMOTE_EXISTS=$(ssh "${SSH_USER}@${worker}" "test -d '$REMOTE_SPARK_HOME/bin' && echo 1 || echo 0" 2>/dev/null)
    if [ "$REMOTE_EXISTS" = "1" ]; then
        ok "Spark directory already exists at $REMOTE_SPARK_HOME - syncing config only"
        # Sync only config files (faster)
        rsync -az --delete \
            "$SPARK_HOME_LOCAL/conf/" \
            "${SSH_USER}@${worker}:$REMOTE_SPARK_HOME/conf/" 2>/dev/null
        ok "Config files synced"
    else
        log "Rsyncing Spark to $worker (this may take a minute)..."
        rsync -az --info=progress2 \
            "$SPARK_HOME_LOCAL/" \
            "${SSH_USER}@${worker}:$REMOTE_SPARK_HOME/" 2>/dev/null || \
        rsync -az \
            "$SPARK_HOME_LOCAL/" \
            "${SSH_USER}@${worker}:$REMOTE_SPARK_HOME/"
        ok "Spark binaries synced to $REMOTE_SPARK_HOME"
    fi

    # 4. Set JAVA_HOME on remote (if HADOOP_CONF_DIR referenced)
    REMOTE_JAVA_HOME=$(ssh "${SSH_USER}@${worker}" "bash -lc 'echo \$JAVA_HOME'" 2>/dev/null)
    if [ -z "$REMOTE_JAVA_HOME" ]; then
        REMOTE_JAVA_HOME=$(ssh "${SSH_USER}@${worker}" "dirname \$(dirname \$(readlink -f \$(command -v java)))" 2>/dev/null)
        if [ -n "$REMOTE_JAVA_HOME" ]; then
            ssh "${SSH_USER}@${worker}" "grep -q JAVA_HOME ~/.bashrc 2>/dev/null || echo 'export JAVA_HOME=\"$REMOTE_JAVA_HOME\"' >> ~/.bashrc"
            ok "JAVA_HOME set to $REMOTE_JAVA_HOME on $worker"
        fi
    fi

    # 5. Set SPARK_HOME and PATH on remote
    ssh "${SSH_USER}@${worker}" "
        grep -q 'SPARK_HOME' ~/.bashrc 2>/dev/null || {
            echo 'export SPARK_HOME=\"$REMOTE_SPARK_HOME\"' >> ~/.bashrc
            echo 'export PATH=\"\$SPARK_HOME/bin:\$SPARK_HOME/sbin:\$PATH\"' >> ~/.bashrc
        }
    " 2>/dev/null
    ok "SPARK_HOME configured in .bashrc"

    # 6. Verify deployment
    REMOTE_VER=$(ssh "${SSH_USER}@${worker}" "$REMOTE_SPARK_HOME/bin/spark-submit --version 2>&1 | grep -m1 version" 2>/dev/null || echo "")
    if [ -n "$REMOTE_VER" ]; then
        ok "Verified: $REMOTE_VER"
    else
        warn "Could not verify spark-submit on $worker"
    fi

    echo ""
}

warn() { echo "  [WARN] $*"; }

# ---------- execute ----------
FAILED_WORKERS=()
for worker in "${WORKERS[@]}"; do
    if ! deploy_worker "$worker"; then
        FAILED_WORKERS+=("$worker")
    fi
done

# ---------- summary ----------
echo "=============================================="
log "Deployment summary:"
log "  Total workers: ${#WORKERS[@]}"
log "  Successful:     $((${#WORKERS[@]} - ${#FAILED_WORKERS[@]}))"
if [ ${#FAILED_WORKERS[@]} -gt 0 ]; then
    fail "Failed workers (${#FAILED_WORKERS[@]}):"
    for w in "${FAILED_WORKERS[@]}"; do echo "    - $w"; done
    exit 1
else
    ok "All workers deployed successfully!"
    exit 0
fi
