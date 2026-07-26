# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-07-26

### Added

#### Spark Installation Pipeline
- Full 7-step automated installation: env detection → prerequisites → download → config → deploy → start → verify
- Environment detection script (`env_detect.sh`): detects OS, CPU, memory, Java, Scala, Python, SSH, Hadoop, Docker, K8s
- Prerequisites installer (`setup_prereqs.sh`): installs JDK 17, Scala 2.12, Python 3, SSH passwordless, system tuning
- Remote deployment script (`deploy_remote.sh`): rsync Spark to workers via SSH with smart diff (full sync or config-only)
- Cluster startup script (`start_cluster.sh`): supports Standalone, HA, YARN, K8s startup sequences
- Health verification script (`verify_cluster.sh`): 6 checks — processes, Web UI, Pi calculation, Spark SQL, PySpark, resources

#### Main Orchestrator
- `spark_installer.py` — Python-based entry point with full argument parsing
- Template rendering engine: supports `{{VAR}}` variable substitution and `{{#FLAG}}...{{/FLAG}}` conditional blocks
- Automatic Spark download from 4 Apache mirrors with fallback
- Multi-formula resource allocation: auto-calculates Worker memory, Executor sizes, Overhead

#### Configuration Templates
- `spark-env.sh.tpl` — Environment variables: JAVA_HOME, Master, Worker resources, History Server, YARN integration
- `spark-defaults.conf.tpl` — Base config: memory, serialization, shuffle, SQL, AQE, dynamic allocation, Python, YARN/K8s sections
- `spark-defaults-ha.conf.tpl` — HA-specific config: ZooKeeper recovery, multi-Master, decommission, worker timeout
- `workers.tpl` — Worker node list template
- `log4j2.properties.tpl` — Logging: per-package log levels, console + rolling file appenders

#### Cluster Mode Support
- **Standalone**: single/Multi-master, single/Multi-worker
- **HA**: multiple Masters behind ZooKeeper with automatic failover
- **YARN**: Spark on existing Hadoop YARN cluster, auto-detects HADOOP_HOME
- **K8s**: Spark on Kubernetes, creates namespace, ServiceAccount, RBAC

#### Ecosystem Components
- Hive on Spark: generates `hive-site.xml` with Spark execution engine
- Kafka connector: auto-downloads `spark-sql-kafka-0-10` JAR
- HBase connector: step-by-step config in ecosystem guide
- Delta Lake: auto-downloads `delta-spark` and `delta-storage` JARs

#### Documentation
- `SKILL.md` — WorkBuddy skill definition with trigger conditions and usage flow
- `references/cluster_planning.md` — Cluster topology, resource formulas, port planning, version compatibility
- `references/config_reference.md` — 40+ parameter explanations with tuning formulas
- `references/troubleshooting.md` — 8 categories of common issues with solutions
- `references/ecosystem_setup.md` — Hive/Kafka/HBase/Delta integration with code examples

#### CLI Capabilities
- `--dry-run` mode: prints installation plan without executing
- `--skip-*` flags: skip any pipeline step individually
- `--format` flag: wipe existing Spark data for clean reinstall
- `--extras` flag: comma-separated ecosystem component selection

#### GitHub Documentation
- README.md with quick start examples, installation flow, CLI reference, and version matrix
- CONTRIBUTING.md with development setup, coding standards, and PR workflow
- CHANGELOG.md following Keep a Changelog format
- LICENSE (Apache 2.0)

### Known Limitations
- MacOS is experimental — not all system tuning options are available
- HBase connector JAR must be manually downloaded (license restrictions)
- YARN mode requires a pre-existing Hadoop cluster
- K8s mode requires a pre-existing Kubernetes cluster
- Windows native is not supported (use WSL2)

[1.0.0]: https://github.com/ohn606/spark-cluster-auto-installer/releases/tag/v1.0.0
