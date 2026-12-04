#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TAG="${1:-}"
if [ -z "$TAG" ]; then
  echo "用法：$0 <release-tag> [output-dir] [builder-zip]" >&2
  echo "例如：$0 v0.1.5 edge/.build/release rds-supabase-builder-v1.1.3.zip" >&2
  exit 1
fi
case "$TAG" in
  *[!A-Za-z0-9._-]*)
    echo "release tag 含有不支持的字符：$TAG" >&2
    exit 1
    ;;
esac
command -v zip >/dev/null 2>&1 || { echo "缺少命令：zip" >&2; exit 1; }

OUT_DIR="${2:-$ROOT/edge/.build/release}"
BUILDER_ZIP="${3:-${RDS_SUPABASE_BUILDER_ZIP:-}}"
if [ -z "$BUILDER_ZIP" ] && [ "${ALLOW_THIN_SKILL:-0}" != "1" ]; then
  echo "缺少 rds-supabase-builder 包。请设置 RDS_SUPABASE_BUILDER_ZIP=/path/to/rds-supabase-builder-v1.1.3.zip；" >&2
  echo "仅开发调试需要薄包时，显式设置 ALLOW_THIN_SKILL=1。" >&2
  exit 1
fi
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
ARTIFACT="$OUT_DIR/pool-supabase-deploy-${TAG}.zip"
rm -f "$ARTIFACT"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$ROOT/skills/pool-supabase-deploy" "$STAGE/"
if [ -n "$BUILDER_ZIP" ]; then
  if [ ! -f "$BUILDER_ZIP" ]; then
    echo "builder 包不存在：$BUILDER_ZIP" >&2
    exit 1
  fi
  command -v unzip >/dev/null 2>&1 || { echo "缺少命令：unzip" >&2; exit 1; }
  unzip -q "$BUILDER_ZIP" -d "$STAGE"
  if [ ! -f "$STAGE/rds-supabase-builder/SKILL.md" ]; then
    echo "builder 包结构不符合预期：缺少 rds-supabase-builder/SKILL.md" >&2
    exit 1
  fi
else
  echo "警告：ALLOW_THIN_SKILL=1，本次只打包 pool-supabase-deploy，客户需另行安装 builder。" >&2
fi

INCLUDE_DIRS=(pool-supabase-deploy)
[ -d "$STAGE/rds-supabase-builder" ] && INCLUDE_DIRS+=(rds-supabase-builder)
(
  cd "$STAGE"
  zip -qr "$ARTIFACT" "${INCLUDE_DIRS[@]}" \
    -x '*/__pycache__/*' '*.pyc' '*.DS_Store'
)

if command -v sha256sum >/dev/null 2>&1; then
  (cd "$OUT_DIR" && sha256sum "pool-supabase-deploy-${TAG}.zip" > "pool-supabase-deploy-${TAG}.zip.sha256")
elif command -v shasum >/dev/null 2>&1; then
  (cd "$OUT_DIR" && shasum -a 256 "pool-supabase-deploy-${TAG}.zip" > "pool-supabase-deploy-${TAG}.zip.sha256")
else
  echo "缺少 sha256sum 或 shasum，无法生成校验文件" >&2
  exit 1
fi

echo
echo "Skill 产物："
echo "  $ARTIFACT"
echo "  $ARTIFACT.sha256"
if [ -d "$STAGE/rds-supabase-builder" ]; then
  echo "包含：pool-supabase-deploy + rds-supabase-builder"
else
  echo "包含：pool-supabase-deploy（不含 builder）"
fi
echo
echo "将这两个文件上传到 GitHub Release："
echo "  https://github.com/aliyun/rds-supabase-pool/releases/new?tag=${TAG}"