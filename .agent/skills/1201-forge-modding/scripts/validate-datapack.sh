#!/usr/bin/env bash
set -euo pipefail

PASS='[PASS]'
WARN='[WARN]'
FAIL='[FAIL]'

ROOT='.'
STRICT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --root)
      ROOT="${2:-}"
      shift 2
      ;;
    --strict)
      STRICT=1
      shift
      ;;
    --help|-h)
      cat <<'USAGE'
Usage: validate-datapack.sh [--root <path>] [--strict]

データパックの構造と JSON の正当性を確認します:
- pack.mcmeta と data/** 内の JSON が jq でパースできるか
- 1.20.1 のパス規則（loot_tables, tags/blocks, tags/items, functions）
- load/tick 関数タグの参照が実際の .mcfunction に解決するか
USAGE
      exit 0
      ;;
    *)
      echo "$FAIL 不明な引数: $1" >&2
      exit 1
      ;;
  esac
done

if ! command -v jq >/dev/null 2>&1; then
  echo "$FAIL jq が必要です"
  exit 1
fi

if [[ ! -d "$ROOT" ]]; then
  echo "$FAIL ルートパスが存在しません: $ROOT"
  exit 1
fi

FAILURES=0
WARNINGS=0

pass() { echo "$PASS $*"; }
warn() { echo "$WARN $*"; WARNINGS=$((WARNINGS + 1)); }
fail() { echo "$FAIL $*"; FAILURES=$((FAILURES + 1)); }
strip_cr() { printf '%s' "${1%$'\r'}"; }

check_json() {
  local file="$1"
  if jq empty "$file" >/dev/null 2>&1; then
    pass "有効な JSON: ${file#$ROOT/}"
  else
    fail "無効な JSON: ${file#$ROOT/}"
  fi
}

check_pack_metadata() {
  local file="$1"
  local has_pack_format=0

  if jq -e '.pack.pack_format | type == "number" and . == floor' "$file" >/dev/null 2>&1; then
    pass "pack.mcmeta に整数の pack.pack_format があります"
    has_pack_format=1
  fi

  if [[ "$has_pack_format" -eq 0 ]]; then
    fail "pack.mcmeta には整数の .pack.pack_format が必要です（1.20.1 では pack_format: 15）"
  fi
}

echo "=== データパック検証（1.20.1 向け） ==="

echo "必須ルートファイルを確認中..."
if [[ -f "$ROOT/pack.mcmeta" ]]; then
  check_json "$ROOT/pack.mcmeta"
  check_pack_metadata "$ROOT/pack.mcmeta"
else
  fail "pack.mcmeta が見つかりません"
fi

if [[ ! -d "$ROOT/data" ]]; then
  fail "data/ ディレクトリが見つかりません"
else
  pass "data/ ディレクトリを発見"
fi

echo "data/ 以下の JSON ファイルを確認中..."
while IFS= read -r -d '' json_file; do
  check_json "$json_file"
done < <(find "$ROOT/data" -type f -name '*.json' -print0 2>/dev/null)

echo "単数形パスの混入を確認中..."
# 1.20.1 では単数形パス（loot_table, tags/block, tags/item, function）は存在しない
while IFS= read -r -d '' bad_path; do
  fail "単数形パスが検出されました（1.20.1 では複数形が必要です）: ${bad_path#$ROOT/}"
done < <(find "$ROOT/data" -type f \( -path '*/loot_table/*' -o -path '*/tags/block/*' -o -path '*/tags/item/*' \) -print0 2>/dev/null)

resolve_function_ref() {
  local tag_file="$1"
  local ref="$2"
  local rel tag_ns target_ns target_path resolved

  rel="${tag_file#"$ROOT/data/"}"
  tag_ns="${rel%%/*}"

  if [[ "$ref" == \#* ]]; then
    warn "関数タグ内のタグ参照は解決しません: ${tag_file#$ROOT/} -> $ref"
    return
  fi

  if [[ "$ref" == *:* ]]; then
    target_ns="${ref%%:*}"
    target_path="${ref#*:}"
  else
    fail "無効な関数 ID（名前空間が欠落）: ${tag_file#$ROOT/} -> $ref"
    return
  fi

  # 1.20.1 では functions/（複数形）
  resolved="$ROOT/data/$target_ns/functions/$target_path.mcfunction"
  if [[ -f "$resolved" ]]; then
    pass "関数タグの参照先が存在: $ref"
  else
    fail "関数タグの参照先が見つかりません: $ref （期待: ${resolved#$ROOT/}）"
  fi
}

echo "load/tick 関数タグの参照を確認中..."
# 1.20.1 では tags/functions/（複数形）
while IFS= read -r -d '' tag_file; do
  if ! jq -e '.values | type == "array"' "$tag_file" >/dev/null 2>&1; then
    fail "タグファイルに配列 .values がありません: ${tag_file#$ROOT/}"
    continue
  fi

  while IFS= read -r ref; do
    ref="$(strip_cr "$ref")"
    [[ -z "$ref" ]] && continue
    resolve_function_ref "$tag_file" "$ref"
  done < <(jq -r '.values[]? | strings' "$tag_file")
done < <(find "$ROOT/data" -type f \( -path '*/tags/functions/load.json' -o -path '*/tags/functions/tick.json' \) -print0 2>/dev/null)

echo ""
if [[ "$FAILURES" -gt 0 ]]; then
  echo "$FAIL データパック検証失敗: $FAILURES 件のエラー、$WARNINGS 件の警告"
  exit 1
fi

if [[ "$STRICT" -eq 1 && "$WARNINGS" -gt 0 ]]; then
  echo "$FAIL 厳格モードで失敗: $WARNINGS 件の警告"
  exit 1
fi

echo "$PASS データパック検証成功: $WARNINGS 件の警告"
