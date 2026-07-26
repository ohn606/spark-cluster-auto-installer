# Spark 生态组件集成指南

本文档介绍 Spark 与 Hive、Kafka、HBase、Delta Lake 的集成配置。
安装器通过 `--extras` 参数自动处理部分步骤，其余需手动完成。

---

## 1. Hive on Spark

### 1.1 概述

Hive on Spark 让 HiveQL 查询使用 Spark 作为执行引擎，比默认的 MapReduce 快 5-10 倍。

### 1.2 前置条件

- Hive 3.1.x 已安装并运行
- Hive Metastore (端口 9083) 可用
- Spark 与 Hive 使用相同的 Hadoop 版本

### 1.3 自动配置

安装器 `--extras hive` 会自动:
- 生成 `conf/hive-site.xml` 配置文件
- 设置 `hive.execution.engine=spark`
- 配置 `hive.metastore.uris`

### 1.4 手动步骤

```bash
# 1. 确保 Hive Metastore 正在运行
hive --service metastore &

# 2. 复制 Hive JAR 到 Spark
cp $HIVE_HOME/lib/hive-exec-*.jar $SPARK_HOME/jars/
cp $HIVE_HOME/lib/hive-metastore-*.jar $SPARK_HOME/jars/
cp $HIVE_HOME/lib/hive-common-*.jar $SPARK_HOME/jars/
cp $HIVE_HOME/lib/libfb303-*.jar $SPARK_HOME/jars/

# 3. 设置 HIVE_HOME
export HIVE_HOME=/opt/hive

# 4. 测试
spark-sql -e "SHOW DATABASES;"
spark-sql -e "CREATE TABLE test_spark (id INT, name STRING) STORED AS ORC;"
spark-sql -e "INSERT INTO TABLE test_spark VALUES (1, 'hello');"
spark-sql -e "SELECT * FROM test_spark;"
```

### 1.5 常见问题

| 问题 | 原因 | 解决方案 |
|------|------|---------|
| Metastore 连接失败 | Thrift 端口未开放 | `hive --service metastore` 启动 |
| 版本不兼容 | Hive 和 Spark JAR 冲突 | 确保 Spark JAR 目录只有一个版本 |
| 找不到 Hive 表 | Warehouse 目录不一致 | 检查 `spark.sql.warehouse.dir` |

---

## 2. Kafka + Spark Structured Streaming

### 2.1 概述

Spark Structured Streaming 可以实时消费 Kafka 数据，支持 exactly-once 语义。

### 2.2 前置条件

- Kafka 3.x 已安装并运行 (端口 9092)
- Topic 已创建

### 2.3 自动配置

安装器 `--extras kafka` 会自动:
- 下载 `spark-sql-kafka-0-10_2.12-3.5.5.jar` 到 `$SPARK_HOME/jars/`

### 2.4 使用示例

```python
# pyspark_kafka_example.py
from pyspark.sql import SparkSession
from pyspark.sql.functions import col, from_json, window
from pyspark.sql.types import StructType, StringType, TimestampType

spark = SparkSession.builder \
    .appName("KafkaStreaming") \
    .config("spark.sql.shuffle.partitions", "10") \
    .getOrCreate()

# Schema for JSON messages
schema = StructType() \
    .add("id", StringType()) \
    .add("event", StringType()) \
    .add("timestamp", TimestampType())

# Read from Kafka
df = spark \
    .readStream \
    .format("kafka") \
    .option("kafka.bootstrap.servers", "localhost:9092") \
    .option("subscribe", "test-topic") \
    .option("startingOffsets", "latest") \
    .load()

# Parse JSON and aggregate
result = df \
    .select(from_json(col("value").cast("string"), schema).alias("data")) \
    .select("data.*") \
    .withWatermark("timestamp", "10 minutes") \
    .groupBy(
        window(col("timestamp"), "5 minutes"),
        col("event")
    ) \
    .count()

# Write to console
query = result \
    .writeStream \
    .outputMode("update") \
    .format("console") \
    .option("truncate", "false") \
    .start()

query.awaitTermination()
```

```bash
# 运行
spark-submit --packages org.apache.spark:spark-sql-kafka-0-10_2.12:3.5.5 \
    pyspark_kafka_example.py
```

### 2.5 常见问题

| 问题 | 原因 | 解决方案 |
|------|------|---------|
| `ClassNotFound: KafkaConsumer` | Kafka JAR 未加载 | 使用 `--packages` 或放到 `jars/` 目录 |
| 消费延迟 | Partition 数少 | 增加 Kafka topic partition 数 |
| 数据丢失 | checkpoint 未配置 | 设置 `.option("checkpointLocation", "/path")` |

---

## 3. HBase + Spark

### 3.1 概述

Spark 可以通过 HBase Connector 读写 HBase 表。

### 3.2 前置条件

- HBase 2.5.x 已安装并运行
- ZooKeeper 正在运行
- 目标表已创建

### 3.3 安装步骤

