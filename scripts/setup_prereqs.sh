#!/usr/bin/env bash
# ============================================================
# setup_prereqs.sh - Install Spark prerequisites
# Installs: JDK 17, Scala 2.12, Python 3, SSH passwordless,
#           hosts config, system tuning
# Usage:
#   ./setup_prereqs.sh [--java-version 17]
#                      [--scala-version 2.12.18]
#                      [--python-version 3]
#                      [--skip-java] [--skip-scala] [--skip-python]
#                      [--skip-ssh] [--skip-tuning]
# Exit codes: 0 = success, 1 = error
# ============================================================
set -euo pipefail

# ---------- defaults ----------
JAVA_VERSION=17
SCALA_VERSION="2.12.18"
PYTHON_VERSION="3"
SKIP_JAVA=0
SKIP_SCALA=0
SKIP_PYTHON=0
SKIP_SSH=0
SKIP_TUNING=0

# ---------- parse args ----------
while [[ $# -gt 0 ]]; do
    case "$1" in
        --java-version)   JAVA_VERSION="$2"; shift 2 ;;
        --scala-version) SCALA_VERSION="$2"; shift 2 ;;
        --python-version) PYTHON_VERSION="$2"; shift 2 ;;
        --skip-java)      SKIP_JAVA=1; shift ;;
        --skip-scala)     SKIP_SCALA=1; shift ;;
        --skip-python)    SKIP_PYTHON=1; shift ;;
        --skip-ssh)       SKIP_SSH=1; shift ;;
        --skip-tuning)    SKIP_TUNING=1; shift ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

log()  { echo "[setup] $*"; }
ok()   { echo "  [OK] $*"; }
fail() { echo "  [FAIL] $*"; }

# ---------- detect package manager ----------
detect_pkgmgr() {
    if command -v apt-get >/dev/null 2>&1; then
        PKGMGR="apt"
    elif command -v yum >/dev/null 2>&1; then
        PKGMGR="yum"
    elif command -v dnf >/dev/null 2>&1; then
        PKGMGR="dnf"
    elif command -v apk >/dev/null 2>&1; then
        PKGMGR="apk"
    elif command -v zypper >/dev/null 2>&1; then
        PKGMGR="zypper"
    else
        fail "Unsupported package manager (need apt/yum/dnf/apk/zypper)"
        exit 1
    fi
    log "Package manager: $PKGMGR"
}

