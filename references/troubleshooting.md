# Spark 故障排除手册

## 1. 安装阶段问题

### 1.1 Java 版本不兼容

**症状**: `UnsupportedClassVersionError` 或 `java.lang.UnsupportedOperationException`

**原因**: Java 版本太低（Spark 3.5 需要 Java 8+，推荐 11/17）

**解决**:
```bash
# 检查 Java 版本
java -version

# 安装 JDK 17
sudo apt install openjdk-17-jdk  # Ubuntu/Debian
sudo yum install java-17-openjdk  # CentOS/RHEL

# 设置 JAVA_HOME
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
```

### 1.2 Python 版本不兼容

**症状**: PySpark 报 `ModuleNotFoundError` 或 `SyntaxError`

**原因**: Python 版本低于 3.8

**解决**:
```bash
python3 --version
# 如果 < 3.8，安装新版本
sudo apt install python3.10 python3.10-venv
export PYSPARK_PYTHON=python3.10
```

### 1.3 下载失败

**症状**: `urllib.error.URLError` 或连接超时

**解决**:
```bash
# 手动下载
# 访问 https://spark.apache.org/downloads.html
# 选择 Spark 3.5.5 + Hadoop 3 预编译包
# 下载后放到 /opt 目录

# 或使用清华镜像
wget https://mirrors.tuna.tsinghua.edu.cn/apache/spark/spark-3.5.5/spark-3.5.5-bin-hadoop3.tgz

# 解压
tar -xzf spark-3.5.5-bin-hadoop3.tgz -C /opt/
mv /opt/spark-3.5.5-bin-hadoop3 /opt/spark-3.5.5
```

## 2. Standalone 模式问题

### 2.1 Master 启动失败

**症状**: `start-master.sh` 后无 Master 进程

**排查步骤**:
```bash
# 查看日志
cat /tmp/spark-<host>-logs/spark-<user>-org.apache.spark.deploy.master.Master-1-<host>.out

# 检查端口占用
ss -tlnp | grep 7077
ss -tlnp | grep 8080

# 检查 spark-env.sh
cat $SPARK_HOME/conf/spark-env.sh | grep SPARK_MASTER_HOST
```

**常见原因**:
- `SPARK_MASTER_HOST` 设置错误（需设为本机 IP 或 hostname）
- 端口 7077/8080 被占用
- JAVA_HOME 未正确设置

### 2.2 Worker 连不上 Master

**症状**: Worker 日志显示 `Connection refused` 或 `Failed to connect to master`

**排查**:
```bash
# 1. 检查 Master 是否在运行
jps | grep Master

# 2. 检查网络连通性
telnet <master_host> 7077

# 3. 检查防火墙
sudo ufw status
sudo firewall-cmd --list-ports  # CentOS

# 4. 检查 workers 文件
cat $SPARK_HOME/conf/workers
# 确保每行一个主机名，且能 ping 通

# 5. 检查 SSH 免密
ssh <worker_host> "echo ok"
```

### 2.3 Worker 状态为 DEAD

**症状**: Master Web UI 中 Worker 显示 DEAD

**解决**:
```bash
# 重启 Worker
$SPARK_HOME/sbin/stop-worker.sh
$SPARK_HOME/sbin/start-worker.sh spark://<master>:7077

# 如果还是 DEAD，检查：
# 1. Worker 内存是否足够
# 2. 磁盘是否满了
# 3. Worker 超时时间是否太短
```

## 3. YARN 模式问题

### 3.1 Spark on YARN 提交失败

**症状**: `Application application_xxx failed 2 times due to AM Container launch error`

**排查**:
```bash
# 查看 YARN 应用日志
yarn logs -applicationId application_xxx

# 检查 HADOOP_CONF_DIR
echo $HADOOP_CONF_DIR
# 应指向 Hadoop 配置目录

# 检查 HDFS 上的 Spark JAR
hdfs dfs -ls /spark-jars/
# 如果没有，上传：
hdfs dfs -mkdir -p /spark-jars
hdfs dfs -put $SPARK_HOME/jars/* /spark-jars/

# 在 spark-defaults.conf 中设置
echo "spark.yarn.jars hdfs:///spark-jars/*" >> $SPARK_HOME/conf/spark-defaults.conf
```

### 3.2 Container 被 YARN 杀掉

**症状**: `Container killed by YARN for exceeding memory limits`

**原因**: Executor 内存 + Overhead 超过了 YARN 限制

**解决**:
```bash
# 增加 memoryOverhead
spark-submit --conf spark.executor.memoryOverhead=2g ...

# 或调大 YARN 容器内存限制
# yarn-site.xml:
# <property>
#   <name>yarn.nodemanager.resource.memory-mb</name>
#   <value>16384</value>
# </property>
```

### 3.3 History Server 找不到日志

**症状**: History Server 页面空

**解决**:
```bash
# 检查事件日志目录
hdfs dfs -ls /spark-logs/

# 确保 spark-defaults.conf 配置正确
spark.eventLog.enabled true
spark.eventLog.dir hdfs://localhost:9000/spark-logs
spark.history.fs.logDirectory hdfs://localhost:9000/spark-logs

# 重启 History Server
$SPARK_HOME/sbin/stop-history-server.sh
$SPARK_HOME/sbin/start-history-server.sh
```

