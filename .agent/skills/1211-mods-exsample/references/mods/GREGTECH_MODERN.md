# GregTech Modern — Mod実例

> ソース: `mods-references/GregTech-Modern/` | ライセンス: LGPL v3

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | MetaMachine基底、MachineTraitコンポジション、@SyncToClient/@SaveField自動同期 |
| [エネルギーシステム](../patterns/POWER_SYSTEMS.md) | EU + アノテーションベース同期、BlockCapability + @Nullable T |
| [マルチブロック](../patterns/MULTIBLOCK.md) | BlockPatternパターンマッチング + MachineTrait構成 |
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | RecipeDB木構造、CodecDispatch VeinGenerator |
| [GUI/UI](../patterns/GUI_FRAMEWORKS.md) | LDLib ModularUI + GTRecipeTypeUI グループ別UI |
| [構成/トレイト](../patterns/COMPOSITION_TRAIT.md) | MachineTrait + MachineTraitHolder、複数Trait合成 |
| [レジストリ管理](../patterns/REGISTRY_MANAGEMENT.md) | GTRegistry凍結/凍結解除、TagPrefix×Material直積、アノテーションAddon発見 |
| [パフォーマンス/キャッシュ](../patterns/PERFORMANCE_CACHE.md) | RecipeDB Branch木構造、LazyTagLookup、DynamicHandler |
| [Mixin戦略](../patterns/MIXIN_STRATEGY.md) | GTEarlyConfig properties制御、クライアント/Forge/EMI/JEI/REI/Xaero別 |
| [システム構成](../patterns/CONFIG_SYSTEMS.md) | @Configurableアノテーション + YAML (Toma Config) |
| [統合モジュール](../patterns/INTEGRATION_MODULE.md) | XEI(EMI/JEI/REI統合)、KubeJS深層統合、CoverSystem |
| [ワールド生成鉱石](../patterns/WORLDGEN_ORES.md) | 三相パイプライン(Metadata→Indicator→Placement)、CodecDispatch 8種Vein |
| [ビルドアーキテクチャ](../patterns/BUILD_ARCHITECTURE.md) | 5 SourceSet(main/client/extra/clientExtra)、GTRegistrate |

## 登録構造

```
GTRegistrate (Registrateラップ)
  └─ MachineBuilder (Block+Item+BE三重工場、816行)
      └─ MultiblockMachineBuilder (マルチブロック用拡張)

GTRegistries (カスタムGTRegistry)
  ├─ MATERIALS / ELEMENTS / RECIPE_TYPES
  ├─ COVERS / MACHINES / SOUNDS
  └─ ORE_VEINS / WORLD_GEN_LAYERS

GTMaterialItems (TagPrefix × Material の直積生成)
GTMaterialBlocks (同上、ブロック版)
```

## 主要クラス階層

```
MetaMachine (全機械BE基底、Trait保持)
  ├─ WorkableTieredMetaMachine (動作可能な機械)
  ├─ MultiblockMachine (マルチブロック制御)
  └─ ElectricMetaMachine (電力動作)

MachineTrait (コンポジション)
  ├─ RecipeLogic (レシピ処理)
  ├─ NotifiableEnergyContainer (電力)
  ├─ FluidTankProxyTrait / ItemStackHandlerTrait
  └─ (20+ Trait、自由合成可能)

GTRecipeType (グループ別: STEAM/ELECTRIC/GENERATOR/MULTIBLOCK/DUMMY)
  └─ GTRecipeTypeUI (グループ別UI)

RecipeDB (木構造ルックアップ)
  └─ Branch (ノード) ── Key (Item/Fluid/Tag)
```

## 主要ワークフロー

1. **機械登録**: `MachineBuilder` (Block+Item+BE定義) → `GTRegistrate` → 自動データ生成
2. **機械動作**: `MetaMachine.tick()` → 全Trait.tick() → `RecipeLogic`が `RecipeDB` ルックアップ → レシピ処理
3. **マルチブロック**: `BlockPattern` 構造定義 → `MultiblockMachine` がパターンマッチング → 各Trait初期化
4. **鉱石生成**: `GTOreLoader` (JSON/Java) → `OreGenerator` (Metadata) → `OrePlacer` (配置) + `Indicator` (地表指標)
5. **Addon発見**: `@GTAddon` + `AddonFinder` (ASMスキャン) → `IGTAddon` 全フック実行 (材料/機械/レシピ/ワールド生成)

## BE設計の特徴

- **MetaMachine**: 全機械BEの唯一の基底、State管理 + Trait保持 + アノテーション自動同期
- **Traitコンポジション**: `MachineTrait` を自由に組み合わせて機械を構成。継承階層ではなく合成
- **アノテーション同期**: `@SyncToClient`(クライアント同期) + `@SaveField`(NBT保存) + `@RerenderOnChanged`
- **GTRegistry**: 凍結/凍結解除可能なカスタムレジストリ、Addonが動的に拡張可能

## Addon開発

- `@GTAddon` + `IGTAddon` 実装で自動発見 (ASMスキャン)
- 材料追加: `MaterialRegistry` に `builder(name).flags().components()` 追加
- 機械追加: `MachineBuilder` でBlock+Item+BE+モデルを一括定義
- レシピ追加: `RecipeBuilder` でタイプ別レシピ追加
- 鉱脈追加: `VeinGenerator` (CodecDispatch) 実装、JSON/Java両対応
- KubeJSからの全操作も可能 (Plugin経由)

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| Capability | `LazyOptional<T>` | `@Nullable T` 直接取得 |
| ネットワーク | `SimpleChannel` | `CustomPacketPayload` + `PayloadRegistrar` |
| リソース | `new ResourceLocation(...)` | `ResourceLocation.fromNamespaceAndPath(...)` |
| Modファイル | `mods.toml` | `neoforge.mods.toml` |
| MetaMachine/Trait | 不変 | 不変 |
