# BlockEntity実装パターン

Minecraft Mod開発におけるBlockEntity設計の包括的リファレンス。

---

## A. BE登録

4つの主要APIパターン:

### A1. DeferredRegister (標準Forge/NeoForge)

```java
public static final DeferredRegister<BlockEntityType<?>> BE = DeferredRegister.create(Registries.BLOCK_ENTITY_TYPE, MOD_ID);
public static final Supplier<BlockEntityType<MyBE>> MY_BE = BE.register("my_be", () -> BlockEntityType.Builder.of(MyBE::new, MyBlock.MY_BLOCK).build(null));
```
使用: Mekanism, Ars Nouveau

### A2. Registrate + Builder (Create)

```java
public static final BlockEntityEntry<MyKineticBE> MY_BE = REGISTRATE.blockEntity("my_be", MyKineticBE::new).validBlocks(MyBlocks.MY_BLOCK).register();
```
使用: Create, GregTech (MachineBuilderでBlock/Item/BE一括登録)

### A3. 型安全ラッパー階層 (Mekanism)

```java
public class TileEntityTypeRegistryObject<BE extends BlockEntity> extends WrappedRegistryObject<BlockEntityType<BE>> {}
public static final TileEntityTypeRegistryObject<ChemicalCrystallizerBE> CHEMICAL_CRYSTALLIZER = BE.register("chemical_crystallizer", ChemicalCrystallizerBE::new, MekanismBlocks.CHEMICAL_CRYSTALLIZER);
```

### A4. abstract bind() (Botania Xplat)

```java
public static BlockEntityType<ManaPoolBE> MANA_POOL;
public static void bind(RegistryCallback<BlockEntityType<?>> callback) {
    MANA_POOL = callback.bind("mana_pool", ManaPoolBE::new, BotaniaBlocks.MANA_POOL);
}
```

### 登録パターン比較

| 特性 | DeferredRegister | Registrate+Builder | 型安全ラッパー | abstract bind | MachineBuilder |
|------|-----------------|-------------------|--------------|--------------|----------------|
| 標準API | ◯ | × | ◯(ラップ) | ◯(各ローダー) | × |
| 型安全性 | △(Supplier) | ◯(TypedEntry) | ◎(専用クラス) | △ | ◯(Generic) |
| 自動データ生成 | × | ◎ | × | × | ◯ |
| マルチローダー | × | × | × | ◎ | × |
| 依存ライブラリ | なし | Registrate | なし | なし | Registrate |
| 主要使用Mod | Mek/Ars | Create | Mek | Botania | GT |

---

## B. BEライフサイクル

### フック一覧

| フック | タイミング | 用途 |
|-------|----------|------|
| `onLoad()` | BE作成時・Chunk読み込み | 初期化、キャッシュ構築、ネットワーク参加 |
| `clearRemoved()` | 再読み込み時 | 状態復元後 |
| `setRemoved()` | BE削除時 | ネットワーク切断、キャッシュ解放 |
| `onChunkUnloaded()` | Chunkアンロード時 | リソース解放 |
| `handleUpdateTag()` | 全量同期パケット受信 | BlockState/簡易データ反映 |
| `onDataPacket()` | カスタムパケット受信 | 差分データ反映 |

### Mekanism CapabilityCache 初期化/解放

```java
public void onLoad() {
    super.onLoad(); capabilitiesCache.invalidateAll();
    if (!isRemote()) trackers.forEach(Tracker::load);
}
public void setRemoved() {
    super.setRemoved(); capabilitiesCache.invalidateAll();
    if (!isRemote()) trackers.forEach(Tracker::unload);
}
```

他Mod例:
- **Create**: SmartBlockEntity — `behaviours.forEach(Behaviour::onBEInitialize)`
- **GregTech**: MetaMachine — `traits.forEach(MachineTrait::onLoad)`
- **AE2**: AEBaseBlockEntity — `gridNode.updateState()` / `gridNode.destroy()`

---

## C. ティック戦略

| 戦略 | 用途 | 負荷 | 実装複雑度 | 主Mod |
|------|------|------|-----------|-------|
| Server/Client分離Ticker | 常時動作機械 | 中 | 中 | Create, GT |
| lazyTick | 低速定時処理(60tick) | 低 | 低 | Create |
| scheduleTick | 間欠動作(イベント駆動) | 低 | 低 | Botania |
| GridTick | ネットワーク参加 | 中〜大 | 高 | AE2 |
| MachineTrait tick | Trait単位制御 | 中 | 中 | GT |
| イベント駆動 | 受動的応答 | 低 | 中 | Mekanism |

---

## D. データ保存/読込

### D1. saveAdditional / load (標準)

