#!/usr/bin/env python3
"""Fetch deploy context for a pooled RDS Supabase instance.

Uses a portal API token (pctl_...) to call:
  GET {POOL_DEPLOY_URL}/api/v1/portal/instances/{instance_id}/deploy-context

Writes RDS_SUPABASE_* variables into a 0600 env file by default.
Only masked values are printed, so secrets never land in logs.
"""
from __future__ import annotations

import argparse
import json
import os
import stat
import sys
import urllib.error
import urllib.request
from pathlib import Path


def mask(value: str) -> str:
    if not value:
        return ""
    if len(value) <= 12:
        return "***"
    return f"{value[:6]}...{value[-4:]}"


def fetch(url: str, token: str, instance_id: str, timeout: int = 30) -> dict:
    endpoint = f"{url.rstrip('/')}/api/v1/portal/instances/{instance_id}/deploy-context"
    request = urllib.request.Request(
        endpoint,
        method="GET",
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8", errors="replace")
        try:
            detail = json.loads(raw).get("detail") or raw
        except json.JSONDecodeError:
            detail = raw or exc.reason
        raise SystemExit(f"HTTP {exc.code}: {detail}") from exc
    except urllib.error.URLError as exc:
        raise SystemExit(f"无法连接门户 API：{exc.reason}") from exc


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default=os.environ.get("POOL_DEPLOY_URL", ""), help="门户 API Base，例如 https://host/functions/v1/pool-api")
    parser.add_argument("--token", default=os.environ.get("POOL_DEPLOY_TOKEN", ""), help="API Token（建议用环境变量）")
    parser.add_argument("--instance", required=True, help="实例 ID")
    parser.add_argument("--env-file", default=".deploy.env", help="输出 env 文件路径，默认 .deploy.env")
    parser.add_argument("--print-env", action="store_true", help="把 export 行打印到 stdout（仅在受控终端使用）")
    parser.add_argument("--json", action="store_true", help="输出完整上下文 JSON（包含密钥）")
    args = parser.parse_args()

    if not args.url or not args.token:
        raise SystemExit("缺少 --url（或 POOL_DEPLOY_URL）和 --token（或 POOL_DEPLOY_TOKEN）")

    context = fetch(args.url, args.token, args.instance)
    required = ["supabase_url", "anon_key", "service_key"]
    missing = [key for key in required if not context.get(key)]
    if missing:
        raise SystemExit(f"部署上下文缺少字段：{', '.join(missing)}")

    if args.json:
        print(json.dumps(context, ensure_ascii=False, indent=2))
    else:
        print(f"实例        {context.get('instance_id')}")
        print(f"应用        {context.get('app_name') or '-'} ({context.get('app_id') or '-'})")
        print(f"地域        {context.get('region_id')}")
        print(f"Supabase    {context.get('supabase_url')}")
        print(f"Anon Key    {mask(str(context.get('anon_key')))}")
        print(f"Service Key {mask(str(context.get('service_key')))}")
        print(f"网络        {context.get('network', {}).get('mode')} / {context.get('network', {}).get('state')}")

    env_lines = [
        f"export RDS_SUPABASE_URL={shell_quote(str(context['supabase_url']))}",
        f"export RDS_SUPABASE_ANON_KEY={shell_quote(str(context['anon_key']))}",
        f"export RDS_SUPABASE_SERVICE_KEY={shell_quote(str(context['service_key']))}",
    ]
    if args.print_env:
        print("\n".join(env_lines))
    elif args.env_file:
        path = Path(args.env_file)
        path.write_text("\n".join(env_lines) + "\n", encoding="utf-8")
        path.chmod(stat.S_IRUSR | stat.S_IWUSR)
        print(f"已写入 {path}（0600）。使用后请删除。")


def shell_quote(value: str) -> str:
    if not value:
        return "''"
    if all(char.isalnum() or char in "._:/@%+-" for char in value):
        return value
    return "'" + value.replace("'", "'\"'\"'") + "'"


if __name__ == "__main__":
    main()