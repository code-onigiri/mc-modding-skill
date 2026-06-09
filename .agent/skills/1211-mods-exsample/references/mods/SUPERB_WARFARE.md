# Superb Warfare — Mod実例

> ソース: `mods-references/SuperbWarfare/` | ライセンス: MIT

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | 装備/銃器データはBE経由、BlockCapability提供 |
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | GunData JSON駆動 + アタッチメントModifier JSON |
| [レンダリング](../patterns/RENDERING.md) | GeckoLib GeoRender, アニメーション状態同期 |
| [ネットワーク/同期](../patterns/NETWORK_SYNC.md) | SimpleChannel + アニメーション状態同期 |

## 登録構造

```
ModItems (DeferredRegister<Item>)
ModBlocks (DeferredRegister<Block>)
ModBlockEntities (DeferredRegister<BlockEntityType<?>>)
```

- `GunData` JSONで武器定義、`Modifier` JSONでアタッチメント
- Javaコード不要で新規武器/アタッチメント追加可能

## 主要ワークフロー

1. **武器定義**: `guns/` JSON → `GunData` (Codec) → サーバー起動時読み込み
2. **射撃**: `GunItem` → `GunData` (ダメージ/反動/連射) → 弾丸エンティティ
3. **アタッチメント**: `Modifier` JSON (damage: multiply 1.2/recoil: add -0.1) → 武器パラメータ変更

## BE設計の特徴

- **限定的**: BEよりEntity主体のMod (弾丸/装備品)
- **JSON駆動**: 武器/装備パラメータはJSON完全駆動
- **GeckoLib**: GeoRender + アニメーション状態をSimpleChannelで同期

## Addon開発

- `guns/` JSONファイル追加で新武器
- `attachments/` JSONファイル追加で新アタッチメント
- GeckoLibモデル/アニメーション追加

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| GunData | JSON + NBT | `DataComponentType<GunData>` (Codec + StreamCodec) |
| アタッチメント | JSON | JSON + Data Component |
| ネットワーク | SimpleChannel | Payload System |
| アニメーション同期 | カスタムパケット | Data Component経由 |
| GeckoLib | 不変 | 不変 |
