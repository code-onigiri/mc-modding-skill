# Create — Mod実例

> ソース: `mods-references/Create/` | ライセンス: MIT (コード), ARR (アセット)

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | SmartBlockEntity/SyncedBlockEntity基底、Behaviourコンポジション、KineticBlockEntity動力伝達 |
| [ネットワーク/同期](../patterns/NETWORK_SYNC.md) | Catnipネットワーク抽象, KineticNetwork動力伝達, 遅延networkDirty更新 |
| [マルチブロック](../patterns/MULTIBLOCK.md) | Contraption(Bearing/Piston/Minecart), ブロック構造→Entity変換 |
| [レンダリング](../patterns/RENDERING.md) | Flywheelインスタンスレンダリング, Visual/Renderer二重パス |
| [構成/トレイト](../patterns/COMPOSITION_TRAIT.md) | BlockEntityBehaviour+BehaviourTypeレジストリ、SmartBlockEntityがBehaviour一覧管理 |
| [GUI/UI](../patterns/GUI_FRAMEWORKS.md) | ContainerData+ValueSettingsBehaviour+ScrollInput |

## 登録構造

```
AllBlocks (BlockEntry<KineticBlock>)
AllItems (ItemEntry<Item>)
AllBlockEntityTypes (BlockEntityEntry<SmartBlockEntity>)
  └─ CreateRegistrate (Registrateラップ + カスタムBuilder追加)
AllPackets (Enum 100種)
AllSoundEvents (SoundEntryBuilder + CustomSoundEntry/WrappedSoundEntry)
```

- `CreateRegistrate.create(MOD_ID)` が全登録のエントリポイント
- `BlockEntityEntry` で型安全なBE登録、`BlockEntityBuilder` で自動モデル/BlockState生成
- `BuilderTransformers` で共通Blockパターンの再利用
- `SharedProperties` でBlockプロパティの共有定義

## 主要クラス階層

```
SyncedBlockEntity (ネットワーク基底)
  └─ SmartBlockEntity (Behaviour管理)
      └─ KineticBlockEntity (動力伝達、625行)
          ├─ MillstoneBlockEntity
          ├─ MechanicalPressBlockEntity
          └─ CrushingWheelControllerBlockEntity

BlockEntityBehaviour (コンポジション)
  ├─ inventory.VersionedInventoryHandlerBehaviour
  ├─ scrollValue.ScrollValueBehaviour
  ├─ filtering.FilteringBehaviour
  └─ ValueSettingsBehaviour (インターフェース)

Contraption
  ├─ PistonContraption / BearingContraption / PulleyContraption
  ├─ MountedContraption / CarriageContraption
  └─ ContraptionWorld (仮想ワールド)

AbstractContraptionEntity
  └─ (ContraptionをEntityとして世界に配置)
```

## 主要ワークフロー

1. **動力伝達**: `KineticBlockEntity` → `KineticNetwork` (Speed×Stress=SU) → `networkDirty` 遅延更新
2. **Behaviour**: `SmartBlockEntity`が全Behaviourをリスト保持、`tick()`/`read()`/`write()` を委譲
3. **Contraption組立**: ブロックスキャン → `Contraption` (Map<BlockPos, BlockState>) → `AbstractContraptionEntity` 生成 → 仮想ワールドでTicking
4. **値設定**: `ValueSettingsBehaviour` → `ValueSettingsPacket` → サーバー反映 → `ValueSettingsBoard` 描画

## BE設計の特徴

- **基底階層**: `SyncedBlockEntity`(同期) → `SmartBlockEntity`(Behaviour) → `KineticBlockEntity`(動力)
- **Behaviourコンポジション**: 全BEは `BlockEntityBehaviour` をリストで持ち、cross-cutting関心事を委譲。`BehaviourType<T>` で型安全ルックアップ
- **ティック二重化**: `ServerTicker`(動力/レシピ) + `ClientTicker`(アニメーション) に分離
- **Contraption**: BEが `Contraption` にパックされ、世界移動時も状態維持。`MovementBehaviour` で移動中の動作を定義

## Addon開発

- `REGISTRATE` 経由でブロック/アイテム/流体/BEを統一登録
- `KineticBlockEntity` 継承でCreateの動力伝達網に参加可能
- `Visual<T>` + `BlockEntityRenderer<T>` の二重登録でFlywheel最適化対応
- `BlockEntityBehaviour` 継承でカスタム動作をBEに追加
- `AllPackets` にenum追加でカスタムネットワークパケット
- Ponderシーンは `PonderPlugin` + `AllCreatePonderScenes` で追加

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| ネットワーク | CatnipPacketRegistry (SimpleChannelラップ) | `CustomPacketPayload` + `StreamCodec` |
| Contraptionデータ | NBT | Data Component (50+件) |
| リソース | `new ResourceLocation(...)` | `ResourceLocation.fromNamespaceAndPath(...)` |
| スレッド | Contraption参照 | `AtomicReference<ClientContraption>` |
