# Botania — Mod実例

> ソース: `mods-references/Botania/` | ライセンス: Botania License (カスタムオープン)

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | BotaniaBlockEntity(Mana系のみ)、機能花はBlock.tick()+scheduleTickでBE不要 |
| [エネルギーシステム](../patterns/POWER_SYSTEMS.md) | Manaシステム, ManaReceiver/ManaPool/Spark/ManaBurst, Y座標減衰 |
| [スペル/エフェクト](../patterns/SPELL_EFFECT.md) | 機能花イベント駆動(BlockEntityなし), Block.tick() + scheduleTick |
| [AI/エンティティ](../patterns/AI_ENTITY.md) | Familiar簡易追従, ManaReceiver連携 |
| [レンダリング](../patterns/RENDERING.md) | 軽量パーティクルベースエフェクト, インスタンス化による大量花描画 |
| [構成/トレイト](../patterns/COMPOSITION_TRAIT.md) | SerializableComponent(Entityデータ), 宣言的Capabilityマップ, BlockLookaside |
| [レジストリ管理](../patterns/REGISTRY_MANAGEMENT.md) | abstract bind()関数+ローダー側実装、ServiceLoader分離 |
| [Mixin戦略](../patterns/MIXIN_STRATEGY.md) | Xplat/Forge/Fabric三段階、イベント代替コメント(FabricMixin名記載) |
| [システム構成](../patterns/CONFIG_SYSTEMS.md) | インターフェース駆動(BotaniaConfig)+ローダー側実装(ForgeConfigSpec/Fiber) |
| [統合モジュール](../patterns/INTEGRATION_MODULE.md) | EMI+JEI 両方Xplat、Corporea拡張Plugin、EquipmentHandler fallback |
| [ビルドアーキテクチャ](../patterns/BUILD_ARCHITECTURE.md) | Xplat(95%)/Forge(3%)/Fabric(2%)、ServiceLoader API/Impl分離 |

## 登録構造

```
BotaniaBlocks (static BlockEntityType<ManaPoolBE> — 宣言のみ、ローダー側でbind)
BotaniaItems / BotaniaEntities / BotaniaBlockEntities
BotaniaFlowerBlocks (40+花 × 3種 = normal/floating/potted)
  └─ 全エントリは static final フィールド、bind()呼び出しで値設定
```

- 全登録は `static final` フィールド宣言 + ローダー側の `bind()` コールバックで値設定
- `RegistryCallback<T>` インターフェースでForge/Fabricの差異を吸収
- `ServiceLoader` でローダー実装を発見 (`XplatAbstractions`, `BotaniaAPI`, `CorporeaHelper`)

## 主要クラス階層

```
BotaniaBlockEntity (Mana能力を持つBEのみ)
  ├─ ManaPoolBlockEntity
  └─ ManaSpreaderBlockEntity

(機能花: 基本的にBlockEntityなし)
  └─ FunctionalFlowerBlock.tick() / scheduleTick

SerializableComponent (エンティティ内部データ)
  ├─ EthicalComponent
  ├─ ItemFlagsComponent
  └─ LooniumComponent

BlockStateIngredient (階層)
  ├─ BlocksStateIngredient (単一)
  ├─ TagStateIngredient (タグ)
  ├─ TagExcludingStateIngredient (タグ除外)
  └─ CompoundStateIngredient (複合)
```

## 主要ワークフロー

1. **マナ生産/消費**: マナ生産花 → `ManaReceiver.sendMana()` → `ManaNetwork` (グローバルシングルトン) → 消費花/ManaPool
2. **機能花**: `FunctionalFlowerBlock.tick()` → `level.scheduleTick()` → 周期処理 → `ManaItemHandler` でインベントリ操作
3. **Corporea**: `CorporeaNodeDetector` 拡張 → `CorporeaIndex` でアイテム検索 → `CorporeaRequest` でアイテム引き出し
4. **レシピ**: Patchouliカスタムコンポーネント + JEI/EMI両対応

## BE設計の特徴

- **最小主義**: Botaniaは可能な限りBEを使わない。機能花はBlock.tick() + BlockStateで状態管理
- **BEを使う条件**: Mana保持/送受信が必要なブロック (ManaPool/ManaSpreader/タワー)
- **Xplat分離**: BE実装はXplat、Capability付与は各ローダー、`XplatAbstractions` が橋渡し
- **Capability不要**: ManaReceiver等は純粋Javaインターフェース、Capability非依存

## Addon開発

- `vazkii.botania.api` パッケージが全API (ServiceLoaderで安定して提供)
- `implements ManaReceiver` でマナネットワークに参加 (Capability不要)
- `implements CorporeaNodeDetector` でCorporea連携拡張
- `EquipmentHandler` 継承 + フォールバックで装備連携 (Curios/Trinkets)
- Patchouliカスタムコンポーネントでヘルプ追加
- Xplat/Forge/Fabric の三層構造を理解して開発

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| データ保存 | NBT `readNBT/writeNBT` | `DataComponent` (80+件) |
| 名前規則 | camelCase | `snake_case` 統一 |
| フラグ型 | boolean + NBT | `Unit` flag (Data Component) |
| ID管理 | 個別フィールド | `DataIdBase` 統一管理 |
| Capability | `LazyOptional<T>` | `@Nullable T` 直接取得 |
