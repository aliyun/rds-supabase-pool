---
name: pool-supabase-deploy
description: 通过资源门户 API Token 获取 RDS Supabase 实例的部署上下文，并复用 rds-supabase-builder 完成建表、RLS、CRUD 验证与 Edge Function 部署。当用户要求在自己的池化 Supabase 实例上部署应用、建表或发布函数时使用；不要用于管理端池运维。
---

# pool-supabase-deploy

给使用者提供一个"薄入口"：从资源门户拿实例地址与密钥，再把具体建表/函数工作交给 `rds-supabase-builder`。

## 前置

- 已安装 `rds-supabase-builder`（提供 `scripts/check_conn.py`、`run_sql.py`、`crud.py`、`verify_rls.py`、`functions.py`）。
- 使用者在门户创建了 API Token，至少包含 `instances:read`、`credentials:read`；部署函数还需要 `instances:apply`（标记活动）。
- Agent 出口 IP 已加入实例白名单，或实例已开放公网访问。

环境变量（不要把 Token 写进仓库或日志）：

```bash
export POOL_DEPLOY_URL="https://<控制面域名>/functions/v1/pool-api"
export POOL_DEPLOY_TOKEN="pctl_xxx"
```

## 1. 拉取部署上下文

```bash
python3 scripts/fetch_deploy_context.py \
  --instance <instance_id> \
  --env-file .deploy.env
```

脚本调用：

```
GET {POOL_DEPLOY_URL}/api/v1/portal/instances/<instance_id>/deploy-context
Authorization: Bearer <POOL_DEPLOY_TOKEN>
```

成功后 `.deploy.env`（0600）包含：

```
RDS_SUPABASE_URL=https://<实例域名>
RDS_SUPABASE_ANON_KEY=...
RDS_SUPABASE_SERVICE_KEY=...
```

标准输出只显示脱敏信息；`--print-env` 会把密钥打到 stdout，仅在受控终端使用。

## 2. 校验连通与密钥

```bash
set -a; . ./.deploy.env; set +a
python3 <rds-supabase-builder>/scripts/check_conn.py
```

预期：service key 访问 `/pg/tables` 返回 200；anon key 访问 `/rest/v1/` 返回 200 且访问 `/pg/*` 返回 403。

## 3. 建表、RLS、CRUD、函数

按 `rds-supabase-builder` 的流程执行，例如：

```bash
python3 <rds-supabase-builder>/scripts/run_sql.py --sql "create table if not exists public.todos (...)"
python3 <rds-supabase-builder>/scripts/run_sql.py --sql "alter table public.todos enable row level security"
python3 <rds-supabase-builder>/scripts/run_sql.py --sql "create policy ... using (user_id = auth.uid())"
python3 <rds-supabase-builder>/scripts/verify_rls.py --table todos --insert-json '{"title":"probe"}'
python3 <rds-supabase-builder>/scripts/functions.py deploy --slug hello --file ./index.ts
python3 <rds-supabase-builder>/scripts/functions.py invoke --slug hello --data '{"msg":"hi"}'
```

## 4. 收尾

- 部署成功后删除 `.deploy.env`（`rm -f .deploy.env`）。
- 提醒使用者：Service Key 只允许在服务端使用；前端只能使用 anon key + RLS。
- 若需要刷新实例活动时间，可 `poolctl mark-active <app>` 或在门户点击“标记为使用中”。

## 常见错误

| 现象 | 处理 |
| --- | --- |
| 403 部署上下文包含服务端密钥，仅支持 API Token 调用 | 不能使用浏览器 Cookie，必须用 `Authorization: Bearer pctl_...` |
| 409 网络白名单尚未就绪 | 等门户网络状态变为 applied，或让使用者把 Agent 出口 IP 加入白名单 |
| 409 实例尚未开放公网 HTTPS 入口 | 在门户把网络模式切换为公网，或改用可访问的 VPC 地址（当前上下文只下发公网 URL） |
| 401/403 访问 Supabase | 检查 Token scope、实例归属与密钥是否对应该实例 |
| RLS 查到 0 行 | 检查策略 `USING` / `WITH CHECK` 与 JWT 用户 |