# ---------- install_jdk ----------
install_jdk() {
    if [ "$SKIP_JAVA" -eq 1 ]; then
        log "Skipping Java installation (--skip-java)"
        return 0
    fi

    # Check existing
    if command -v java >/dev/null 2>&1; then
        EXISTING_MAJOR=$(java -version 2>&1 | head -1 | awk -F\" '{split($2,a,"."); if(a[1]=="1") print a[2]; else print a[1]}')
        if [ "$EXISTING_MAJOR" -ge 8 ] 2>/dev/null; then
            ok "Java $EXISTING_MAJOR already installed"
            return 0
        fi
    fi

    log "Installing JDK $JAVA_VERSION..."
    if [ "$PKGMGR" = "apt" ]; then
        sudo apt-get update -qq
        sudo apt-get install -y -qq "openjdk-${JAVA_VERSION}-jdk-headless"
    elif [ "$PKGMGR" = "yum" ] || [ "$PKGMGR" = "dnf" ]; then
        sudo "$PKGMGR" install -y -q "java-${JAVA_VERSION}-openjdk-devel" || \
        sudo "$PKGMGR" install -y -q "java-${JAVA_VERSION}-openjdk"
    elif [ "$PKGMGR" = "apk" ]; then
        sudo apk add --no-cache "openjdk${JAVA_VERSION}-jre"
    elif [ "$PKGMGR" = "zypper" ]; then
        sudo zypper install -y "java-${JAVA_VERSION}-openjdk"
    fi

    # Set JAVA_HOME
    JAVA_HOME_PATH=$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")
    if ! grep -q "JAVA_HOME" ~/.bashrc 2>/dev/null; then
        echo "export JAVA_HOME=\"$JAVA_HOME_PATH\"" >> ~/.bashrc
    fi
    export JAVA_HOME="$JAVA_HOME_PATH"
    ok "JDK $JAVA_VERSION installed at $JAVA_HOME_PATH"
}

# ---------- install_scala ----------
install_scala() {
    if [ "$SKIP_SCALA" -eq 1 ]; then
        log "Skipping Scala installation (--skip-scala)"
        return 0
    fi

    if command -v scala >/dev/null 2>&1; then
        EXISTING=$(scala -version 2>&1 | head -1 | awk '{print $NF}')
        ok "Scala already installed: $EXISTING"
        return 0
    fi

    log "Installing Scala $SCALA_VERSION..."
    SCALA_TARBALL="scala-$SCALA_VERSION.tgz"
    SCALA_URL="https://downloads.lightbend.com/scala/$SCALA_VERSION/$SCALA_TARBALL"
    TMP_DIR=$(mktemp -d)
    if curl -fsSL "$SCALA_URL" -o "$TMP_DIR/$SCALA_TARBALL"; then
        sudo mkdir -p /opt/scala
        sudo tar -xzf "$TMP_DIR/$SCALA_TARBALL" -C /opt/scala --strip-components=1
        echo 'export SCALA_HOME="/opt/scala"' >> ~/.bashrc
        echo 'export PATH="$SCALA_HOME/bin:$PATH"' >> ~/.bashrc
        ok "Scala $SCALA_VERSION installed at /opt/scala"
    else
        warn "Scala download failed (non-fatal - Spark bundles its own Scala)"
    fi
    rm -rf "$TMP_DIR"
}

warn() { echo "  [WARN] $*"; }

# ---------- install_python ----------
install_python() {
    if [ "$SKIP_PYTHON" -eq 1 ]; then
        log "Skipping Python installation (--skip-python)"
        return 0
    fi

    if command -v python3 >/dev/null 2>&1; then
        PY_VER=$(python3 -c 'import sys;print(".".join(map(str,sys.version_info[:3])))')
        PY_MINOR=$(echo "$PY_VER" | cut -d. -f2)
        if [ "$PY_MINOR" -ge 8 ]; then
            ok "Python $PY_VER already installed"
            # Install pip & venv if missing
            if ! python3 -m pip --version >/dev/null 2>&1; then
                log "Installing pip..."
                if [ "$PKGMGR" = "apt" ]; then
                    sudo apt-get install -y -qq python3-pip
                else
                    sudo "$PKGMGR" install -y -q python3-pip 2>/dev/null || \
                    curl -fsSL https://bootstrap.pypa.io/get-pip.py | sudo python3
                fi
            fi
            return 0
        fi
    fi

    log "Installing Python 3..."
    if [ "$PKGMGR" = "apt" ]; then
        sudo apt-get install -y -qq python3 python3-pip python3-venv
    elif [ "$PKGMGR" = "yum" ] || [ "$PKGMGR" = "dnf" ]; then
        sudo "$PKGMGR" install -y -q python3 python3-pip
    elif [ "$PKGMGR" = "apk" ]; then
        sudo apk add --no-cache python3 py3-pip
    elif [ "$PKGMGR" = "zypper" ]; then
        sudo zypper install -y python3 python3-pip
    fi
    ok "Python 3 installed"
}

# ---------- setup_ssh ----------
setup_ssh() {
    if [ "$SKIP_SSH" -eq 1 ]; then
        log "Skipping SSH setup (--skip-ssh)"
        return 0
    fi

    log "Configuring SSH passwordless login..."

    # Install SSH server
    if ! command -v sshd >/dev/null 2>&1 && [ ! -d /etc/ssh ]; then
        if [ "$PKGMGR" = "apt" ]; then
            sudo apt-get install -y -qq openssh-server
        elif [ "$PKGMGR" = "yum" ] || [ "$PKGMGR" = "dnf" ]; then
            sudo "$PKGMGR" install -y -q openssh-server
        elif [ "$PKGMGR" = "apk" ]; then
            sudo apk add --no-cache openssh
        fi
    fi

    # Start sshd
    if command -v systemctl >/dev/null 2>&1; then
        sudo systemctl enable sshd 2>/dev/null || sudo systemctl enable ssh 2>/dev/null || true
        sudo systemctl start sshd 2>/dev/null || sudo systemctl start ssh 2>/dev/null || true
    else
        sudo service ssh start 2>/dev/null || sudo service sshd start 2>/dev/null || true
    fi

    # Generate keypair
    if [ ! -f ~/.ssh/id_rsa ]; then
        ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/id_rsa -q
        ok "SSH keypair generated"
    else
        ok "SSH keypair already exists"
    fi

    # Authorize self
    mkdir -p ~/.ssh
    chmod 700 ~/.ssh
    cat ~/.ssh/id_rsa.pub >> ~/.ssh/authorized_keys
    sort -u ~/.ssh/authorized_keys -o ~/.ssh/authorized_keys
    chmod 600 ~/.ssh/authorized_keys

    # Disable strict host checking (for cluster setup)
    if [ ! -f ~/.ssh/config ]; then
        cat > ~/.ssh/config <<'EOF'
Host *
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null
    LogLevel ERROR
EOF
        chmod 600 ~/.ssh/config
    fi

    # Test
    if ssh -o BatchMode=yes localhost "echo ssh_ok" >/dev/null 2>&1; then
        ok "Passwordless SSH to localhost works"
    else
        warn "SSH to localhost failed - check sshd config"
    fi
}

# ---------- configure_hosts ----------
configure_hosts() {
    log "Configuring /etc/hosts..."

    HOSTNAME_VAL=$(hostname)
    LOCAL_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "127.0.0.1")

    # Ensure hostname resolves to local IP
    if ! grep -q "$HOSTNAME_VAL" /etc/hosts 2>/dev/null; then
        echo "$LOCAL_IP $HOSTNAME_VAL" | sudo tee -a /etc/hosts >/dev/null
        ok "Added $HOSTNAME_VAL -> $LOCAL_IP to /etc/hosts"
    else
        ok "Hostname already in /etc/hosts"
    fi
}

