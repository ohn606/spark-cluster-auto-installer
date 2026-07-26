# ============================================================
# log4j2.properties - Spark logging configuration (Spark 3.3+)
# Template variables:
#   {{LOG_LEVEL}} - Root log level (INFO/WARN/ERROR/DEBUG)
# ============================================================

# --- Root logger ---
rootLogger.level = {{LOG_LEVEL}}
rootLogger.appenderRef.stdout.ref = STDOUT
rootLogger.appenderRef.file.ref = FILE

# --- Console appender ---
appender.console.type = Console
appender.console.name = STDOUT
appender.console.target = SYSTEM_OUT
appender.console.layout.type = PatternLayout
appender.console.layout.pattern = %d{yy/MM/dd HH:mm:ss} %p %c{1}: %m%n
appender.console.filter.threshold.type = ThresholdFilter
appender.console.filter.threshold.level = INFO

# --- Rolling file appender ---
appender.file.type = RollingFile
appender.file.name = FILE
appender.file.fileName = {{SPARK_LOG_DIR}}/spark-${sys:spark.app.name:-unknown}.log
appender.file.filePattern = {{SPARK_LOG_DIR}}/spark-%d{yyyy-MM-dd}-%i.log.gz
appender.file.layout.type = PatternLayout
appender.file.layout.pattern = %d{yyyy-MM-dd HH:mm:ss.SSS} %-5p %c{1} - %m%n
appender.file.policies.type = Policies
appender.file.policies.time.type = TimeBasedTriggeringPolicy
appender.file.policies.time.interval = 1
appender.file.policies.time.modulate = true
appender.file.policies.size.type = SizeBasedTriggeringPolicy
appender.file.policies.size.size = 100MB
appender.file.strategy.type = DefaultRolloverStrategy
appender.file.strategy.max = 10

# --- Spark package loggers ---
logger.spark.name = org.apache.spark
logger.spark.level = {{LOG_LEVEL}}
logger.spark.repl.name = org.apache.spark.repl.SparkILoop
logger.spark.repl.level = {{LOG_LEVEL}}
logger.spark.scheduler.name = org.apache.spark.scheduler
logger.spark.scheduler.level = INFO
logger.spark.storage.name = org.apache.spark.storage
logger.spark.storage.level = WARN
logger.spark.network.name = org.apache.spark.network
logger.spark.network.level = WARN
logger.spark.shuffle.name = org.apache.spark.shuffle
logger.spark.shuffle.level = WARN
logger.spark.sql.name = org.apache.spark.sql
logger.spark.sql.level = INFO
logger.spark.sql.thriftserver.name = org.apache.spark.sql.hive.thriftserver
logger.spark.sql.thriftserver.level = WARN

# --- Spark streaming ---
logger.spark.streaming.name = org.apache.spark.streaming
logger.spark.streaming.level = INFO

# --- Jetty ---
logger.jetty.name = org.spark_project.jetty
logger.jetty.level = WARN

# --- Parquet / ORC ---
logger.parquet.name = org.apache.parquet
logger.parquet.level = WARN
logger.orc.name = org.apache.orc
logger.orc.level = WARN

# --- Hadoop ---
logger.hadoop.name = org.apache.hadoop
logger.hadoop.level = WARN
logger.hive.name = org.apache.hive
logger.hive.level = WARN

# --- Reduce log noise ---
logger.io.netty.name = io.netty
logger.io.netty.level = WARN
logger.org.apache.zookeeper.name = org.apache.zookeeper
logger.org.apache.zookeeper.level = WARN
logger.org.apache.curator.name = org.apache.curator
logger.org.apache.curator.level = WARN
