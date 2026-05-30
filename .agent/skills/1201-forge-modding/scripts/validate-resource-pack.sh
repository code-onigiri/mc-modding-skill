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
Usage: validate-resource-pack.sh [--root <path>] [--strict]

リソースパックの整合性を確認します:
- assets/** と pack.mcmeta の JSON 正当性
- model/blockstate/item-definition/font/sounds の参照先ファイルが存在するか
- .png.mcmeta に対応する .png が存在するか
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
  local has_min_format=0
  local has_max_format=0

  if jq -e '.pack.pack_format | type == "number" and . == floor' "$file" >/dev/null 2>&1; then
    pass "pack.mcmeta に整数の pack.pack_format があります"
    has_pack_format=1
  fi

  if jq -e '.pack.min_format | ((type == "number" and . == floor) or (type == "array" and length == 2 and all(.[]; type == "number" and . == floor)))' "$file" >/dev/null 2>&1; then
    pass "pack.mcmeta に有効な pack.min_format があります"
    has_min_format=1
  fi

  if jq -e '.pack.max_format | ((type == "number" and . == floor) or (type == "array" and length == 2 and all(.[]; type == "number" and . == floor)))' "$file" >/dev/null 2>&1; then
    pass "pack.mcmeta に有効な pack.max_format があります"
    has_max_format=1
  fi

  if [[ "$has_pack_format" -eq 1 ]]; then
    return
  fi

  if [[ "$has_min_format" -eq 1 && "$has_max_format" -eq 1 ]]; then
    return
  fi

  fail "pack.mcmeta には整数の .pack.pack_format、または .pack.min_format と .pack.max_format の両方が必要です"
}

resolve_texture() {
  local current_ns="$1"
  local ref="$2"
  local ns path target

  [[ -z "$ref" || "$ref" == \#* ]] && return
  if [[ "$ref" == *:* ]]; then
    ns="${ref%%:*}"
    path="${ref#*:}"
  else
    ns="$current_ns"
    path="$ref"
  fi

  target="$ROOT/assets/$ns/textures/$path.png"
  if [[ -f "$target" ]]; then
    pass "テクスチャが存在: $ns:$path"
  else
    fail "テクスチャが見つかりません: $ns:$path （期待: ${target#$ROOT/}）"
  fi
}

resolve_model() {
  local current_ns="$1"
  local ref="$2"
  local ns path target

  [[ -z "$ref" || "$ref" == builtin/* ]] && return
  if [[ "$ref" == *:* ]]; then
    ns="${ref%%:*}"
    path="${ref#*:}"
  else
    ns="$current_ns"
    path="$ref"
  fi

  if [[ "$ns" == "minecraft" ]]; then
    return
  fi

  target="$ROOT/assets/$ns/models/$path.json"
  if [[ -f "$target" ]]; then
    pass "モデルが存在: $ns:$path"
  else
    fail "モデルが見つかりません: $ns:$path （期待: ${target#$ROOT/}）"
  fi
}

resolve_sound() {
  local current_ns="$1"
  local ref="$2"
  local ns path target

  [[ -z "$ref" ]] && return
  if [[ "$ref" == *:* ]]; then
    ns="${ref%%:*}"
    path="${ref#*:}"
  else
    ns="$current_ns"
    path="$ref"
  fi

  target="$ROOT/assets/$ns/sounds/$path.ogg"
  if [[ -f "$target" ]]; then
    pass "サウンドが存在: $ns:$path"
  else
    fail "サウンドが見つかりません: $ns:$path （期待: ${target#$ROOT/}）"
  fi
}

echo "=== リソースパック検証 ==="

if [[ -f "$ROOT/pack.mcmeta" ]]; then
  check_json "$ROOT/pack.mcmeta"
  check_pack_metadata "$ROOT/pack.mcmeta"
else
  fail "pack.mcmeta が見つかりません"
fi

if [[ ! -d "$ROOT/assets" ]]; then
  fail "assets/ ディレクトリが見つかりません"
fi

echo "assets/ 以下の JSON ファイルを確認中..."
while IFS= read -r -d '' json_file; do
  check_json "$json_file"
done < <(find "$ROOT/assets" -type f -name '*.json' -print0 2>/dev/null)

echo "モデル・ブロック状態の参照を確認中..."
while IFS= read -r -d '' model_file; do
  rel="${model_file#"$ROOT/assets/"}"
  ns="${rel%%/*}"

  while IFS= read -r tex; do
    tex="$(strip_cr "$tex")"
    resolve_texture "$ns" "$tex"
  done < <(jq -r '(.textures // {} | to_entries[]?.value // empty)' "$model_file")

  while IFS= read -r parent; do
    parent="$(strip_cr "$parent")"
    resolve_model "$ns" "$parent"
  done < <(jq -r '.parent? // empty' "$model_file")

  while IFS= read -r over_model; do
    over_model="$(strip_cr "$over_model")"
    resolve_model "$ns" "$over_model"
  done < <(jq -r '.overrides[]?.model? // empty' "$model_file")
done < <(find "$ROOT/assets" -type f -path '*/models/*.json' -print0 2>/dev/null)

echo "アイテム定義のモデル参照を確認中..."
while IFS= read -r -d '' item_file; do
  rel="${item_file#"$ROOT/assets/"}"
  ns="${rel%%/*}"
  while IFS= read -r model_ref; do
    model_ref="$(strip_cr "$model_ref")"
    resolve_model "$ns" "$model_ref"
  done < <(jq -r '.. | objects | select(.type? == "minecraft:model" and (.model? | type) == "string") | .model' "$item_file")
done < <(find "$ROOT/assets" -type f -path '*/items/*.json' -print0 2>/dev/null)

while IFS= read -r -d '' blockstate_file; do
  rel="${blockstate_file#"$ROOT/assets/"}"
  ns="${rel%%/*}"
  while IFS= read -r model_ref; do
    model_ref="$(strip_cr "$model_ref")"
    resolve_model "$ns" "$model_ref"
  done < <(jq -r '(
      .variants? // {} | .. | objects | .model? // empty
    ), (
      .multipart[]?.apply? | if type == "array" then .[]?.model? // empty else .model? // empty end
    )' "$blockstate_file")
done < <(find "$ROOT/assets" -type f -path '*/blockstates/*.json' -print0 2>/dev/null)

echo "sounds.json の参照を確認中..."
while IFS= read -r -d '' sounds_file; do
  rel="${sounds_file#"$ROOT/assets/"}"
  ns="${rel%%/*}"
  while IFS= read -r sound_ref; do
    sound_ref="$(strip_cr "$sound_ref")"
    resolve_sound "$ns" "$sound_ref"
  done < <(jq -r '.. | objects | select(has("sounds")) | .sounds[]? | if type == "string" then . else .name? // empty end' "$sounds_file")
done < <(find "$ROOT/assets" -type f -name 'sounds.json' -print0 2>/dev/null)

echo "フォントプロバイダのファイル参照を確認中..."
while IFS= read -r -d '' font_file; do
  rel="${font_file#"$ROOT/assets/"}"
  ns="${rel%%/*}"
  while IFS= read -r font_ref; do
    font_ref="$(strip_cr "$font_ref")"
    [[ -z "$font_ref" ]] && continue
    if [[ "$font_ref" == *:* ]]; then
      target_ns="${font_ref%%:*}"
      target_path="${font_ref#*:}"
    else
      target_ns="$ns"
      target_path="$font_ref"
    fi

    target="$ROOT/assets/$target_ns/textures/$target_path"
    if [[ -f "$target" ]]; then
      pass "フォントテクスチャが存在: $target_ns:$target_path"
    else
      fail "フォントテクスチャが見つかりません: $target_ns:$target_path （期待: ${target#$ROOT/}）"
    fi
  done < <(jq -r '.providers[]? | .file? // empty' "$font_file")
done < <(find "$ROOT/assets" -type f -path '*/font/*.json' -print0 2>/dev/null)

echo ".png.mcmeta の対応 PNG を確認中..."
while IFS= read -r -d '' mcmeta_file; do
  png_file="${mcmeta_file%.mcmeta}"
  if [[ -f "$png_file" ]]; then
    pass "アニメーション対が存在: ${mcmeta_file#$ROOT/}"
  else
    fail "孤立した .png.mcmeta: ${mcmeta_file#$ROOT/} （対応する ${png_file#$ROOT/} が見つかりません）"
  fi
done < <(find "$ROOT/assets" -type f -name '*.png.mcmeta' -print0 2>/dev/null)

echo ""
if [[ "$FAILURES" -gt 0 ]]; then
  echo "$FAIL リソースパック検証失敗: $FAILURES 件のエラー、$WARNINGS 件の警告"
  exit 1
fi

if [[ "$STRICT" -eq 1 && "$WARNINGS" -gt 0 ]]; then
  echo "$FAIL 厳格モードで失敗: $WARNINGS 件の警告"
  exit 1
fi

echo "$PASS リソースパック検証成功: $WARNINGS 件の警告"