# ---------- system_tuning ----------
system_tuning() {
    if [ "$SKIP_TUNING" -eq 1 ]; then
        log "Skipping system tuning (--skip-tuning)"
        return 0
    fi

    log "Applying system tuning..."

    # Swappiness
    CURRENT_SWAPPINESS=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo 60)
    if [ "$CURRENT_SWAPPINESS" -gt 10 ]; then
        sudo sysctl -w vm.swappiness=1 >/dev/null 2>&1 || true
        if ! grep -q "vm.swappiness" /etc/sysctl.conf 2>/dev/null; then
            echo "vm.swappiness=1" | sudo tee -a /etc/sysctl.conf >/dev/null
        fi
        ok "vm.swappiness set to 1"
    fi

    # File descriptors
    if [ -f /etc/security/limits.conf ]; then
        if ! grep -q "spark" /etc/security/limits.conf 2>/dev/null; then
            echo "*  soft  nofile  65536" | sudo tee -a /etc/security/limits.conf >/dev/null
            echo "*  hard  nofile  65536" | sudo tee -a /etc/security/limits.conf >/dev/null
            echo "*  soft  nproc   32768" | sudo tee -a /etc/security/limits.conf >/dev/null
            echo "*  hard  nproc   32768" | sudo tee -a /etc/security/limits.conf >/dev/null
            ok "File descriptor limits raised (65536)"
        fi
    fi

    # Disable transparent huge pages (THP)
    if [ -f /sys/kernel/mm/transparent_hugepage/enabled ]; then
        echo never | sudo tee /sys/kernel/mm/transparent_hugepage/enabled >/dev/null 2>&1 || true
        echo never | sudo tee /sys/kernel/mm/transparent_hugepage/defrag >/dev/null 2>&1 || true
        ok "Transparent huge pages set to never"
    fi

    # Disable firewall (optional, for cluster only)
    # sudo systemctl stop firewalld 2>/dev/null || true
}

# ---------- main ----------
log "Starting Spark prerequisite installation..."
log "  Java:    $JAVA_VERSION"
log "  Scala:   $SCALA_VERSION"
log "  Python:  $PYTHON_VERSION"

detect_pkgmgr
install_jdk
install_scala
install_python
setup_ssh
configure_hosts
system_tuning

echo ""
log "Prerequisites installation complete!"
log "Log out and back in for JAVA_HOME to take effect, or run:"
log "  source ~/.bashrc"
