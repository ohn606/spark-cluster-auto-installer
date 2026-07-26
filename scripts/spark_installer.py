#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
============================================================
 spark_installer.py - Spark Cluster Automated Installer
 Orchestrates the full installation pipeline:
   1. Environment detection (env_detect.sh)
   2. Prerequisites setup (setup_prereqs.sh)
   3. Spark download & extraction
   4. Configuration generation (template rendering)
   5. Remote deployment (deploy_remote.sh)
   6. Cluster startup (start_cluster.sh)
   7. Health verification (verify_cluster.sh)

 Supports: standalone, ha, yarn, k8s modes.
 Optional extras: hive, kafka, hbase, delta

 Usage:
   # Standalone single-node
   python3 spark_installer.py --mode standalone

   # Standalone multi-node
   python3 spark_installer.py --mode standalone \\
       --nodes "master:192.168.1.10 worker1:192.168.1.11 worker2:192.168.1.12"

   # HA high-availability
   python3 spark_installer.py --mode ha \\
       --nodes "m1:10.0.0.1 m2:10.0.0.2 w1:10.0.0.3 w2:10.0.0.4" \\
       --master-hosts "m1,m2" --zk-quorum "m1:2181,m2:2181,w1:2181"

   # YARN mode (requires existing Hadoop)
   python3 spark_installer.py --mode yarn --hadoop-home /opt/hadoop

   # K8s mode (requires existing Kubernetes)
   python3 spark_installer.py --mode k8s --k8s-master https://10.0.0.1:6443

   # With ecosystem components
   python3 spark_installer.py --mode standalone --extras hive,kafka,hbase --format
============================================================
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

# ============================================================
# Constants
# ============================================================
SKILL_DIR = Path(__file__).resolve().parent.parent
ASSETS_DIR = SKILL_DIR / "assets"
SCRIPTS_DIR = SKILL_DIR / "scripts"

SPARK_VERSION = "3.5.5"
SCALA_VERSION = "2.12"
HADOOP_VERSION_FOR_SPARK = "3"  # Spark 3.5 ships with Hadoop 3 libs
DEFAULT_INSTALL_DIR = "/opt"
DEFAULT_DOWNLOAD_MIRRORS = [
    "https://dlcdn.apache.org/spark",
    "https://archive.apache.org/dist/spark",
    "https://mirrors.tuna.tsinghua.edu.cn/apache/spark",
    "https://mirrors.aliyun.com/apache/spark",
]

# Component versions (extras)
COMPONENT_VERSIONS = {
    "hive": "3.1.3",
    "kafka": "3.7.0",
    "hbase": "2.5.6",
    "delta": "3.2.0",
}

# Colors (disabled if not a TTY)
if sys.stderr.isatty():
    GREEN = "\033[32m"
    YELLOW = "\033[33m"
    RED = "\033[31m"
    CYAN = "\033[36m"
    BOLD = "\033[1m"
    RESET = "\033[0m"
else:
    GREEN = YELLOW = RED = CYAN = BOLD = RESET = ""


def log(msg, prefix=""):
    print(f"{CYAN}{prefix}{RESET}{msg}")


def ok(msg):
    print(f"  {GREEN}[OK]{RESET}  {msg}")


def warn(msg):
    print(f"  {YELLOW}[WARN]{RESET} {msg}")


def fail(msg):
    print(f"  {RED}[FAIL]{RESET} {msg}")


def step(n, total, msg):
    print(f"\n{BOLD}{'='*60}{RESET}")
    print(f"{BOLD} Step {n}/{total}: {msg}{RESET}")
    print(f"{BOLD}{'='*60}{RESET}")


# ============================================================
# Template rendering
# ============================================================
def render_template(template_str, variables):
    """Render a template by replacing {{VAR}} placeholders.
    Supports conditional blocks {{#FLAG}}...{{/FLAG}}."""
    result = template_str

    # Conditional blocks: {{#FLAG}}...{{/FLAG}}
    def replace_conditional(match):
        flag = match.group(1)
        content = match.group(2)
        if variables.get(flag, False):
            return content
        return ""
    result = re.sub(
        r"\{\{#(\w+)\}\}(.*?)\{\{/\1\}\}",
        replace_conditional,
        result,
        flags=re.DOTALL,
    )

    # Simple variable substitution: {{VAR}}
    for key, value in variables.items():
        placeholder = "{{" + key + "}}"
        result = result.replace(placeholder, str(value))

    return result


