# ネットワーク/同期 — 設計パターン比較

> 対象: AE2 ME Network, Create Catnip, Mekanism DynamicNetwork, Farmer's Delight SyncedBlockEntity, SimpleChannel
> Forge 1.20.1

## 概要

ブロック間ネットワークとデータ同期の設計は、Modの規模とパフォーマンスに直結する。ここでは「大規模グラフネットワーク」「動的パイプネットワーク」「ブロック状態の自動同期」「パケット通信」の4つの軸で比較する。

---

## 1. AE2 ME Network — 大規模グラフネットワーク

**参照**: `mods-references/Applied-Energistics-2/`

### 1.1 GridNode + GridTick アーキテクチャ

AE2のMEネットワークは**GridNode**を最小単位とするグラフ構造。GridNodeはMEケーブルの接続点を表し、これらが集まってGridを形成する。

```
GridNode ──► GridBlock
  │              │
  │         BlockEntity(実ブロック)
  │
  ├── IGridHost(ノードを持つBlockEntity)
  ├── GridConnection(ノード間の接続)
  └── GridTick(ティック最適化の単位)
```

**GridTickの最適化**:
- ティックは **O(ネットワーク数)** で処理される
- 各Gridは自分に登録されたノードだけを処理
- ノード数が増えてもネットワーク数が増えなければパフォーマンス劣化は緩やか
- 大規模ストレージシステムでも各Gridは独立してティック

### 1.2 チャネルシステム

```
Controller ──── チャネル ────► 各デバイス
   │                 │
 最大チャネル数     CableAnchor経由
 (8/32 Ad-hoc)
```

- チャネルはネットワークトポロジーの制約として機能
- 分岐・密集を物理的に制限することでチャンクロード問題を軽減
- AE2のチャネル設計は**パフォーマンスとゲームデザインの両立の好例**

### 1.3 オートクラフト計画

```java
// CraftingPlan = 必要な素材と工程の木構造
public class CraftingPlan {
    List<CraftingJob> jobs;    // 各工程
    Map<AEKey, Long> used;     // 消費素材
    Map<AEKey, Long> emitted;  // 生成品
}
```

- CPUがCraftingPlanを計算
- 木構造の各ノードを再帰的に展開
- 不足素材はサブ計画として投入
- 全計画が完了したら最終アイテムをクラフト

---

## 2. Create Catnip — ネットワーク抽象化レイヤー

**参照**: `mods-references/Create/`

### 2.1 Catnip パケット階層

Create内部のネットワークは `Catnip` ライブラリで抽象化されている。

```
Packet ──► ClientBoundPacket / ServerBoundPacket
  │
  ├── SimplePacket(base) ── send/write/read/handle
  ├── BulkPacket ── 大量データ用(チャンク分割)
  └── TickPacket ── 毎Tick同期(軽量)
```

### 2.2 動力ネットワーク

Createの動力伝達は**KineticNetwork**単位で管理される:

```java
public class KineticNetwork {
    Long networkId;
    float totalCapacity;     // 総供給Stress容量
    float totalStress;       // 総消費Stress量
    List<KineticBlockEntity> members;  // 参加ノード
}
```

- `totalStress > totalCapacity` → `overStressed=true` → ネットワーク全体が停止
- ネットワークの再計算は接続変更時のみ遅延実行
- `networkDirty` フラグで次Tickに再計算を予約

### 2.3 遅延ネットワーク更新

```java
// KineticBlockEntity の遅延更新パターン
if (networkDirty) {
    network = findNetwork();   // 全隣接からBFSでネットワーク検出
    networkDirty = false;
}
```

---

## 3. Mekanism DynamicNetwork — CRTPによる型安全ネットワーク

**参照**: `mods-references/Mekanism/`

### 3.1 CRTP (Curiously Recurring Template Pattern)

MekanismのネットワークはCRTPで型安全を実現:

```java
public abstract class DynamicNetwork<
    ACCEPTOR,
    NETWORK extends DynamicNetwork<ACCEPTOR, NETWORK, TRANSMITTER>,
    TRANSMITTER extends Transmitter<ACCEPTOR, NETWORK, TRANSMITTER>
> { /*...*/ }
```

**具象階層**:
```
DynamicNetwork (abstract)
└── DynamicBufferedNetwork (バッファ付き)
    ├── EnergyNetwork
    ├── FluidNetwork
    ├── HeatNetwork
    └── BoxedChemicalNetwork
        ├── GasNetwork
        ├── InfusionNetwork
        ├── PigmentNetwork
        └── SlurryNetwork
```

### 3.2 TransmitterNetworkRegistry — グローバルトラッカー

```java
public class TransmitterNetworkRegistry {
    // 全アクティブネットワーク
    Set<DynamicNetwork> activeNetworks;

    // 孤立トランスミッター（所属ネットワーク未確定）
    Set<Transmitter> orphanTransmitters;

    // トランスミッター変更時の後処理
    void tick() {
        // 1. 孤立トランスミッターを隣接から統合
        // 2. 変更があったネットワークを再計算
        // 3. 分割が必要なネットワークをフラッドフィルで分割
    }
}
```

**ネットワーク分割**: トランスミッター破壊時に `CompatibleTransmitterValidator` を使ったフラッドフィルでサブネットワーク検出 → 新UUID割り当て。

---

## 4. Farmer's Delight — SyncedBlockEntityパターン

**参照**: `mods-references/FarmersDelight/`

### 4.1 自動同期BlockEntity