```java
protected void saveAdditional(CompoundTag tag, HolderLookup.Provider lookup) {
    super.saveAdditional(tag, lookup); tag.putInt("progress", progress); tag.put("inventory", inventory.serializeNBT(lookup));
}
protected void loadAdditional(CompoundTag tag, HolderLookup.Provider lookup) {
    super.loadAdditional(tag, lookup); progress = tag.getInt("progress"); inventory.deserializeNBT(lookup, tag.getCompound("inventory"));
}
```

### D2. @SaveField / @SyncToClient (GregTech)

```java
public class MyMachine extends MetaMachine {
    @SaveField @SyncToClient private int progress;
    @SaveField private ItemStackHandler inventory;
}
// SyncDataHolderがリフレクションで一括処理
```

### D3. Data Component (NeoForge 1.21.1+) — Mek/Neo 60+, Create/Neo 50+, Botania/Neo 80+ Component

### 保存/読込選択ガイド

| 要件 | 推奨方式 | 適Mod |
|------|---------|-------|
| 標準互換、シンプル | saveAdditional/load | 全般 |
| 高頻度同期 | @SyncToClient / カスタムパケット | GT, LDLib |
| 継続的値同期 | SyncData | LDLib |
| NeoForge最新 | Data Component | 全NeoMod |
| スレッド安全(Contraption) | Data Component | Create NE |

---

## E. ネットワーク同期

5階層の方式:

### E1. 全量同期 (getUpdateTag)

```java
public CompoundTag getUpdateTag(HolderLookup.Provider lookup) {
    CompoundTag tag = super.getUpdateTag(lookup); tag.putInt("progress", progress); return tag;
}
public void handleUpdateTag(CompoundTag tag, HolderLookup.Provider lookup) { progress = tag.getInt("progress"); }
```
適切: **FarmersDelight** (低頻度更新)

### E2. カスタムパケット (差分同期)

```java
public void syncProgress(int progress) {
    if (level.isClientSide) return;
    PacketHandler.sendToChunk(new ProgressPacket(worldPosition, progress), level.getChunkAt(worldPosition));
}
```
適切: **Create Contraption**, **GT RecipeLogic**

### E3. ContainerData (Menu→Screen 2way)

```java
public class MyMenu extends AbstractContainerMenu {
    private final IntArray data = new IntArray(4); // 16bit制約(0-32767)
}
```
適切: 機械進捗表示、Menu開示中のみ

### E4. SyncData (LDLib) / E5. @SyncToClient (GT)

```java
SyncData.Int progress = syncManager.registerInt("progress", 0); progress.set(50); // 自動双方向同期
@SyncToClient private int progress; // 型制約なし、リフレクション
```

### 同期戦略選択

| 状況 | 方式 | 使用Mod例 |
|------|------|----------|
| Chunkロード時のみ | getUpdateTag (全量) | FarmersDelight |
| 数秒ごと | getUpdateTag + 不定期パケット | Botania |
| 常時変化(機械進捗) | ContainerData | Mekanism, Create |
| 高頻度(毎Tick) | カスタム差分パケット | Create Contraption |
| 宣言的 | @SyncToClient / SyncData | GT, LDLib |
| ネットワーク依存 | GridNode / DynamicNetwork | AE2, Mekanism |

---

## F. Capability提供

### F1. BlockCapability 直接取得 (NeoForge)

```java
@Nullable ICapabilityProvider cap = level.getCapability(BlockCapabilities.Chemical.BLOCK, pos, direction);
if (cap != null) cap.doSomething(); // null必須チェック、LazyOptional不要
```

### F2. MachineTrait (GregTech: コンポジション)

```java
public class RecipeLogic extends MachineTrait {
    protected ItemStackHandler inputInv, outputInv;
    // getCapability() → Traitが持つインベントリ/タンク返却
}
```

### F3. Resolver/Proxy/Holder 3層 (Mekanism)

```
Resolver → 能力提供定義 → Proxy → セキュリティ → Holder → 方向↔能力マッピング
```

---

## G. GUI連携

```
Server: BE → Menu (ContainerData) → Screen (描画)
Client: Menu ← ContainerData同期 (Menu開示中のみ)
```

ContainerDataは16bit制約有り(0-32767)。超過時は2スロット分割:
```java
data.set(0, progress & 0xFFFF); data.set(1, (progress >> 16) & 0xFFFF);
```

---

## H. レシピ/加工

| ルックアップ戦略 | レシピ数100 | レシピ数10000+ | 実装量 | 主Mod |
|----------------|------------|---------------|--------|-------|
| 毎Tick全走査 | △ | × | 低 | Create |
| 入力変化時走査 | ◯ | × | 中 | Mekanism |
| インデックス/DB | ◎ | ◎ | 高 | Mek Cache, GT DB |

Progress管理:
```java
// ContainerData: data.set(0, progress)
// SyncData: syncData.registerInt("progress", 0).set(progress)
// @SyncToClient: @SaveField @SyncToClient private int progress;
```

