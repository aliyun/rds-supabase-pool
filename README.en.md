# RDS Supabase Pool Console

[中文](README.md) | English

RDS Supabase Pool Console is an experimental control plane for pre-warming Supabase instances into a cold pool and allocating them on demand. Instances are created in the background, frozen in the pool and woken up when an application requests one, avoiding the wait of creating an instance from scratch.

![Admin console in mock mode](docs/images/dashboard-mock.png)

> **Experimental.** This project is not production-ready and provides no SLA.
>
> **Not an official Supabase product.** This project is an Alibaba Cloud open-source project and is not affiliated with, endorsed by, or sponsored by Supabase, Inc.
>
> **Cost warning.** `mock` mode does not create business PG/Supabase resources. `real` mode creates billable cloud resources. Use a dedicated test account and budget alerts. The public `bootstrap.sh` defaults to `mock`.

## Features

- Multi-region single-tenant and shared PostgreSQL pools.
- Prewarm -> cold pool -> allocate/wake -> return lifecycle.
- Shared PostgreSQL discovery, creation, capacity ratio management and optional cloud deletion.
- Admin console and user portal with separate permission boundaries.
- PAT authentication and `poolctl` CLI for user automation.
- Task orchestration, retries, self-healing, API audit and pool cost views.
- Real and mock cloud adapters.
- Agent Runtime is enabled by default for newly prewarmed pooled instances and on return when needed.
- PostgreSQL tags can be set at creation and fully synchronized for existing single and shared PGs.
- Users can view Studio and Agent Runtime URLs; Studio credentials are generated per instance with audited reveal and return-time initialization.
- Application metadata (name, description, owner, space) is stored independently from resource instances; descriptions are editable.
- Per-user quotas and personal spaces: `per_app` is unlimited by default with an optional quota; `per_space` provides a logical allowance, one app per instance, and expansion requests with admin approval.
- Suspected-idle reminders based on portal activity, delivered to DingTalk through an outbox; no automatic reclaim, and users can mark an app as active.
- Agent deployment entry: a deploy-context API plus the `pool-supabase-deploy` skill lets agents fetch endpoints and keys with a PAT, then reuse `rds-supabase-builder` for DDL, RLS and Edge Functions.

## Architecture

```mermaid
flowchart LR
  Admin["Admin console"] --> UI["pool-ui<br/>Edge Function"]
  User["User portal / poolctl"] --> UI
  UI --> API["pool-api<br/>Edge Function"]
  Admin --> API
  User --> API
  API --> DB[("Control PostgreSQL")]
  API --> RDS["RDS / RdsAi OpenAPI"]
  RDS --> PG["PostgreSQL"]
  RDS --> SB["Supabase instances"]
```

The control plane runs on RDS Supabase Edge Functions. `pg_cron` and `pg_net`
drive the worker. See [docs/architecture.md](docs/architecture.md) for details.

## Quick start

Prerequisites:

- An existing RDS Supabase control-plane instance with Agent Runtime enabled.
- An HTTPS domain or reachable instance endpoint.
- Python 3.9+, Node.js 20.19+, npm, curl, bash (Node/npm are only required for source UI builds; not required when using a release artifact).
- Alibaba Cloud RAM AK/SK with the permissions in [docs/deployment.md](docs/deployment.md).

```bash
export DEPLOY_UI="release"
export POOL_UI_RELEASE_TAG="v0.1.5"

export INSTANCE_NAME="ra-supabase-xxxxxxxx"
export POOL_ADMIN_PASSWORD="<strong-password>"
export ALIBABA_CLOUD_ACCESS_KEY_ID="<ram-access-key-id>"
export ALIBABA_CLOUD_ACCESS_KEY_SECRET="<ram-access-key-secret>"
export REGION="cn-hangzhou"
export CLOUD_MODE="mock"

# Optional: enable DingTalk alerts. Leave unset to keep alerts internal only.
export DINGTALK_WEBHOOK="https://oapi.dingtalk.com/robot/send?access_token=..."
export DINGTALK_SECRET="SEC..."   # required only for a signed robot

./edge/bootstrap.sh
```