def render_template_file(tpl_path, variables, output_path):
    """Render a template file and write to output."""
    with open(tpl_path, "r", encoding="utf-8") as f:
        content = f.read()
    rendered = render_template(content, variables)
    Path(output_path).parent.mkdir(parents=True, exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        f.write(rendered)
    ok(f"Generated: {Path(output_path).name}")


# ============================================================
# Pipeline steps
# ============================================================
def run_env_detect(scripts_dir):
    """Step: Run environment detection script."""
    script = scripts_dir / "env_detect.sh"
    result = subprocess.run(
        ["bash", str(script)],
        capture_output=True,
        text=True,
    )
    print(result.stdout)
    if result.stderr:
        print(result.stderr, file=sys.stderr)
    # env_detect exits 0 on warnings, 1 on errors
    if result.returncode != 0:
        fail("Environment detection found blocking errors")
        return False
    return True


def run_setup_prereqs(scripts_dir, args):
    """Step: Install prerequisites."""
    cmd = ["bash", str(scripts_dir / "setup_prereqs.sh")]
    if args.java_version:
        cmd += ["--java-version", str(args.java_version)]
    if args.scala_version:
        cmd += ["--scala-version", args.scala_version]
    if args.skip_java:
        cmd.append("--skip-java")
    if args.skip_ssh:
        cmd.append("--skip-ssh")
    result = subprocess.run(cmd)
    return result.returncode == 0


def download_spark(version, install_dir, hadoop_suffix="hadoop3"):
    """Step: Download and extract Spark."""
    spark_name = f"spark-{version}-bin-{hadoop_suffix}"
    tarball = f"{spark_name}.tgz"
    install_path = Path(install_dir) / f"spark-{version}"

    # Check if already extracted
    if install_path.exists() and (install_path / "bin" / "spark-submit").exists():
        ok(f"Spark {version} already extracted at {install_path}")
        return install_path

    # Try multiple mirrors
    downloaded = False
    for mirror in DEFAULT_DOWNLOAD_MIRRORS:
        url = f"{mirror}/spark-{version}/{tarball}"
        log(f"  Trying: {url}")
        try:
            print(f"  Downloading {tarball}...")
            urllib.request.urlretrieve(url, tarball)
            downloaded = True
            ok(f"Downloaded from {mirror}")
            break
        except Exception as e:
            warn(f"Failed: {e}")
            continue

    if not downloaded:
        fail(f"Could not download Spark {version} from any mirror")
        fail(f"  Manual download: https://spark.apache.org/downloads.html")
        return None

    # Extract
    import tarfile
    print(f"  Extracting {tarball}...")
    with tarfile.open(tarball, "r:gz") as tar:
        tar.extractall(path=install_dir)

    extracted_dir = Path(install_dir) / spark_name
    if extracted_dir.exists():
        if install_path.exists():
            shutil.rmtree(install_path)
        extracted_dir.rename(install_path)

    os.remove(tarball)
    ok(f"Spark {version} installed at {install_path}")
    return install_path


def parse_nodes(nodes_str):
    """Parse --nodes 'master:192.168.1.10 worker1:192.168.1.11' format.
    Returns: dict {hostname: ip}"""
    nodes = {}
    if not nodes_str:
        return nodes
    for item in nodes_str.split():
        if ":" in item:
            hostname, ip = item.rsplit(":", 1)
            nodes[hostname] = ip
        else:
            nodes[item] = ""
    return nodes


def generate_config(spark_home, args, nodes, env_vars):
    """Step: Generate Spark configuration files from templates."""
    conf_dir = spark_home / "conf"
    conf_dir.mkdir(parents=True, exist_ok=True)

    # Auto-detect resources
    cpu_cores = env_vars.get("_CPU_CORES", os.cpu_count() or 4)
    total_mem_gb = int(env_vars.get("_TOTAL_MEM_GB", 8))

    # Worker memory: leave 1GB for OS, round down to nearest GB
    worker_mem_gb = max(1, total_mem_gb - 1)
    worker_mem = f"{worker_mem_gb}g"
    executor_mem = f"{max(1, worker_mem_gb // 2)}g"
    executor_mem_overhead = f"{int(int(executor_mem[:-1]) * 0.2)}g"
    driver_mem = "1g"

    # Determine master URL and host
    master_host = list(nodes.keys())[0] if nodes else "localhost"
    master_ip = nodes.get(master_host, env_vars.get("_LOCAL_IP", "localhost"))

    if args.mode == "standalone":
        master_url = f"spark://{master_host}:7077"
    elif args.mode == "ha":
        master_hosts = args.master_hosts.split(",") if args.master_hosts else [master_host]
        master_url = "spark://" + ",".join(f"{h}:7077" for h in master_hosts)
    elif args.mode == "yarn":
        master_url = "yarn"
    elif args.mode == "k8s":
        master_url = f"k8s://{args.k8s_master}"
    else:
        master_url = "local[*]"

    # Event log directory
    if args.mode == "yarn" and args.hadoop_home:
        event_log_dir = "hdfs://localhost:9000/spark-logs"
    else:
        event_log_dir = f"file:///tmp/spark-{master_host}-events"

    spark_warehouse_dir = "/user/hive/warehouse" if "hive" in args.extras else \
        f"/tmp/spark-warehouse-{master_host}"

    # Worker nodes list
    if args.mode in ("standalone", "ha"):
        worker_nodes = "\n".join(
            h for i, h in enumerate(nodes.keys()) if i > 0
        ) if nodes else master_host
    else:
        worker_nodes = ""

    # Variables for template rendering
    variables = {
        "JAVA_HOME": env_vars.get("_JAVA_HOME", "/usr/lib/jvm/default-java"),
        "SPARK_HOME": str(spark_home),
        "SPARK_MASTER_HOST": master_host,
        "SPARK_MASTER_URL": master_url,
        "SPARK_WORKER_CORES": str(cpu_cores),
        "SPARK_WORKER_MEMORY": worker_mem,
        "SPARK_WORKER_INSTANCES": "1",
        "SPARK_DAEMON_MEMORY": "1g",
        "DRIVER_MEMORY": driver_mem,
        "EXECUTOR_MEMORY": executor_mem,
        "EXECUTOR_CORES": str(max(1, cpu_cores // 2)),
        "EXECUTOR_INSTANCES": "4",
        "EXECUTOR_MEMORY_OVERHEAD": executor_mem_overhead,
        "EVENT_LOG_DIR": event_log_dir,
        "SPARK_LOG_DIR": f"/tmp/spark-{master_host}-logs",
        "SPARK_WAREHOUSE_DIR": spark_warehouse_dir,
        "PYTHON_BIN": env_vars.get("_PYTHON_BIN", "python3"),
        "HADOOP_HOME": args.hadoop_home or "",
        "HADOOP_INTEGRATED": args.mode == "yarn" and bool(args.hadoop_home),
        "YARN_MODE": args.mode == "yarn",
        "K8S_MODE": args.mode == "k8s",
        "SPARK_IMAGE": f"apache/spark:{SPARK_VERSION}",
        "K8S_CA_CERT": "/etc/kubernetes/ca.crt",
        "WORKER_NODES": worker_nodes,
        "LOG_LEVEL": "INFO",
    }

    # Render spark-env.sh
    render_template_file(
        ASSETS_DIR / "spark-env.sh.tpl",
        variables,
        conf_dir / "spark-env.sh",
    )
    os.chmod(conf_dir / "spark-env.sh", 0o755)

    # Render spark-defaults.conf
    if args.mode == "ha":
        ha_vars = dict(variables)
        ha_vars.update({
            "ZK_QUORUM": args.zk_quorum or "localhost:2181",
            "ZK_SPARK_PATH": "/spark",
            "MASTER_HOSTS": ",".join(
                f"{h}:7077" for h in (args.master_hosts.split(",") if args.master_hosts else [master_host])
            ),
        })
        render_template_file(
            ASSETS_DIR / "spark-defaults-ha.conf.tpl",
            ha_vars,
            conf_dir / "spark-defaults.conf",
        )
    else:
        render_template_file(
            ASSETS_DIR / "spark-defaults.conf.tpl",
            variables,
            conf_dir / "spark-defaults.conf",
        )

    # Render workers
    render_template_file(
        ASSETS_DIR / "workers.tpl",
        variables,
        conf_dir / "workers",
    )

    # Render log4j2.properties
    render_template_file(
        ASSETS_DIR / "log4j2.properties.tpl",
        variables,
        conf_dir / "log4j2.properties",
    )

    # Create log/event directories
    for d in [f"/tmp/spark-{master_host}-logs", f"/tmp/spark-{master_host}-events"]:
        Path(d).mkdir(parents=True, exist_ok=True)

    # If YARN, create HDFS spark-logs directory
    if args.mode == "yarn" and args.hadoop_home:
        hdfs_cmd = Path(args.hadoop_home) / "bin" / "hdfs"
        if hdfs_cmd.exists():
            subprocess.run(
                [str(hdfs_cmd), "dfs", "-mkdir", "-p", "/spark-logs"],
                capture_output=True,
            )

    return variables


def run_deploy_remote(scripts_dir, spark_home, nodes, ssh_user):
    """Step: Deploy to remote worker nodes."""
    if len(nodes) <= 1 and args.mode != "ha":
        log("  Single-node deployment - skipping remote deploy")
        return True

    workers = list(nodes.keys())
    if len(workers) > 1:
        workers = workers[1:]  # skip master
    else:
        return True

    worker_list_file = "/tmp/spark_workers.txt"
    with open(worker_list_file, "w") as f:
        for w in workers:
            f.write(w + "\n")

    result = subprocess.run([
        "bash", str(scripts_dir / "deploy_remote.sh"),
        str(spark_home),
        worker_list_file,
        ssh_user,
    ])
    return result.returncode == 0


def run_start_cluster(scripts_dir, spark_home, args):
    """Step: Start the cluster."""
    cmd = ["bash", str(scripts_dir / "start_cluster.sh"), args.mode,
           "--spark-home", str(spark_home)]
    if args.mode == "ha":
        cmd += ["--master-hosts", args.master_hosts or "localhost",
                "--zk-quorum", args.zk_quorum or "localhost:2181"]
    if args.mode == "yarn" and args.hadoop_home:
        cmd += ["--hadoop-home", args.hadoop_home]
    if args.mode in ("standalone", "ha"):
        worker_file = spark_home / "conf" / "workers"
        if worker_file.exists():
            cmd += ["--worker-list", str(worker_file)]

    result = subprocess.run(cmd)
    return result.returncode == 0


def run_verify(scripts_dir, spark_home, args):
    """Step: Verify cluster health."""
    result = subprocess.run([
        "bash", str(scripts_dir / "verify_cluster.sh"),
        args.mode,
        "--spark-home", str(spark_home),
    ])
    return result.returncode == 0


def setup_extras(spark_home, args, variables):
    """Configure ecosystem components (Hive, Kafka, HBase, Delta)."""
    extras = args.extras
    if not extras:
        return True

    spark_jars = spark_home / "jars"

    for component in extras:
        log(f"\n  Configuring {component}...")

        if component == "hive":
            # Configure Hive on Spark
            conf = spark_home / "conf" / "hive-site.xml"
            conf.write_text(f"""<?xml version="1.0"?>
<?xml-stylesheet type="text/xsl" href="configuration.xsl"?>
<configuration>
  <property>
    <name>hive.metastore.uris</name>
    <value>thrift://{variables['SPARK_MASTER_HOST']}:9083</value>
  </property>
  <property>
    <name>hive.execution.engine</name>
    <value>spark</value>
  </property>
  <property>
    <name>spark.yarn.queue</name>
    <value>default</value>
  </property>
</configuration>
""")
            ok(f"Hive on Spark configured ({conf.name})")
            warn("  Install Hive separately, then set HIVE_HOME")

        elif component == "kafka":
            # Kafka connector for Structured Streaming
            kafka_pkg = "spark-sql-kafka-0-10"
            jar_url = (
                f"https://repo1.maven.org/maven2/org/apache/spark/"
                f"{kafka_pkg}_{SCALA_VERSION}/{SPARK_VERSION}/"
                f"{kafka_pkg}_{SCALA_VERSION}-{SPARK_VERSION}.jar"
            )
            jar_name = f"{kafka_pkg}_{SCALA_VERSION}-{SPARK_VERSION}.jar"
            jar_path = spark_jars / jar_name
            if not jar_path.exists():
                try:
                    print(f"    Downloading {jar_name}...")
                    urllib.request.urlretrieve(jar_url, str(jar_path))
                    ok(f"Kafka connector jar installed: {jar_name}")
                except Exception as e:
                    warn(f"Could not download Kafka connector: {e}")
                    warn(f"  Manual: download from {jar_url}")
            else:
                ok(f"Kafka connector jar already present")
            warn("  Ensure Kafka broker is running at the address you submit to")

        elif component == "hbase":
            # HBase-Spark connector
            warn("  HBase-Spark connector requires manual setup")
            warn("  See references/ecosystem_setup.md for HBase integration")
            info_msg = """  HBase integration steps:
    1. Install HBase (use hadoop-cluster-installer skill)
    2. Add hbase-spark connector JAR to SPARK_HOME/jars/
    3. Configure hbase-site.xml in SPARK_HOME/conf/
    4. Set spark.executor.extraClassPath to include HBase JARs"""
            print(info_msg)

        elif component == "delta":
            # Delta Lake
            delta_jar_url = (
                f"https://repo1.maven.org/maven2/io/delta/"
                f"delta-spark_{SCALA_VERSION}/{COMPONENT_VERSIONS['delta']}/"
                f"delta-spark_{SCALA_VERSION}-{COMPONENT_VERSIONS['delta']}.jar"
            )
            delta_jar_name = (
                f"delta-spark_{SCALA_VERSION}-{COMPONENT_VERSIONS['delta']}.jar"
            )
            delta_jar_path = spark_jars / delta_jar_name
            if not delta_jar_path.exists():
                try:
                    print(f"    Downloading {delta_jar_name}...")
                    urllib.request.urlretrieve(delta_jar_url, str(delta_jar_path))
                    ok(f"Delta Lake jar installed: {delta_jar_name}")
                except Exception as e:
                    warn(f"Could not download Delta jar: {e}")

            # Also need delta-storage
            storage_url = (
                f"https://repo1.maven.org/maven2/io/delta/"
                f"delta-storage-{SCALA_VERSION}/{COMPONENT_VERSIONS['delta']}/"
                f"delta-storage-{SCALA_VERSION}-{COMPONENT_VERSIONS['delta']}.jar"
            )
            storage_name = (
                f"delta-storage-{SCALA_VERSION}-{COMPONENT_VERSIONS['delta']}.jar"
            )
            storage_path = spark_jars / storage_name
            if not storage_path.exists():
                try:
                    urllib.request.urlretrieve(storage_url, str(storage_path))
                    ok(f"Delta storage jar installed: {storage_name}")
                except Exception:
                    pass

            print("  Enable Delta in Spark SQL with:")
            print("    spark.sql.extensions=io.delta.sql.DeltaSparkSessionExtension")
            print("    spark.sql.catalog.spark_catalog=org.apache.spark.sql.delta.catalog.DeltaCatalog")

    return True


# ============================================================
# Main
# ============================================================
def main():
    global args  # used in run_deploy_remote for single-node check

    parser = argparse.ArgumentParser(
        description="Spark Cluster Automated Installer",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Examples:
  # Standalone single-node
  %(prog)s --mode standalone

  # Standalone multi-node
  %(prog)s --mode standalone --nodes "master:192.168.1.10 w1:192.168.1.11 w2:192.168.1.12"

  # HA high-availability
  %(prog)s --mode ha --nodes "m1:10.0.0.1 m2:10.0.0.2 w1:10.0.0.3" \\
      --master-hosts "m1,m2" --zk-quorum "m1:2181,m2:2181,w1:2181"

  # YARN mode
  %(prog)s --mode yarn --hadoop-home /opt/hadoop

  # With extras
  %(prog)s --mode standalone --extras hive,kafka --format
""",
    )
    parser.add_argument("--mode", default="standalone",
                        choices=["standalone", "ha", "yarn", "k8s"],
                        help="Cluster mode (default: standalone)")
    parser.add_argument("--nodes", default="",
                        help='Node list: "master:ip worker1:ip worker2:ip"')
    parser.add_argument("--master-hosts", default="",
                        help="Comma-separated master hosts (HA mode)")
    parser.add_argument("--zk-quorum", default="",
                        help="ZooKeeper quorum: host1:2181,host2:2181 (HA mode)")
    parser.add_argument("--spark-version", default=SPARK_VERSION,
                        help=f"Spark version (default: {SPARK_VERSION})")
    parser.add_argument("--java-version", type=int, default=17,
                        help="JDK version (default: 17)")
    parser.add_argument("--scala-version", default="2.12.18",
                        help="Scala version (default: 2.12.18)")
    parser.add_argument("--install-dir", default=DEFAULT_INSTALL_DIR,
                        help=f"Install base dir (default: {DEFAULT_INSTALL_DIR})")
    parser.add_argument("--hadoop-home", default=os.environ.get("HADOOP_HOME", ""),
                        help="HADOOP_HOME (YARN mode)")
    parser.add_argument("--k8s-master", default="https://kubernetes.default.svc",
                        help="K8s API server URL (K8s mode)")
    parser.add_argument("--ssh-user", default=os.environ.get("USER", ""),
                        help="SSH user for remote deploy")
    parser.add_argument("--extras", default="",
                        help="Ecosystem: hive,kafka,hbase,delta (comma-separated)")
    parser.add_argument("--skip-java", action="store_true",
                        help="Skip Java installation")
    parser.add_argument("--skip-ssh", action="store_true",
                        help="Skip SSH setup")
    parser.add_argument("--skip-prereqs", action="store_true",
                        help="Skip prerequisites (assume already installed)")
    parser.add_argument("--skip-deploy", action="store_true",
                        help="Skip remote deployment")
    parser.add_argument("--skip-start", action="store_true",
                        help="Skip cluster startup")
    parser.add_argument("--skip-verify", action="store_true",
                        help="Skip health verification")
    parser.add_argument("--format", action="store_true",
                        help="Format: wipe existing Spark data (warning!)")
    parser.add_argument("--dry-run", action="store_true",
                        help="Print plan without executing")

    args = parser.parse_args()

    extras_list = [e.strip() for e in args.extras.split(",") if e.strip()] if args.extras else []

    print(f"\n{'='*60}")
    print(f"  Spark Cluster Installer")
    print(f"  Mode: {args.mode}  |  Version: {args.spark_version}")
    if extras_list:
        print(f"  Extras: {', '.join(extras_list)}")
    print(f"{'='*60}\n")

    if args.dry_run:
        log("DRY RUN - showing plan only:")
        steps = [
            "Environment detection (env_detect.sh)",
            f"Install prerequisites (JDK {args.java_version}, Scala, Python)",
            f"Download Spark {args.spark_version} from Apache mirrors",
            f"Generate config (spark-env.sh, spark-defaults.conf, workers)",
        ]
        if args.nodes and not args.skip_deploy:
            steps.append(f"Deploy to remote workers ({len(parse_nodes(args.nodes))-1} nodes)")
        if not args.skip_start:
            steps.append(f"Start cluster (mode={args.mode})")
        if extras_list:
            steps.append(f"Configure extras: {', '.join(extras_list)}")
        if not args.skip_verify:
            steps.append("Verify cluster health")
        for i, s in enumerate(steps, 1):
            print(f"  {i}. {s}")
        return

    scripts_dir = SCRIPTS_DIR
    total_steps = 7

    # Step 1: Environment detection
    step(1, total_steps, "Environment Detection")
    env_vars = {}
    if not args.skip_prereqs:
        if run_env_detect(scripts_dir):
            # Parse exported variables from env_detect output
            env_detect = subprocess.run(
                ["bash", "-c", f"source {scripts_dir}/env_detect.sh /dev/stdout 2>/dev/null; env"],
                capture_output=True, text=True,
            )
            for line in env_detect.stdout.split("\n"):
                if line.startswith("_") and "=" in line:
                    key, _, val = line.partition("=")
                    env_vars[key] = val.strip('"')
    else:
        # Assume defaults
        env_vars["_CPU_CORES"] = os.cpu_count() or 4
        env_vars["_TOTAL_MEM_GB"] = 8
        env_vars["_JAVA_HOME"] = os.environ.get("JAVA_HOME", "")
        env_vars["_PYTHON_BIN"] = "python3"
        env_vars["_LOCAL_IP"] = "127.0.0.1"

    # Step 2: Prerequisites
    step(2, total_steps, "Install Prerequisites")
    if args.skip_prereqs:
        log("  Skipped (--skip-prereqs)")
    else:
        run_setup_prereqs(scripts_dir, args)

    # Step 3: Download Spark
    step(3, total_steps, f"Download Spark {args.spark_version}")
    spark_home = download_spark(args.spark_version, args.install_dir)
    if not spark_home:
        fail("Cannot continue without Spark")
        sys.exit(1)

    # Step 4: Generate configuration
    step(4, total_steps, "Generate Configuration")
    nodes = parse_nodes(args.nodes)
    if not nodes:
        nodes = {env_vars.get("_HOSTNAME", "localhost"): env_vars.get("_LOCAL_IP", "")}
    variables = generate_config(spark_home, args, nodes, env_vars)

    # Format option
    if args.format:
        warn("Wiping existing Spark data (--format)")
        import shutil as sh
        for d in ["metastore_db", "spark-warehouse", "derby.log"]:
            p = Path(d)
            if p.exists():
                sh.rmtree(p, ignore_errors=True)

    # Step 5: Deploy to remote workers
    step(5, total_steps, "Deploy to Worker Nodes")
    if args.skip_deploy or len(nodes) <= 1:
        if args.skip_deploy:
            log("  Skipped (--skip-deploy)")
        else:
            log("  Single-node deployment - no remote deploy needed")
    else:
        run_deploy_remote(scripts_dir, spark_home, nodes, args.ssh_user)

    # Step 6: Start cluster
    step(6, total_steps, "Start Cluster")
    if args.skip_start:
        log("  Skipped (--skip-start)")
    else:
        run_start_cluster(scripts_dir, spark_home, args)

    # Extras: ecosystem components
    if extras_list:
        step(7, total_steps, "Configure Ecosystem Components")
        setup_extras(spark_home, args, variables)

    # Verification
    if not args.skip_verify:
        step(7 if not extras_list else 8,
             max(total_steps, 8),
             "Verify Cluster Health")
        run_verify(scripts_dir, spark_home, args)

    # Summary
    print(f"\n{'='*60}")
    print(f"  {GREEN}Spark {args.spark_version} installation complete!{RESET}")
    print(f"{'='*60}")
    print(f"  Mode:          {args.mode}")
    print(f"  SPARK_HOME:    {spark_home}")
    master_host = list(nodes.keys())[0]
    if args.mode in ("standalone", "ha"):
        print(f"  Master URL:    spark://{master_host}:7077")
        print(f"  Master Web UI: http://{master_host}:8080")
    if args.mode == "yarn":
        print(f"  ResourceManager: http://{master_host}:8088")
    print(f"  History Server: http://{master_host}:18080")
    print(f"\n  Quick test:")
    print(f"    {spark_home}/bin/spark-submit \\")
    print(f"      --class org.apache.spark.examples.SparkPi \\")
    print(f"      --master spark://{master_host}:7077 \\")
    print(f"      {spark_home}/examples/jars/spark-examples_*.jar 10")
    print(f"  Spark Shell:")
    print(f"    {spark_home}/bin/spark-shell --master spark://{master_host}:7077")
    print(f"  PySpark:")
    print(f"    {spark_home}/bin/pyspark --master spark://{master_host}:7077")
    print(f"\n{'='*60}\n")


if __name__ == "__main__":
    main()