---

## I. レンダリング

### BER 基本構造

```java
public class MyBER implements BlockEntityRenderer<MyBE> {
    public void render(MyBE be, float partialTick, PoseStack pose, MultiBufferSource buffer, int light, int overlay) {
        int progress = be.getProgress(); // 進捗に応じた描画
    }
}
```
データ分離: server `tick()` → 同期 → client読み取り専用 → BER描画

### レンダリング戦略

| 戦略 | 負荷 | 大量配置 | アニメーション | 主Mod |
|------|------|---------|--------------|-------|
| BlockStateモデル | 最軽量 | ◎ | × | 全般 |
| BER | 中 | ◯ | ◯ | 機械類 |
| GeckoLib GeoRender | 重 | × | ◎ | SuperbW, Touhou |
| Flywheel Visual | 軽量 | ◎ | ◯ | Create |

---

## J. 設計判断フローチャート

```
BEを作るべきか？
├─ 状態を持ち、永続化が必要？
│  ├─ Yes → BE
│  └─ No  → Block.tick() / scheduleTick (Botania機能花)
├─ Tickする必要がある？
│  ├─ Yes → どのTicker?
│  │  ├─ 常時動作 → ServerTicker (Create/GT)
│  │  ├─ 低頻度OK → lazyTick (Create)
│  │  ├─ イベント応答 → イベント駆動 (Mek)
│  │  └─ ネットワーク参加 → GridTick (AE2)
│  └─ No  → データ保存 + Client側で描画のみ
├─ 多数インスタンスが同期動作？
│  ├─ Yes → Contraption (Create)/Grid (AE2)/Network (Mek)
│  └─ No  → 単一BEで十分
└─ どの同期方式？
   ├─ 数秒単位 → getUpdateTag 全量 (FarmersDelight)
   ├─ 常時変化 → ContainerData + カスタムパケット
   ├─ 高頻度 → カスタム差分パケット
   ├─ 宣言的 → @SyncToClient (GT)/SyncData (LDLib)
   └─ ネットワーク依存 → GridNode/TransmitterNetwork
```

---

## K. 完全なBE実装例

```java
// 加工機械BE: DeferredRegister + saveAdditional + getUpdateTag + ContainerData + BER
public class SimpleMachineBE extends BlockEntity {
    protected int progress;
    protected final SimpleItemStackHandler inventory = new SimpleItemStackHandler(2);
    public SimpleMachineBE(BlockPos pos, BlockState state) { super(BERegistry.SIMPLE_MACHINE.get(), pos, state); }

    public static void serverTick(Level level, BlockPos pos, BlockState state, SimpleMachineBE be) {
        if (be.canProcess()) { be.progress++;
            if (be.progress >= 100) be.finishProcessing(); setChanged(level, pos, state); }
    }

    @Override protected void saveAdditional(CompoundTag tag, HolderLookup.Provider lookup) {
        super.saveAdditional(tag, lookup); tag.putInt("progress", progress); tag.put("inventory", inventory.serializeNBT(lookup));
    }
    @Override protected void loadAdditional(CompoundTag tag, HolderLookup.Provider lookup) {
        super.loadAdditional(tag, lookup); progress = tag.getInt("progress"); inventory.deserializeNBT(lookup, tag.getCompound("inventory"));
    }
    @Override public CompoundTag getUpdateTag(HolderLookup.Provider lookup) {
        CompoundTag tag = super.getUpdateTag(lookup); tag.putInt("progress", progress); return tag;
    }
    @Override public void handleUpdateTag(CompoundTag tag, HolderLookup.Provider lookup) { progress = tag.getInt("progress"); }

    public void fillMenuData(IntArray data) { data.set(0, progress); }
    private boolean canProcess() { return true; }
    private void finishProcessing() { progress = 0; }
}
```

---

## L. Mod別BE実装特性

| Mod | BE基底 | ティック方式 | 同期方式 | Capability方式 |
|-----|--------|------------|---------|---------------|
| **Mekanism** | TileEntityMekanism | Resolver駆動+イベント | DynamicNetwork+ContainerData+カスタム | Resolver/Proxy/Holder 3層 |
| **Create** | SmartBlockEntity | Server/ClientTicker+lazyTick | ContainerData+カスタムパケット | Behaviour保持 |
| **GregTech** | MetaMachine | MachineTrait(TickableTrait) | @SyncToField+@SaveField+SyncData | Trait直接保持 |
| **Botania** | BotaniaBlockEntity(Mana系) | scheduleTick/Ticker | getUpdateTag+カスタムパケット | Capability非依存I/F |
| **AE2** | AEBaseBlockEntity | GridTick | GridNode+チャネル | 直接+BlockCapability |