> Release mode requires `pool-ui-v0.1.5.ts` and its `.sha256` to be uploaded to the corresponding GitHub Release.
> For development or before a release exists, use `DEPLOY_UI=source ./edge/bootstrap.sh` (requires Node/npm).
> To update the API only, use `DEPLOY_UI=0 ./edge/bootstrap.sh`.

The script resolves the instance endpoint and service key, creates
`pool_admin` / `pool_control`, writes Edge Secrets, deploys `pool-api` and
`pool-ui`, installs the scheduler and runs a health check.

Open:

```text
Admin console:  https://<domain>/functions/v1/pool-ui/
User portal:    https://<domain>/functions/v1/pool-ui/portal
API:            https://<domain>/functions/v1/pool-api/api
```

For real cloud resources, explicitly set `CLOUD_MODE=real` and accept the cost
risk. See [docs/deployment.en.md](docs/deployment.en.md) for the concise
English deployment guide and [docs/deployment.md](docs/deployment.md) for the
full guide.

## Upgrade / recover an existing instance

There is no need to rerun `bootstrap.sh` on an existing instance. With `edge/.bootstrap.env`, select the release UI and version explicitly (the file may still pin an older tag):

```bash
DEPLOY_UI="release" \
POOL_UI_RELEASE_TAG="v0.1.5" \
./edge/upgrade.sh
```

To keep the UI settings saved in `.bootstrap.env`, you can also run `./edge/upgrade.sh` directly. The script updates `pool-api`, `pool-ui`, `pool-notifier` and the watchdog, and runs a health check.

Without `.bootstrap.env`, provide the instance name, region and AK/SK:

```bash
DEPLOY_UI="release" \
POOL_UI_RELEASE_TAG="v0.1.5" \
INSTANCE_NAME="ra-xxxxxxxx" \
REGION="cn-shanghai" \
ALIBABA_CLOUD_ACCESS_KEY_ID="<AK>" \
ALIBABA_CLOUD_ACCESS_KEY_SECRET="<SK>" \
WORKER_TOKEN="<existing worker token>" \
./edge/upgrade.sh
```

If the existing `WORKER_TOKEN` is unavailable, there is no need to recover it. Reset it with:

```bash
DEPLOY_UI="release" \
POOL_UI_RELEASE_TAG="v0.1.5" \
INSTANCE_NAME="ra-xxxxxxxx" \
REGION="cn-shanghai" \
ALIBABA_CLOUD_ACCESS_KEY_ID="<AK>" \
ALIBABA_CLOUD_ACCESS_KEY_SECRET="<SK>" \
RESET_WORKER_TOKEN=1 \
./edge/upgrade.sh
```

The script generates a new token, updates the Edge Secret, redeploys and re-hooks the scheduler. The old token stops working after the upgrade and background tasks may pause for about a minute, but task records are preserved; JWT secrets, database passwords and pool data are not changed.

To add or replace DingTalk alerting:

```bash
DINGTALK_WEBHOOK="https://..." DINGTALK_SECRET="SEC..." ./edge/upgrade.sh
```

After a no-bootstrap upgrade, the script saves the deployment coordinates and token to `.bootstrap.env` (0600, ignored by Git). Do not use `bootstrap.sh` for upgrades or recovery on an existing instance.

## User API and CLI

Create a PAT in the portal, then:

```bash
python3 -m pip install -e cli
poolctl login --url https://<domain>/functions/v1/pool-api --token pctl_xxx
poolctl regions
poolctl apply --region cn-hangzhou --mode shared --app my-app \
  --description "Orders backend" --allow-cidr 203.0.113.10/32 --wait
poolctl connect my-app --env
poolctl network my-app
poolctl describe my-app --text "Orders and inventory service"
poolctl mark-active my-app
poolctl space
poolctl space --request 2 --message "Two new business apps"
poolctl release my-app --yes --wait
```

