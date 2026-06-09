# Multiblocked2 — Mod実例

> ソース: `mods-references/Multiblocked2/` | ライセンス: LGPL v3

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | マルチブロック制御BE、Trait経由Capability提供 |
| [マルチブロック](../patterns/MULTIBLOCK.md) | JSON宣言的定義、Traitシステム、Mod間共有フォーマット |
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | JSONレシピType + Trait経由処理 |

## 登録構造

```json
// JSON定義でマルチブロック登録 (Java不要)
{
  "structure": {
    "aisles": [["AAA","ABA","AAA"]],
    "keys": {"A": "block:{mod:stone}", "B": "block:{mod:machine}"}
  },
  "recipe_type": "multiblocked:item_input_item_output",
  "traits": ["energy_in", "item_in", "item_out"]
}
```

- コンパイル不要で新規マルチブロック追加
- JSONで構造/レシピ/特性を完全定義

## 主要ワークフロー

1. **定義**: JSONファイルで構造/レシピタイプ/特性を定義
2. **形成**: プレイヤーがブロック配置 → 構造検証(aisles+keys) → マルチブロック形成
3. **動作**: Trait(エネルギー/アイテム/流体入出力) + レシピ処理

## BE設計の特徴

- **Trait**: マルチブロックの特性をTraitで表現 (energy_in/out, item_in/out, fluid, recipe)
- **JSON駆動**: Javaコード不要で新規マルチブロックを作成可能
- **Mod間共有**: フォーマット標準化により他Modとマルチブロック共有可能

## Addon開発

- JSONファイルを `data/{modid}/multiblocked/` に配置するだけで新規マルチブロック
- カスタムTrait追加で特殊機能拡張
- レシピJSON追加でレシピ追加

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| JSON定義 | 不変 | 不変 (Codecで読み込み) |
| Capability | `CapabilityToken<T>` | `@Nullable T` |
| ネットワーク | SimpleChannel | Payload System |
| Modファイル | `mods.toml` | `neoforge.mods.toml` |
