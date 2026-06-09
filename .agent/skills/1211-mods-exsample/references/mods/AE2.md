# Applied Energistics 2 — Mod実例

> ソース: `mods-references/Applied-Energistics-2/` | ライセンス: LGPL v3

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | AEBaseBlockEntity基底、GridNode参加/切断、MBCalculator+Cluster |
| [ネットワーク/同期](../patterns/NETWORK_SYNC.md) | ME Network GridNode+GridTick, チャネルシステム, オートクラフト計画 |
| [マルチブロック](../patterns/MULTIBLOCK.md) | Calculator+Cluster パターン: CraftingCPU/QuantumBridge/SpatialPylon |
| [レジストリ管理](../patterns/REGISTRY_MANAGEMENT.md) | BlockDefinition/ItemDefinition 型安全定義オブジェクト、自身のイベントシステム |
| [パフォーマンス/キャッシュ](../patterns/PERFORMANCE_CACHE.md) | GridNode統合ティック(O(ノード数)), チャネル制約による大規模化抑制 |
| [システム構成](../patterns/CONFIG_SYSTEMS.md) | JSON ConfigSection階層 + ConfigFileManager + 変更リスナー |
| [統合モジュール](../patterns/INTEGRATION_MODULE.md) | P2P 二層マッチング(Tag+Capability)、自分イベントシステム |
| [Mixin戦略](../patterns/MIXIN_STRATEGY.md) | Spatialプラグインなど最小限 |
| [ビルドアーキテクチャ](../patterns/BUILD_ARCHITECTURE.md) | AppEngBase/AppEngClient/AppEngServer 共通インターフェース |

## 登録構造

```
AEBlocks (static final BlockDefinition<Block>)
AEItems (static final ItemDefinition<Item>)
AEParts (static final ItemDefinition<AEBasePart>)
AEBlockEntities (static final BlockEntityType<AEBaseBlockEntity>)
AESounds (static final SoundEvent)
```

- 全登録は `Definition` 型安全ラッパー (`BlockDefinition<T>` / `ItemDefinition<T>`)
- `Definition` は `id` + `englishName` + 実体を保持、データ生成と紐付け
- `ColoredItemDefinition` で染色バリアント対応

## 主要クラス階層

```
AEBaseBlockEntity (全BE基底)
  └─ GridNode保持、onLoad/setRemovedでGrid参加/切断

GridServices (DIコンテナ)
  ├─ EnergyService / StorageService / CraftingService
  ├─ PathingService / P2PService / SpatialPylonService
  └─ TickManagerService / StatisticsService

MBCalculator (マルチブロックスキャナー)
  ├─ CraftingCPUCalculator → CraftingCPUCluster
  ├─ QuantumCalculator → QuantumCluster
  └─ SpatialPylonCalculator → SpatialPylonCluster

MEStorage
  └─ StorageCell (チャネルアクセス)

P2PTunnelPart
  ├─ MEP2PTunnelPart / FEP2PTunnelPart
  └─ ItemP2PTunnelPart / FluidP2PTunnelPart
```

## 主要ワークフロー

1. **Grid参加**: `onLoad()` → `GridNode` 構築 → `IGrid`に参加 → チャネル計算 → `GridTick` 開始
2. **オートクラフト**: `CraftingPlan` 木構造 → CPU割り当て → `CraftingService` パターン管理 → 並列CPU
3. **マルチブロック形成**: `MBCalculator` 再帰探索 → 構造検証 → `Cluster` 生成 → 全パーツをClusterに設定
4. **P2P**: アイテムタグマッチング(TagTunnels) → Capabilityマッチング(APIAttunements) → 該当P2Pトンネル配置
5. **空間ストレージ**: 空間IO → `SpatialStoragePlotManager` → `SpatialStoragePlot` (プロット割当) → ブロック移動

## BE設計の特徴

- **GridNode**: 全BEが `IGridHost` としてGridNodeを持ち、ネットワーク参加の最小単位
- **チャネル制約**: ノード数増加をチャネル数で制限、パフォーマンス維持
- **Calculator+Cluster**: マルチブロック形成を再帰スキャン(Calculator)と状態管理(Cluster)で分離
- **GridサービスのDI**: `GridServices` がコンストラクター引数から依存関係を自動解決
- **独自イベントシステム**: Fabric由来の `ArrayBackedEvent` を搭載、Forgeイベントに依存しない

## Addon開発

- `IAEAddon` エントリポイント (`appeng.api`)
- `IGridHost` 実装でカスタムデバイスをMEネットワークに参加
- `IGridService` で拡張サービス追加
- `StorageCell` 拡張でカスタムストレージセル
- `P2PTunnelAttunement` にTag/API追加でP2P対応アイテム拡張
- ガイドブックはGuideMe独自エンジン (XMLベース)

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| ネットワーク | `SimpleChannel` | `CustomAppEngPayload` + `PayloadRegistrar` |
| MEストレージデータ | NBT | Data Component (27種) |
| GridNode基本構造 | 不変 | 不変 |
| チャネルシステム | 不変 | 不変 |
