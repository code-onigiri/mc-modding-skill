# Mekanism — Mod実例

> ソース: `mods-references/Mekanism/` | ライセンス: MIT

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | TileEntityMekanism基底、3層Capability(Resolver/Proxy/Holder)、DynamicNetworkイベント駆動ティック |
| [エネルギーシステム](../patterns/POWER_SYSTEMS.md) | Chemical型階層(Gas/InfuseType/Pigment/Slurry), FE互換IEnergyCompat |
| [マルチブロック](../patterns/MULTIBLOCK.md) | 4層抽象(MultiblockManager→Data→Cache→FormationProtocol), Tiered Tank/Boiler/InductionMatrix |
| [ネットワーク/同期](../patterns/NETWORK_SYNC.md) | DynamicNetwork CRTP + TransmitterNetworkRegistry, Network-Level Ticking |
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | IngredientType別逆引きインデックス, CachedRecipeビルダー |
| [構成/トレイト](../patterns/COMPOSITION_TRAIT.md) | ICapabilityResolver/BasicCapabilityResolver, CapabilityProxy階層, CapabilityHolder+RelativeSide |
| [レジストリ管理](../patterns/REGISTRY_MANAGEMENT.md) | DoubleDeferredRegister, 50+WrappedRegistryObject, 5カスタムChemicalレジストリ |
| [パフォーマンス/キャッシュ](../patterns/PERFORMANCE_CACHE.md) | InputRecipeCache階層(Single/Double/Triple/EitherSide), CachedValue+LazyTagLookup+LazyOptional |
| [Mixin戦略](../patterns/MIXIN_STRATEGY.md) | Mixinゼロ: Capability/イベント/APIのみで全置換 |
| [システム構成](../patterns/CONFIG_SYSTEMS.md) | インターフェース駆動ファイル分割(IMekanismConfig), CachedValue+無効化リスナー, サーバー設定リルート |

## 登録構造

```
MekanismBlocks (static final BlockRegistryObject<Block, BlockItem>)
MekanismItems (static final ItemRegistryObject<Item>)
MekanismTileEntityTypes (static final TileEntityTypeRegistryObject<BE>)
  └─ すべて WrappedDeferredRegister 経由で型安全ラップ
MekanismGases / MekanismInfuseTypes / MekanismPigments / MekanismSlurries
```

- `DeferredRegister.create()` を `WrappedDeferredRegister` でラップ (Forge)
- 各レジストリ種別に専用 WrappedRegistryObject (50+クラス)
- `DoubleDeferredRegister<Block, BlockItem>` で Block+BlockItem 一括登録
- `FluidDeferredRegister` で FluidType+Still+Flowing+Bucket 4種一括

## 主要クラス階層

```
TileEntityMekanism (全BE基底)
  ├─ TileEntityChemicalCrystallizer (加工機械)
  ├─ TileEntityDigitalMiner (特殊機械)
  ├─ TileEntityBoiler / TileEntityMatrix (マルチブロック制御)
  └─ TileEntityTransmitter (ケーブル/パイプ、DynamicNetwork参加)

CapabilityCache ← ICapabilityResolver (Factory)
  ├─ BasicCapabilityResolver (定形)
  ├─ BasicSidedCapabilityResolver (方向別)
  └─ ProxyChemicalHandler / ProxyFluidHandler / ProxyStrictEnergyHandler (Proxy層)

WrappedRegistryObject (型安全ラッパー基底)
  ├─ BlockRegistryObject<BLOCK, ITEM>
  ├─ ItemRegistryObject
  ├─ TileEntityTypeRegistryObject
  ├─ FluidRegistryObject (FluidType+Still+Flowing)
  └─ ChemicalRegistryObject (Gas/InfuseType/Pigment/Slurry)
```

## 主要ワークフロー

1. **Capability解決**: `getCapability()` → `CapabilityCache` → `ICapabilityResolver` → `get()` → `Proxy` (Securityチェック) → 実際のHandler
2. **加工処理**: `CachedRecipe` ルックアップ (入力変化時) → `OperationTracker` (進行管理) → Output生成
3. **ネットワーク参加**: `onLoad()`で`TransmitterNetworkRegistry`参加 → `DynamicNetwork`全探索 → イベント駆動更新
4. **マルチブロック形成**: `MultiblockManager` → `FormationProtocol` (構造検証) → `MultiblockData` (状態) → `MultiblockCache` (永続化)

## BE設計の特徴

- **基底**: `TileEntityMekanism` (2400行) が全BEの共通処理を定義
- **Capability**: Resolver/Proxy/Holder の3層で完全分離、方向別マッピングは `RelativeSide`
- **同期**: `DynamicNetwork` (ネットワーク単位) + `ContainerData` (Menu開示中) + カスタムパケット
- **マルチブロック**: 4オブジェクト分離 (Manager/Data/Cache/FormationProtocol)、各層単一責任
- **トランスミッター**: `TransmitterNetworkRegistry` グローバル管理、イベント駆動、`ITilePositions` で位置追跡

## Addon開発

- APIは `src/api/` モジュールに完全分離、依存する外部Modは `mekanism-api` のみに依存可能
- `IMekanismAddon` 実装でエントリポイント
- `ChemicalDeferredRegister` でGas/Fluid/Energyを型安全追加
- レシピBuilderはAPIモジュールにあるため、AddonでMekanismレシピをデータ生成可能
- IMC経由でMekaSuit Module追加

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| Capability | `CapabilityToken<T>` + `LazyOptional<T>` | `BlockCapability<T, Direction>` + `@Nullable T` |
| ネットワーク | `SimpleChannel` | `CustomPacketPayload` + `StreamCodec` |
| データ保存 | NBT `saveAdditional/load` | `DataComponentType` (60+件) |
| リソース | `new ResourceLocation(...)` | `ResourceLocation.fromNamespaceAndPath(...)` |