`space` is only available to `per_space` accounts; `per_app` accounts receive
"personal space not enabled".

### Agent deployment skill

The portal's Deploy entry generates an agent prompt. The companion skill lives
in `skills/pool-supabase-deploy`: it fetches `deploy-context` with a PAT and
reuses `rds-supabase-builder` (`run_sql.py`, `functions.py`, `verify_rls.py`).
Install both skills for the agent and set `POOL_DEPLOY_URL` and
`POOL_DEPLOY_TOKEN` in its environment; never commit the token.

Run:

```bash
RDS_SUPABASE_BUILDER_ZIP=/path/to/rds-supabase-builder-v1.1.3.zip \
  ./scripts/build-skill-release.sh v0.1.5
```

This produces `pool-supabase-deploy-v0.1.5.zip` and its `.sha256`. The archive
contains both `pool-supabase-deploy` and `rds-supabase-builder`. UI builds stage
the same package under `frontend/public/skills/`, so `pool-ui` can serve it
same-origin. The portal keeps "copy deployment prompt" as the primary action
and offers the complete package as an optional download.

Use `--public` for all-Internet access when the pool policy allows it. Cold
instances and returns reset the Supabase instance allowlist to `127.0.0.1`.
See [docs/api.md](docs/api.md).

## Monitoring and alerts

The control plane records heartbeats for the `pool-api` request layer and the background worker chain. A `pg_cron` watchdog in `supabase_db` writes stale-heartbeat events to `alert_outbox`; a separate `pool-notifier` Edge Function sends DingTalk alerts and recovery notices.

- **`DINGTALK_WEBHOOK` is the external alert switch.** When set, DingTalk delivery is enabled. When omitted, heartbeats, the watchdog and the outbox remain active, but the notifier is not called and the main service is unaffected.
- `DINGTALK_SECRET` is only required when the robot uses signing; a keyword-secured robot does not need it.
- For a new deployment, pass both optional values to `bootstrap.sh`; it writes them to Edge Secrets.
- For an existing deployment, use `./edge/upgrade.sh`. It updates `pool-api` / `pool-ui` / `pool-notifier` and re-hooks the watchdog. Except for an explicit `RESET_WORKER_TOKEN=1`, it does not change Edge Secrets; to add or replace the webhook, run:

```bash
DINGTALK_WEBHOOK="https://..." DINGTALK_SECRET="SEC..." ./edge/upgrade.sh
```

The optional secrets are updated only when `DINGTALK_WEBHOOK` is explicitly provided; otherwise the existing configuration is preserved.
- With no webhook configured, failed delivery does not affect the service; `alert_outbox` remains available for inspection.
- **Suspected-idle reminders** are configured under Settings (enable flag, threshold, repeat period). The worker scans portal activity for `InUse` applications, writes `idle_reminder_outbox`, and `pool-notifier` delivers the message. Nothing is stopped or reclaimed automatically.
- `pool-ui` is a static function and has no heartbeat; monitor it with cloud monitoring or an external uptime check.

Alert text is written for customers: impact and recommended action come first; internal identifiers and heartbeat timestamps are at the end. A recovery notice is sent when service health returns.

## Security

- Keep AK/SK, service keys, JWT secrets and database passwords in Edge Secrets or a local `0600` file. Never commit them.
- `edge/.bootstrap.env` is ignored by Git and contains deployment secrets.
- Supabase instance allowlists are stored in the dedicated `pool_white` group; the instance's `default` group and VPC rules are left untouched.
- Admin sessions use HttpOnly cookies; PATs are stored as hashes with scopes and expiry.
- Users can only access their own instances. Only admins can delete resources.
- Do not publish real credentials, instance IDs or customer data in public content.

## Development

```bash
cd frontend && npm ci && npm test && npm run build
uvx ruff check cli edge
python3 -m unittest discover -s cli/tests -v
```

A local mock development path is documented in [docs/development.md](docs/development.md).

## License

Copyright 2026 Alibaba Cloud.

Apache License 2.0. See [LICENSE](LICENSE).