```bash
# 1. 下载 HBase-Spark Connector
# 访问 https://mvnrepository.com/artifact/org.apache.hbase/hbase-spark
# 选择与 Spark/Scala 版本匹配的版本

# 2. 放到 Spark JAR 目录
cp hbase-spark-*.jar $SPARK_HOME/jars/
cp hbase-client-*.jar $SPARK_HOME/jars/
cp hbase-common-*.jar $SPARK_HOME/jars/
cp hbase-server-*.jar $SPARK_HOME/jars/
cp hbase-protocol-*.jar $SPARK_HOME/jars/
cp hbase-hadoop2-compat-*.jar $SPARK_HOME/jars/

# 3. 复制 hbase-site.xml 到 Spark conf
cp $HBASE_HOME/conf/hbase-site.xml $SPARK_HOME/conf/

# 4. 配置 spark-defaults.conf
cat >> $SPARK_HOME/conf/spark-defaults.conf << 'EOF'
spark.executor.extraClassPath $SPARK_HOME/conf
spark.driver.extraClassPath $SPARK_HOME/conf
spark.executor.extraJavaOptions -Dconfig.file=$SPARK_HOME/conf/hbase-site.xml
EOF
```

### 3.4 使用示例

```python
# pyspark_hbase_example.py
from pyspark.sql import SparkSession

spark = SparkSession.builder.appName("HBaseExample").getOrCreate()

# 定义 HBase 表的 Catalog
catalog = """{
    "table": {"namespace": "default", "name": "my_table"},
    "rowkey": "key",
    "columns": {
        "col0": {"cf": "cf", "col": "col0", "type": "string"},
        "col1": {"cf": "cf", "col": "col1", "type": "double"},
        "col2": {"cf": "cf2", "col": "col2", "type": "int"}
    }
}"""

# 读取 HBase
df = spark.read \
    .format("org.apache.spark.sql.execution.datasources.hbase") \
    .option("hbase.columns.mapping", catalog) \
    .load()

df.show()

# 写入 HBase
df.write \
    .format("org.apache.spark.sql.execution.datasources.hbase") \
    .option("hbase.columns.mapping", catalog) \
    .option("hbase.table", "output_table") \
    .save()
```

---

## 4. Delta Lake

### 4.1 概述

Delta Lake 提供 ACID 事务、时间旅行、Schema 演进等数据湖能力。

### 4.2 自动配置

安装器 `--extras delta` 会自动:
- 下载 `delta-spark_2.12-3.2.0.jar` 到 `$SPARK_HOME/jars/`
- 下载 `delta-storage-2.12-3.2.0.jar` 到 `$SPARK_HOME/jars/`

### 4.3 手动配置

在 `spark-defaults.conf` 中添加:

```properties
# Delta Lake 配置
spark.sql.extensions io.delta.sql.DeltaSparkSessionExtension
spark.sql.catalog.spark_catalog org.apache.spark.sql.delta.catalog.DeltaCatalog
```

### 4.4 使用示例

```python
# pyspark_delta_example.py
from pyspark.sql import SparkSession

spark = SparkSession.builder \
    .appName("DeltaLakeExample") \
    .config("spark.sql.extensions", "io.delta.sql.DeltaSparkSessionExtension") \
    .config("spark.sql.catalog.spark_catalog", "org.apache.spark.sql.delta.catalog.DeltaCatalog") \
    .getOrCreate()

# 创建 Delta 表
spark.sql("""
    CREATE TABLE IF NOT EXISTS events (
        id STRING,
        event_type STRING,
        value DOUBLE,
        timestamp TIMESTAMP
    ) USING DELTA
    LOCATION '/data/delta/events'
""")

# 插入数据
spark.sql("INSERT INTO events VALUES ('1', 'click', 1.0, current_timestamp())")

# 查询
spark.sql("SELECT * FROM events").show()

# 时间旅行
spark.sql("DESCRIBE HISTORY events").show()
spark.sql("SELECT * FROM events VERSION AS OF 0").show()

# 更新和删除 (ACID)
spark.sql("UPDATE events SET value = 2.0 WHERE id = '1'")
spark.sql("DELETE FROM events WHERE value < 0")

# 合并 (Upsert)
spark.sql("""
    MERGE INTO events AS target
    USING updates AS source
    ON target.id = source.id
    WHEN MATCHED THEN UPDATE SET *
    WHEN NOT MATCHED THEN INSERT *
""")
```

---

## 5. 组件版本对照表

| 组件 | 版本 | 与 Spark 3.5.x 兼容 |
|------|------|---------------------|
| Hive | 3.1.3 | ✅ |
| Kafka | 3.7.0 | ✅ |
| HBase | 2.5.6 | ✅ (需 hbase-spark 2.5.x) |
| Delta Lake | 3.2.0 | ✅ |
| ZooKeeper | 3.8.3 | ✅ |
| Hadoop | 3.3.6 | ✅ |

---

## 6. 一键安装所有生态组件

```bash
# 安装 Spark + Hive + Kafka + HBase + Delta
python3 scripts/spark_installer.py \
    --mode standalone \
    --extras hive,kafka,hbase,delta \
    --format

# 安装 HA 模式 + Kafka 流处理
python3 scripts/spark_installer.py \
    --mode ha \
    --nodes "m1:10.0.0.1 m2:10.0.0.2 w1:10.0.0.3 w2:10.0.0.4" \
    --master-hosts "m1,m2" \
    --zk-quorum "m1:2181,m2:2181,w1:2181" \
    --extras kafka,delta
```
