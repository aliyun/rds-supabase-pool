#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TAG="${1:-}"
if [ -z "$TAG" ]; then
  echo "用法：$0 <release-tag> [output-dir] [builder-zip]" >&2
  echo "例如：$0 v0.1.5 frontend/public/skills rds-supabase-builder-v1.1.3.zip" >&2
  exit 1
fi
OUT_DIR="${2:-$ROOT/frontend/public/skills}"
BUILDER_ZIP="${3:-${RDS_SUPABASE_BUILDER_ZIP:-}}"
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

rm -f \
  "$OUT_DIR/pool-supabase-deploy.zip" \
  "$OUT_DIR/pool-supabase-deploy.zip.sha256" \
  "$OUT_DIR/manifest.json"
rm -f "$OUT_DIR"/pool-supabase-deploy-*.zip "$OUT_DIR"/pool-supabase-deploy-*.zip.sha256

"$ROOT/scripts/build-skill-release.sh" "$TAG" "$OUT_DIR" "$BUILDER_ZIP" >/dev/null

VERSIONED="$OUT_DIR/pool-supabase-deploy-${TAG}.zip"
if [ ! -f "$VERSIONED" ]; then
  echo "Skill 打包失败：$VERSIONED" >&2
  exit 1
fi

INCLUDES_BUILDER="false"
if [ -n "$BUILDER_ZIP" ] && [ -f "$BUILDER_ZIP" ]; then
  INCLUDES_BUILDER="true"
fi

python3 - "$TAG" "$OUT_DIR" "$INCLUDES_BUILDER" <<'PY'
import datetime
import hashlib
import json
import pathlib
import sys

version, out_dir, includes_builder = sys.argv[1], sys.argv[2], sys.argv[3] == "true"
path = pathlib.Path(out_dir)
archive = path / f"pool-supabase-deploy-{version}.zip"
digest = hashlib.sha256(archive.read_bytes()).hexdigest()
manifest = {
    "name": "pool-supabase-deploy",
    "version": version,
    "file": archive.name,
    "sha256": digest,
    "includes_builder": includes_builder,
    "built_at": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
}
(path / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps(manifest, ensure_ascii=False))
PY

echo "Skill 静态资源已准备：$OUT_DIR"