```java
public class SyncedBlockEntity extends BlockEntity {
    @Override
    public CompoundTag getUpdateTag() {
        return saveWithoutMetadata();  // 全データを同期パケットに
    }

    @Override
    public void handleUpdateTag(CompoundTag tag) {
        load(tag);  // クライアントで受信
    }

    // ブロック更新時に同期
    protected void sync() {
        level.sendBlockUpdated(worldPosition, getBlockState(), getBlockState(), 3);
    }
}
```

**設計ポイント**:
- `getUpdateTag()` で同期データを生成
- `handleUpdateTag()` でクライアント反映
- 変更時は `setChanged()` + `level.sendBlockUpdated()` の両方を必ず呼ぶ
- コンテナとの同期は `ContainerData` 経由

---

## 5. SimpleChannel — Forge標準パケット通信

**参照**: `1201-forge-modding/references/NETWORKING.md`

### 5.1 基本パターン

```java
public static final SimpleChannel CHANNEL =
    NetworkRegistry.newSimpleChannel(
        new ResourceLocation(MODID, "main"),
        () -> "1.0", s -> true, s -> true
    );

// メッセージ登録 (ID重複禁止)
CHANNEL.registerMessage(0, MyPacket.class,
    MyPacket::encode, MyPacket::decode,
    (msg, ctx) -> {
        ctx.get().enqueueWork(() -> msg.handle(ctx.get()));
        ctx.get().setPacketHandled(true);
    });
```

### 5.2 安全なハンドラ記述

```java
// ctx.enqueueWork() でメインスレッドに戻す
public static void handle(MyPacket msg, Supplier<NetworkEvent.Context> ctx) {
    ctx.get().enqueueWork(() -> {
        // ここでワールド操作が安全
        Level level = ctx.get().getSender().level();
        // ...
    });
    ctx.get().setPacketHandled(true);
}
```

---

## 6. 設計判断の比較

| 観点 | AE2 Grid | Create Kinetic | Mekanism Dynamic | Farmer's Delight | SimpleChannel |
|------|----------|----------------|------------------|------------------|---------------|
| 単位 | Grid/Node | KineticNetwork | DynamicNetwork | BlockEntity | パケット |
| ティック戦略 | O(ネットワーク数) | 遅延再計算 | ネットワーク単位 | 毎Tick or 変更時 | イベント駆動 |
| 同期方法 | 自動Grid更新 | 遅延networkDirty | TransmitterRegistry | sendBlockUpdated | 明示的送信 |
| 複雑度 | 高 | 中 | 高 | 低 | 低 |
| 大規模耐性 | ○(チャネル制約) | △(密度依存) | ○(ネットワーク分離) | △(BlockEntity単位) | — |

## BlockEntity同期パターン

### A. 3層同期戦略

BlockEntityの同期は以下の3層を目的別に使い分ける。

| 層 | 方法 | 頻度 | 用途 |
|----|------|------|------|
| 1. メタデータ同期 | `getUpdateTag()`/`handleUpdateTag()` | ブロック更新時 | クライアント描画に必要な最小データ |
| 2. データ修正同期 | `getUpdatePacket()`/`onDataPacket()` | 特定イベント時 | CustomPacketPayload | 
| 3. 継続的同期 | カスタムパケット/ティック同期 | 定期/イベント駆動 | プログレス・エネルギー・アニメーション |

### B. データ量ベースの同期選択

```java
// パターン1: 全量同期 (少量データ向き)
// BlockEntityのsaveAdditional()結果をそのまま送信
// → シンプルだが、データ増大時に非効率
@Override
public CompoundTag getUpdateTag() {
    return saveWithoutMetadata();
}

// パターン2: 差分同期 (中量データ向き)
// 変更があった項目のみを選択的に送信
@Override
public void onDataPacket(Connection net, ClientboundBlockEntityDataPacket pkt) {
    CompoundTag tag = pkt.getTag();
    if (tag.contains("progress")) this.progress = tag.getInt("progress");
    if (tag.contains("energy"))   this.energy = tag.getInt("energy");
}

// パターン3: クライアント定型データ (大規模データ向き, AE2/GT)
// ClientBoundPacketをCustomPacketPayloadで送信
// → 受信側は専用ハンドラで処理、BlockEntityに反映
```

### C. クライアント/サーバーデータ分離

重要な設計原則: **クライアントに送るデータは描画と状態表示に必要な最小限のみ。**

```java
public class MyBE extends BlockEntity {
    // サーバー専用: レシピ進行ロジック
    private int recipeProgress;
    private boolean isProcessing;

    // クライアント表示用: ContainerDataで同期
    private int clientProgress;
    private int clientEnergy;

    // 送信時はクライアント表示用データのみ
    @Override
    public CompoundTag getUpdateTag() {
        CompoundTag tag = new CompoundTag();
        tag.putInt("progress", clientProgress);
        tag.putInt("energy", clientEnergy);
        return tag;
    }
}
```

### D. Mod別BE同期戦略

| Mod | 同期単位 | 方法 | 特徴 |
|-----|---------|------|------|
| Farmer's Delight | BE全体 | getUpdateTag(全量) | シンプル小規模向け |
| GregTech | フィールド単位 | @SyncToClient annotation | アノテーション一覧で統制 |
| LDLib | Data値単位 | SyncData Widget結合 | 自動双方向 |
| Mekanism | ネットワーク単位 | TransmitterNetworkRegistry | イベント駆動 |
| AE2 | GridNode単位 | Gridサービス | O(ネットワーク数)ティック |
