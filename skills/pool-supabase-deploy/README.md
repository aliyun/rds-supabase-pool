# pool-supabase-deploy

使用者侧的薄 Skill：从资源门户用 PAT 获取部署上下文，再把建表、RLS、Edge Function 交给 `rds-supabase-builder`。

## 文件

- `SKILL.md`：Agent 主流程与常见错误
- `scripts/fetch_deploy_context.py`：调用门户 `deploy-context`，写入 0600 的 `.deploy.env`
- 依赖：`rds-supabase-builder` 技能包

## 安装

发布时生成的 zip 会同时包含 `pool-supabase-deploy/` 和 `rds-supabase-builder/`（如果提供了 builder 包）。解压后把两个目录一起复制到 Agent 的 skills 目录，例如：

```bash
# Qoder 全局
cp -R pool-supabase-deploy rds-supabase-builder ~/.qoder/skills/
# 或项目级
cp -R pool-supabase-deploy rds-supabase-builder <项目>/.qoder/skills/
```

如果拿到的是源码目录或仅含本 Skill 的包，还需要单独安装 `rds-supabase-builder`。部分 Agent 的 zip 安装器只识别单 Skill 包；遇到这种情况请先解压合并包，再分别复制两个目录。安装后 `/skills reload`（或重启）生效。

## 环境

```bash
export POOL_DEPLOY_URL="https://<控制面域名>/functions/v1/pool-api"
export POOL_DEPLOY_TOKEN="pctl_xxx"
```

Token 至少需要 `instances:read`、`credentials:read`；Agent 出口 IP 需在实例白名单中。

## 打包发布

在仓库根目录执行：

```bash
RDS_SUPABASE_BUILDER_ZIP=/path/to/rds-supabase-builder-v1.1.3.zip \
  ./scripts/build-skill-release.sh v0.1.5
```

产物在 `edge/.build/release/`：`pool-supabase-deploy-v0.1.5.zip` 和 `.sha256`，zip 内同时包含两个 Skill。UI 构建会把同一个包放到 `frontend/public/skills/`，由 `pool-ui` 同源提供；产物不含任何密钥或实例地址。

## 安全

- Service Key 只允许在 Agent/服务端使用，不进入前端、仓库和日志。
- `fetch_deploy_context.py` 默认只打印脱敏信息；`.deploy.env` 用完立即删除。
- `--json` 和 `--print-env` 会输出完整密钥，仅在受控终端使用。