## 4. K8s 模式问题

### 4.1 ServiceAccount 权限不足

**症状**: `Forbidden!Configured service account doesn't have access`

**解决**:
```bash
# 创建 Spark ServiceAccount 和 RBAC
kubectl -n spark create serviceaccount spark
kubectl -n spark create clusterrolebinding spark-role \
  --clusterrole=edit \
  --serviceaccount=spark:spark
```

### 4.2 镜像拉取失败

**症状**: `ImagePullBackOff` 或 `ErrImagePull`

**解决**:
```bash
# 检查镜像是否存在
docker pull apache/spark:3.5.5

# 或自建镜像
$SPARK_HOME/bin/docker-image-tool.sh -r <registry> -t 3.5.5 build
$SPARK_HOME/bin/docker-image-tool.sh -r <registry> -t 3.5.5 push

# 配置 spark-defaults.conf
spark.kubernetes.container.image <registry>/spark:3.5.5
```

## 5. HA 模式问题

### 5.1 ZooKeeper 连接失败

**症状**: `KeeperErrorCode = ConnectionLoss`

**排查**:
```bash
# 检查 ZK 集群状态
echo "stat" | nc <zk_host> 2181

# 检查 ZK quorum 配置
grep "zookeeper.url" $SPARK_HOME/conf/spark-defaults.conf
# 应为: zk1:2181,zk2:2181,zk3:2181

# 确保 ZK 已启动
/opt/zookeeper/bin/zkServer.sh status
```

### 5.2 Master 无法切换为 Active

**症状**: 两个 Master 都是 Standby

**解决**:
```bash
# 检查 ZK 中的 Spark 状态
/opt/zookeeper/bin/zkCli.sh
> ls /spark

# 清除 ZK 中的旧状态（谨慎！）
> rmr /spark

# 重启所有 Master
$SPARK_HOME/sbin/stop-master.sh
$SPARK_HOME/sbin/start-master.sh
```

## 6. 通用运行时问题

### 6.1 OutOfMemoryError (OOM)

**症状**: `java.lang.OutOfMemoryError: Java heap space`

**解决**:
```bash
# 增加 Executor 内存
--executor-memory 8g

# 增加 Driver 内存（收集数据时）
--driver-memory 4g
--conf spark.driver.maxResultSize=4g

# 使用 mapPartitions 替代 map，减少对象创建
# 使用 broadcast 减少数据传输
```

### 6.2 Shuffle 报错

**症状**: `FetchFailed` 或 `Connection reset by peer`

**解决**:
```bash
# 增加重试次数
--conf spark.shuffle.io.maxRetries=10
--conf spark.shuffle.io.retryWait=10s

# 启用外部 Shuffle 服务
--conf spark.shuffle.service.enabled=true

# 检查网络超时
--conf spark.network.timeout=600s
```

### 6.3 任务卡住不动

**排查**:
```bash
# 查看应用 Web UI (端口 4040)
http://<driver_host>:4040

# 查看 Executor 日志
# 在 Worker 节点:
cat /tmp/spark-<host>-logs/spark-<app_id>-executor-*.out

# 检查数据倾斜
# 如果某个 Task 处理的数据量远大于其他 Task
# 使用 repartition 或 salting 处理倾斜
```

## 7. WSL2 专项问题

### 7.1 Systemd 不可用

**症状**: `Failed to start sshd.service` 或 `System has not been booted with systemd`

**解决**:
```bash
# WSL2 使用 service 命令代替 systemctl
sudo service ssh start

# 或启用 systemd (需要 WSL 0.67.6+)
# 在 /etc/wsl.conf 中添加:
# [boot]
# systemd=true
# 然后在 PowerShell 中: wsl --shutdown
```

### 7.2 内存不足

**症状**: WSL2 中 Spark 运行缓慢或 OOM

**解决**:
```powershell
# 在 Windows PowerShell 中设置 WSL2 内存限制
# 编辑 C:\Users\<user>\.wslconfig:
# [wsl2]
# memory=8GB
# processors=4

# 重启 WSL
wsl --shutdown
wsl
```

### 7.3 磁盘空间

**症状**: WSL2 虚拟磁盘占满 C 盘

**解决**:
```bash
# 清理 Spark 日志
rm -rf /tmp/spark-*

# 压缩 WSL2 虚拟磁盘
# 在 PowerShell 中:
wsl --shutdown
# diskpart
# select vdisk file="C:\Users\<user>\AppData\Local\Packages\...\ext4.vhdx"
# compact vdisk
```

## 8. 常用诊断命令

```bash
# 查看 Spark 版本
$SPARK_HOME/bin/spark-submit --version

# 查看 Spark 配置
$SPARK_HOME/bin/spark-shell --conf spark.driver.extraJavaOptions=-Dlog4j.debug=true

# 查看运行中的应用
$SPARK_HOME/bin/spark-submit --status <appId>

# 查看集群状态
curl http://<master>:8080/json | python3 -m json.tool

# 查看 Master 状态
$SPARK_HOME/bin/spark-class org.apache.spark.deploy.master.Master

# 停止所有服务
$SPARK_HOME/sbin/stop-all.sh
$SPARK_HOME/sbin/stop-history-server.sh
```
