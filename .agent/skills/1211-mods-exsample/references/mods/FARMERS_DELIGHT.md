# Farmer's Delight — Mod実例

> ソース: `mods-references/FarmersDelight/` | ライセンス: MIT

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | SyncedBlockEntity + getUpdateTag全量同期、BlockState+BEの最小設計 |
| [ネットワーク/同期](../patterns/NETWORK_SYNC.md) | getUpdateTag全量同期、低頻度更新に最適化 |
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | CookingPotRecipe + コンテナレシピ、ContainerData進捗同期 |

## 登録構造

```
ModBlocks (DeferredRegister<Block>)
ModItems (DeferredRegister<Item>)
ModBlockEntityTypes (DeferredRegister<BlockEntityType<?>>)
ModMenuTypes (DeferredRegister<MenuType<?>>)
ModRecipeTypes (DeferredRegister<RecipeSerializer<?>>)
```

- 標準Forge `DeferredRegister` を使用、ラッパーなし
- `DeferredRegister.Blocks` / `.Items` の型付きAPI (NeoForge)

## 主要クラス階層

```
SyncedBlockEntity (Forge標準)
  ├─ StoveBlockEntity (簡易、最小実装)
  ├─ CookingPotBlockEntity (コンテナ+レシピ処理)
  └─ CuttingBoardBlockEntity (簡易インベントリ)

Optional<FarmersDelightAPI> ITEM_LIST (Optional.of()返却 非null保証)
```

## 主要ワークフロー

1. **調理**: `CookingPotBlockEntity` → `RecipeManager` ルックアップ → 進捗ContainerData同期 → 完成 + 経験値ドロップ
2. **全量同期**: `getUpdateTag()` + `handleUpdateTag()` でBlockStateと一緒に料理状態を送信
3. **切断**: `CuttingBoardBlockEntity` → アイテム配置/ツール使用 → レシピ判定 → アイテム変換

## BE設計の特徴

- **最小実装**: BEファイルは100〜300行程度、同期は全量のみ
- **BlockState併用**: 調理中の状態はBlockStateの`cooked`プロパティで表現
- **同期戦略**: 全量同期(getUpdateTag)のみで十分 (調理は数秒単位の低頻度更新)
- **Optional API**: `FarmersDelightAPI.ITEM_LIST` は `Optional.of()` で常に非null

## Addon開発

- `DeferredRegister` でブロック/アイテム/料理/BE追加
- `CookingPotRecipe` JSONでレシピ追加
- `ModBlockEntityTypes` にBEを追加
- コンポスタブル: `ComposterBlock` と互換性あり
- Farmer's Delight API に依存する場合は `Optional` 経由で安全アクセス

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| データ保存 | NBT | Data Component |
| ネットワーク | `SimpleChannel` | `Payload System` |
| BE同期 | 不変 (getUpdateTag + handleUpdateTag) | 不変 + Data Component |
