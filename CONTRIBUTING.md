# 贡献指南

感谢你考虑为 Spark Cluster Auto Installer 做出贡献！本文档描述了如何参与项目开发和提交代码。

## 开发环境搭建

### 前提条件

- Python 3.8+
- Bash 5.0+
- Git
- Docker（可选，用于测试）

### 克隆仓库

```bash
git clone https://github.com/ohn606/spark-cluster-auto-installer.git
cd spark-cluster-auto-installer
```

### 代码结构

```
spark-cluster-auto-installer/
├── SKILL.md                          # WorkBuddy 技能定义
├── scripts/                          # 执行脚本
│   ├── spark_installer.py            # Python 主编排器
│   ├── env_detect.sh                 # 环境检测
│   ├── setup_prereqs.sh              # 前置安装
│   ├── deploy_remote.sh              # 远程部署
│   ├── start_cluster.sh              # 集群启动
│   └── verify_cluster.sh             # 健康检查
├── references/                       # 参考文档
├── assets/                           # 配置模板
└── *.md                              # GitHub 文档
```

## 代码规范

### Python 风格

- 遵循 [PEP 8](https://peps.python.org/pep-0008/) 编码规范
- 使用 `argparse` 处理命令行参数
- 异常处理使用具体异常类型，不要使用 `except:`
- 类型提示（Type Hints）推荐但不是强制
- 行长度不超过 100 字符

### Bash 风格

- 脚本头使用 `#!/usr/bin/env bash`
- 启用 `set -euo pipefail`
- 函数命名：小写 + 下划线（`detect_os()`）
- 变量命名：大写 + 下划线（`JAVA_HOME`）
- 本地变量使用 `local` 声明

### 模板风格

- 模板文件扩展名使用 `.tpl`
- 变量占位符使用 `{{VAR_NAME}}`
- 条件块使用 `{{#FLAG}}...{{/FLAG}}`
- 新模板需要在 `spark_installer.py` 的 `generate_config()` 中注册

## 提交规范

使用 [Conventional Commits](https://www.conventionalcommits.org/) 格式：

```
<type>(<scope>): <description>

[optional body]

[optional footer]
```

### 类型

| 类型 | 说明 |
|------|------|
| `feat` | 新功能 |
| `fix` | 修复 Bug |
| `docs` | 文档更改 |
| `style` | 代码格式（不影响功能） |
| `refactor` | 代码重构 |
| `perf` | 性能优化 |
| `test` | 添加或修改测试 |
| `chore` | 构建/工具/依赖更改 |

### 示例

```
feat(installer): add support for Spark 3.5.6
fix(deploy): handle SSH timeout on slow network
docs(readme): add K8s mode example
refactor(template): extract variable resolution to helper
```

## Pull Request 流程

1. **Fork 仓库** — 点击 GitHub 页面右上角的 Fork 按钮
2. **创建分支** — `git checkout -b feat/my-feature`
3. **修改代码** — 遵循代码规范
4. **本地测试** — 运行测试套件

```bash
# 测试 Python 语法
python3 -m py_compile scripts/spark_installer.py

# 测试 Bash 语法
bash -n scripts/env_detect.sh
bash -n scripts/setup_prereqs.sh
bash -n scripts/deploy_remote.sh
bash -n scripts/start_cluster.sh
bash -n scripts/verify_cluster.sh

# 模拟安装（dry-run）
python3 scripts/spark_installer.py --dry-run --mode standalone

# 用 Docker 测试完整安装
docker run --rm -it ubuntu:22.04 bash
# 在容器内执行安装
```

5. **提交更改** — `git commit -m "feat: add my feature"`
6. **推送到 Fork** — `git push origin feat/my-feature`
7. **创建 PR** — 在 GitHub 打开 Pull Request，描述变更内容

### PR 模板

```markdown
## 描述

[描述你做了什么修改]

## 类型

- [ ] 新功能 (feat)
- [ ] 修复 (fix)
- [ ] 文档 (docs)
- [ ] 重构 (refactor)
- [ ] 性能 (perf)
- [ ] 其他

## 测试

- [ ] Python 语法检查通过
- [ ] Bash 语法检查通过
- [ ] dry-run 模式通过
- [ ] 已在真实环境测试

## 关联 Issue

Fixes #[issue_number]
```

## 测试清单

在提交 PR 前，请确保：

### Python 脚本

- [ ] `python3 -m py_compile scripts/spark_installer.py` 无错误
- [ ] `python3 -c "import sys; sys.path.insert(0, 'scripts'); import spark_installer"` 无错误
- [ ] `python3 scripts/spark_installer.py --help` 显示帮助
- [ ] `python3 scripts/spark_installer.py --dry-run --mode standalone` 显示计划

### Shell 脚本

- [ ] `bash -n scripts/env_detect.sh` 无语法错误
- [ ] `bash -n scripts/setup_prereqs.sh` 无语法错误
- [ ] `bash -n scripts/deploy_remote.sh` 无语法错误
- [ ] `bash -n scripts/start_cluster.sh` 无语法错误
- [ ] `bash -n scripts/verify_cluster.sh` 无语法错误
- [ ] `shellcheck scripts/*.sh` 无严重问题

### 文档

- [ ] SKILL.md 描述准确
- [ ] README.md 示例可运行
- [ ] CHANGELOG.md 已更新
- [ ] 新功能添加了对应参考文档

## 贡献方向

我们欢迎以下类型的贡献：

- **新功能**：更多 Spark 版本支持、更多生态组件、更多部署平台
- **性能优化**：更快的模板渲染、更高效的远程部署、更精确的资源检测
- **文档**：更多的使用示例、更清晰的配置说明、更完善的故障排除
- **测试**：单元测试、集成测试、Docker 自动化测试
- **Bug 修复**：环境兼容性问题、边缘情况处理、错误消息优化

## 问题反馈

遇到 Bug 或有功能建议，请 [创建 Issue](https://github.com/ohn606/spark-cluster-auto-installer/issues/new) 并填写：

1. 环境信息（OS、Java 版本、Spark 版本）
2. 问题和重现步骤
3. 期望行为和实际行为
4. 相关日志或截图
