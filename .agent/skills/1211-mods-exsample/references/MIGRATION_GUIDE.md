# Forge 1.20.1 → NeoForge 1.21.1 完全移行ガイド

> **対象**: Minecraft Mod 開発者（Forge 1.20.1 → NeoForge 1.21.1 移行）
> **カバレッジ**: Capability、Data Component、Data Attachment、ネットワーキング、Registry、Mixin、設定ファイル
> **参考Mod**: Botania、Applied Energistics 2、Mekanism、Create、JEI、Jade、EMI、KubeJS/Rhino、ModernUI、TouhouLittleMaid

---

## 目次

1. [LazyOptional → 直接Capability取得](#1-lazyoptional--直接capability取得)
2. [NBT → Data Component（完全移行）](#2-nbt--data-component完全移行)
3. [Capability → Data Attachment（Entity/BE用）](#3-capability--data-attachmententitybe用)
4. [SimpleChannel → CustomPacketPayload + StreamCodec](#4-simplechannel--custompacketpayload--streamcodec)
5. [ResourceLocation ファクトリパターン](#5-resourcelocation-ファクトリパターン)
6. [DeferredRegister 型付きAPI変更](#6-deferredregister-型付きapi変更)
7. [@OnlyIn → クライアント分離](#7-onlyin--クライアント分離)
8. [イベントバス命名変更（FORGE → GAME）](#8-イベントバス命名変更forge--game)
9. [Mixin 互換性レベル（JAVA_17 → JAVA_21）](#9-mixin-互換性レベルjava_17--java_21)
10. [mods.toml → neoforge.mods.toml](#10-modstoml--neoforgemodstoml)
11. [その他の移行ポイント](#11-その他の移行ポイント)
12. [包括的移行チェックリスト](#12-包括的移行チェックリスト)

---

## 1. LazyOptional → 直接Capability取得

### 1.1 変更の核心

Forge 1.20.1 では `LazyOptional<T>` が全Capability APIの中心だったが、NeoForge 1.21.1 で**完全廃止**。直接 `T` 型を返す。

### 1.2 Before: Forge 1.20.1（LazyOptional）

```java
// Forge 1.20.1: Capability プロバイダ
public class MyBlockEntity extends BlockEntity implements ICapabilityProvider {
    private final LazyOptional<IItemHandler> itemHandler =
        LazyOptional.of(() -> new ItemStackHandler(27));

    @Override
    public <T> LazyOptional<T> getCapability(Capability<T> cap,
            @Nullable Direction side) {
        if (cap == ForgeCapabilities.ITEM_HANDLER) {
            return itemHandler.cast();
        }
        return LazyOptional.empty();
    }

    @Override
    public void invalidateCaps() {
        super.invalidateCaps();
        itemHandler.invalidate();
    }
}

// 使用側（Forge 1.20.1）
public void useCapability(Level level, BlockPos pos) {
    BlockEntity be = level.getBlockEntity(pos);
    if (be != null) {
        be.getCapability(ForgeCapabilities.ITEM_HANDLER).ifPresent(handler -> {
            ItemStack extracted = handler.extractItem(0, 1, false);
            // ...
        });
    }
}
```

### 1.3 After: NeoForge 1.21.1（直接返却）

```java
// NeoForge 1.21.1: RegisterCapabilitiesEvent で登録
// 1. Capability 定義
public static final BlockCapability<IItemHandler, @Nullable Direction> ITEM_HANDLER =
    BlockCapability.createSided(
        ResourceLocation.fromNamespaceAndPath("mymod", "item_handler"),
        IItemHandler.class);

// 2. BlockEntity は何も実装しない（ICapabilityProvider不要！）
public class MyBlockEntity extends BlockEntity {
    private final ItemStackHandler itemHandler = new ItemStackHandler(27);

    // getCapability() override 不要
    // invalidateCaps() override 不要

    // 外部に公開したい場合は getter を用意
    public IItemHandler getItemHandler(@Nullable Direction side) {
        return itemHandler;
    }
}

// 3. イベントで登録
@EventBusSubscriber(modid = "mymod", bus = EventBusSubscriber.Bus.MOD)
public class CapabilitySetup {
    @SubscribeEvent
    static void registerCapabilities(RegisterCapabilitiesEvent event) {
        event.registerBlockEntity(
            ITEM_HANDLER,
            MyBlockEntities.MY_BE.get(),
            (be, side) -> be.getItemHandler(side)
        );
    }
}

// 4. 使用側（NeoForge 1.21.1）
public void useCapability(Level level, BlockPos pos, Direction side) {
    IItemHandler handler = level.getCapability(
        ITEM_HANDLER, pos, side);
    if (handler != null) {
        ItemStack extracted = handler.extractItem(0, 1, false);
        // ...
    }
}
```

### 1.4 Item Capability の場合

```java
// Before (Forge 1.20.1)
public class MyItem extends Item {
    @Override
    public ICapabilityProvider initCapabilities(ItemStack stack,
            @Nullable CompoundTag nbt) {
        return new ItemStackHandlerCapabilityProvider();
    }
}

// After (NeoForge 1.21.1)
// 1. ItemCapability 定義
public static final ItemCapability<IItemHandler, Void> ITEM_HANDLER =
    ItemCapability.createVoid(
        ResourceLocation.fromNamespaceAndPath("mymod", "item_handler"),
        IItemHandler.class);

// 2. RegisterCapabilitiesEvent で登録
event.registerItem(
    ITEM_HANDLER,
    (stack, ctx) -> new ItemStackHandler(9),
    MyItems.MY_BACKPACK.get()
);
```

### 1.5 Entity Capability の場合

```java
// Before (Forge 1.20.1)
public class MyEntity extends Entity {
    private final LazyOptional<IEnergyStorage> energy =
        LazyOptional.of(this::createEnergyStorage);
    // ... getCapability, invalidateCaps
}

// After (NeoForge 1.21.1)
event.registerEntity(
    ENERGY_STORAGE_CAP,
    EntityType.PLAYER,
    (entity, ctx) -> new MyEnergyStorage(entity)
);
```

### 1.6 Capability タイプ一覧（NeoForge 1.21.1）

| Capability 種別 | 定義方法 | Context 型 |
|---|---|---|
| Block | `BlockCapability.createSided(id, T.class)` | `@Nullable Direction` |
| Block (Void) | `BlockCapability.createVoid(id, T.class)` | `Void` |
| Entity | `EntityCapability.createSided(id, T.class)` | `@Nullable Direction` |
| Entity (Void) | `EntityCapability.createVoid(id, T.class)` | `Void` |
| Item | `ItemCapability.createSided(id, T.class)` | `@Nullable Direction` |
| Item (Void) | `ItemCapability.createVoid(id, T.class)` | `Void` |

### 1.7 禁止事項

```java
// ❌ 禁止: LazyOptional の使用
import net.neoforged.neoforge.common.util.LazyOptional;
// → 存在しない。コンパイルエラーになる

// ❌ 禁止: ICapabilityProvider の実装
public class MyBlockEntity extends BlockEntity
        implements ICapabilityProvider { } // インタフェース廃止

// ❌ 禁止: invalidateCaps() override
@Override
public void invalidateCaps() { } // メソッド廃止
```

---

## 2. NBT → Data Component（完全移行）

### 2.1 アーキテクチャ変更

Forge 1.20.1 では `ItemStack.getOrCreateTag()` でNBTにデータを保存していた。
NeoForge 1.21.1 では **`DataComponentType<T>` + Codec + StreamCodec** で置き換える。

### 2.2 Step 1: DataComponentType の定義

```java
// Before (Forge 1.20.1) — NBT
ItemStack stack = ...;
CompoundTag tag = stack.getOrCreateTag();
tag.putInt("myenergy", 1000);
int energy = tag.getInt("myenergy");

// After (NeoForge 1.21.1) — Data Component
// Step 1: クラスで定義
public class MyDataComponents {
    public static final DeferredRegister<DataComponentType<?>> DR =
        DeferredRegister.create(Registries.DATA_COMPONENT_TYPE, "mymod");

    // 整数値（永続 + ネットワーク同期）
    public static final DataComponentType<Integer> ENERGY = register("energy",
        builder -> builder
            .persistent(Codec.INT)                    // NBT永続化
            .networkSynchronized(ByteBufCodecs.VAR_INT)); // ネットワーク同期

    // Unit フラグ（boolean の代わり）
    public static final DataComponentType<Unit> ACTIVE = register("active",
        builder -> builder
            .persistent(Unit.CODEC)
            .networkSynchronized(StreamCodec.unit(Unit.INSTANCE)));

    // 複合カスタム型
    public static final DataComponentType<MyRecord> CONFIG = register("config",
        builder -> builder
            .persistent(MyRecord.CODEC)
            .networkSynchronized(MyRecord.STREAM_CODEC));

    private static <T> DataComponentType<T> register(String name,
            Consumer<DataComponentType.Builder<T>> customizer) {
        var builder = DataComponentType.<T>builder();
        customizer.accept(builder);
        var type = builder.build();
        DR.register(name, () -> type);
        return type;
    }

    public static void init(IEventBus modBus) {
        DR.register(modBus);
    }
}
```

### 2.3 Step 2: Item のプロパティ設定

```java
// Before (Forge 1.20.1) — Item コンストラクタでNBT初期化
public class MyItem extends Item {
    public MyItem() {
        super(new Item.Properties().stacksTo(1));
    }
}

// After (NeoForge 1.21.1) — デフォルト Component を設定
public class MyItem extends Item {
    public MyItem() {
        super(new Item.Properties()
            .stacksTo(1)
            .component(MyDataComponents.ENERGY.get(), 0)
            .component(MyDataComponents.ACTIVE.get(), Unit.INSTANCE));
    }
}
```

### 2.4 Step 3: 読み取り/書き込み

```java
// Before (Forge 1.20.1)
public void useItem(ItemStack stack) {
    CompoundTag tag = stack.getOrCreateTag();
    int energy = tag.getInt("myenergy");
    tag.putInt("myenergy", energy - 10);
}

// After (NeoForge 1.21.1) — Data Component
public void useItem(ItemStack stack) {
    // 読み取り（デフォルト値付き）
    int energy = stack.getOrDefault(MyDataComponents.ENERGY.get(), 0);

    // 書き込み
    stack.set(MyDataComponents.ENERGY.get(), energy - 10);

    // Unit フラグの存在チェック
    boolean isActive = stack.has(MyDataComponents.ACTIVE.get());

    // 削除（デフォルト値に戻す）
    stack.remove(MyDataComponents.ENERGY.get());
}
```

### 2.5 Step 4: Record を使った高度な Component

```java
// Before (Forge 1.20.1) — NBT ツリー
CompoundTag configTag = new CompoundTag();
configTag.putString("mode", "AUTO");
configTag.putInt("priority", 5);
stack.getOrCreateTag().put("config", configTag);

// After (NeoForge 1.21.1) — Record + Codec + StreamCodec
public record MachineConfig(String mode, int priority) {
    public static final Codec<MachineConfig> CODEC =
        RecordCodecBuilder.create(instance -> instance.group(
            Codec.STRING.fieldOf("mode").forGetter(MachineConfig::mode),
            Codec.INT.fieldOf("priority").forGetter(MachineConfig::priority)
        ).apply(instance, MachineConfig::new));

    public static final StreamCodec<ByteBuf, MachineConfig> STREAM_CODEC =
        StreamCodec.composite(
            ByteBufCodecs.STRING_UTF8, MachineConfig::mode,
            ByteBufCodecs.VAR_INT, MachineConfig::priority,
            MachineConfig::new
        );
}

// Data Component として登録
public static final DataComponentType<MachineConfig> CONFIG = register("config",
    builder -> builder
        .persistent(MachineConfig.CODEC)
        .networkSynchronized(MachineConfig.STREAM_CODEC));

// 使用
MachineConfig config = stack.getOrDefault(
    MyDataComponents.CONFIG.get(),
    new MachineConfig("MANUAL", 0));
```

### 2.6 transient Component（ネットワーク同期のみ、NBT非保存）

```java
// Component 定義
public static final DataComponentType<Unit> ACTIVE_TRANSIENT = register(
    "active_transient",
    builder -> builder
        // .persistent() を呼ばない → NBTに保存されない
        .networkSynchronized(StreamCodec.unit(Unit.INSTANCE)));

// 用途: 一時的UI状態、クライアントアニメーションフラグ
stack.set(MyDataComponents.ACTIVE_TRANSIENT.get(), Unit.INSTANCE);
// → ネットワーク同期されるが、セーブ時には無視される
```

### 2.7 コーデックのベストプラクティス

```java
// 数値は適切な Codec を選ぶ
builder.persistent(Codec.INT)                    // 一般整数
builder.persistent(ExtraCodecs.POSITIVE_INT)      // 非負整数
builder.persistent(Codec.intRange(0, 100))        // 範囲制限付き整数
builder.persistent(Codec.LONG)                    // 長整数

// リスト・マップ
builder.persistent(Codec.STRING.listOf())        // 文字列リスト
builder.persistent(ExtraCodecs.nonEmptyList(...)) // 空リスト禁止
builder.persistent(sizeLimitedListOf(8, ...))     // サイズ上限付きリスト
builder.persistent(Codec.unboundedMap(            // 文字列→文字列マップ
    Codec.STRING, Codec.STRING))

// 負荷軽減
builder.persistent(ComplexRecord.CODEC).cacheEncoding()  // エンコード結果をキャッシュ
```

### 2.8 完全な移行例: エネルギーセル

```java
// === Before (Forge 1.20.1) ===
public class EnergyCellItem extends Item {
    public EnergyCellItem() {
        super(new Item.Properties().stacksTo(1));
    }

    public static double getStoredEnergy(ItemStack stack) {
        CompoundTag tag = stack.getOrCreateTag();
        return tag.getDouble("stored");
    }

    public static void setStoredEnergy(ItemStack stack, double energy) {
        stack.getOrCreateTag().putDouble("stored", energy);
    }

    public static double getMaxEnergy(ItemStack stack) {
        CompoundTag tag = stack.getOrCreateTag();
        return tag.contains("capacity")
            ? tag.getDouble("capacity") : 200000.0;
    }
}

// === After (NeoForge 1.21.1) ===
public class EnergyCellItem extends Item {
    public EnergyCellItem() {
        super(new Item.Properties()
            .stacksTo(1)
            .component(AEComponents.STORED_ENERGY.get(), 0.0)
            .component(AEComponents.ENERGY_CAPACITY.get(), 200000.0));
    }
}

// Component 定義
public static final DataComponentType<Double> STORED_ENERGY = register(
    "stored_energy",
    builder -> builder
        .persistent(Codec.DOUBLE)
        .networkSynchronized(ByteBufCodecs.DOUBLE));

public static final DataComponentType<Double> ENERGY_CAPACITY = register(
    "energy_capacity",
    builder -> builder
        .persistent(Codec.DOUBLE)
        .networkSynchronized(ByteBufCodecs.DOUBLE));

// 使用
double stored = stack.getOrDefault(AEComponents.STORED_ENERGY.get(), 0.0);
stack.set(AEComponents.STORED_ENERGY.get(), stored + 100);
```

---

## 3. Capability → Data Attachment（Entity/BE用）

### 3.1 使い分けの原則

- **BlockEntity の能力公開** → `BlockCapability<T, Direction>` + `RegisterCapabilitiesEvent`
- **Entity へのデータ付与** → `AttachmentType<T>` + `entity.setData()` / `entity.getData()`
- **Item へのデータ付与** → `DataComponentType<T>`（前章参照）

### 3.2 AttachmentType の定義と登録

```java
// Before (Forge 1.20.1) — Entity Capability
public static final Capability<IMyData> MY_DATA =
    CapabilityManager.get(new CapabilityToken<>(){});

// Entity にアタッチ
event.addCapability(EntityType.PLAYER, new ICapabilityProvider() {
    private final LazyOptional<IMyData> holder = LazyOptional.of(MyData::new);
    @Override
    public <T> LazyOptional<T> getCapability(...) { return holder.cast(); }
});

// 取得
player.getCapability(MY_DATA).ifPresent(data -> { ... });


// === After (NeoForge 1.21.1) — AttachmentType ===

// 1. AttachmentType の定義
public class MyAttachments {
    private static final DeferredRegister<AttachmentType<?>> DR =
        DeferredRegister.create(NeoForgeRegistries.ATTACHMENT_TYPES, "mymod");

    // データを保持する Attachment
    public static final Supplier<AttachmentType<MyData>> MY_DATA =
        DR.register("my_data", () -> AttachmentType.builder(() ->
            new MyData()  // デフォルト値サプライヤ
        ).serialize(MyData.CODEC).build());  // Codec でシリアライズ

    // マーカー型（存在チェックのみ、シリアライズ不要）
    public static final Supplier<AttachmentType<Boolean>> FLAGGED =
        DR.register("flagged", () -> AttachmentType.builder(() ->
            false  // デフォルト: false
        ).build());  // .serialize() なし — シリアライズ不要

    public static void init(IEventBus modBus) {
        DR.register(modBus);
    }
}
```

### 3.3 使用パターン

```java
// === データ付与 ===
// 新規作成（デフォルト値）
MyData data = entity.getData(MyAttachments.MY_DATA.get());
data.value = 42;

// 明示的に値のみ設定
entity.setData(MyAttachments.MY_DATA.get(), new MyData(42));

// マーカーセット
entity.setData(MyAttachments.FLAGGED.get(), true);

// === データ取得 ===
// 存在保証（ない場合はデフォルト生成）
MyData data = entity.getData(MyAttachments.MY_DATA.get());

// 存在チェック（生成しない）
if (entity.hasData(MyAttachments.MY_DATA.get())) {
    MyData existing = entity.getExistingData(MyAttachments.MY_DATA.get())
        .orElse(null);
}

// 安全な取得（生成しない）
MyData data = entity.getExistingData(MyAttachments.MY_DATA.get())
    .orElse(null);
```

### 3.4 UnsupportedOperationException 防御パターン（Botania 方式）

```java
// デフォルト生成を完全に禁止したい場合
public static final Supplier<AttachmentType<MyData>> MY_DATA =
    DR.register("my_data", () -> AttachmentType.builder(
        (Supplier<MyData>) () -> {
            throw new UnsupportedOperationException(
                "Use hasData() or getExistingData() instead of getData()");
        }
    ).serialize(MyData.CODEC).build());

// これにより:
// ✅ entity.hasData(MY_DATA.get())        → OK
// ✅ entity.getExistingData(MY_DATA.get()) → OK
// ❌ entity.getData(MY_DATA.get())         → UnsupportedOperationException
```

### 3.5 Player への Attachment 使用例

```java
// Ctrl キー押下状態の追跡（AE2の実装より）
// 1. 定義
public static final Supplier<AttachmentType<Boolean>> HOLDING_CTRL =
    DR.register("ctrl", () -> AttachmentType.builder(() ->
        false).build());

// 2. 更新（ServerboundPacket で）
player.setData(AEAttachmentTypes.HOLDING_CTRL.get(), true);

// 3. 読み取り
boolean isHoldingCtrl = player.getData(AEAttachmentTypes.HOLDING_CTRL.get());
```

---

## 4. SimpleChannel → CustomPacketPayload + StreamCodec

### 4.1 アーキテクチャ変更

Forge 1.20.1: `SimpleChannel` + int discriminator + `FriendlyByteBuf.encode/decode`
NeoForge 1.21.1: `CustomPacketPayload` record + `StreamCodec` + `PayloadRegistrar`

### 4.2 Before: Forge 1.20.1（SimpleChannel）

```java
// === Before (Forge 1.20.1) ===
// 1. Network 定義
public class MyNetwork {
    private static final String PROTOCOL = "1";
    public static final SimpleChannel CHANNEL = NetworkRegistry.newSimpleChannel(
        new ResourceLocation("mymod", "main"),
        () -> PROTOCOL, PROTOCOL::equals, PROTOCOL::equals);

    private static int id = 0;
    public static void init() {
        CHANNEL.registerMessage(id++, MyPacket.class,
            MyPacket::encode, MyPacket::decode, MyPacket::handle);
    }
}

// 2. パケットクラス
public class MyPacket {
    private final int value;
    private final BlockPos pos;

    public MyPacket(int value, BlockPos pos) {
        this.value = value;
        this.pos = pos;
    }

    public static void encode(MyPacket msg, FriendlyByteBuf buf) {
        buf.writeVarInt(msg.value);
        buf.writeBlockPos(msg.pos);
    }

    public static MyPacket decode(FriendlyByteBuf buf) {
        return new MyPacket(buf.readVarInt(), buf.readBlockPos());
    }

    public static void handle(MyPacket msg, Supplier<NetworkEvent.Context> ctx) {
        ctx.get().enqueueWork(() -> {
            // 処理
        });
        ctx.get().setPacketHandled(true);
    }
}

// 3. 送信
MyNetwork.CHANNEL.sendToServer(new MyPacket(42, pos));
```

### 4.3 After: NeoForge 1.21.1（CustomPacketPayload）

```java
// === After (NeoForge 1.21.1) ===

// 1. パケット = record implements CustomPacketPayload
public record MyPacket(int value, BlockPos pos)
        implements CustomPacketPayload {

    public static final Type<MyPacket> TYPE =
        new Type<>(ResourceLocation.fromNamespaceAndPath("mymod", "my_packet"));

    // StreamCodec — シリアライズ/デシリアライズを関数型で定義
    public static final StreamCodec<RegistryFriendlyByteBuf, MyPacket> STREAM_CODEC =
        StreamCodec.composite(
            ByteBufCodecs.VAR_INT, MyPacket::value,
            BlockPos.STREAM_CODEC, MyPacket::pos,
            MyPacket::new
        );

    @Override
    public Type<MyPacket> type() {
        return TYPE;
    }

    // ハンドラ（Serverbound → サーバー側処理）
    public void handle(ServerPlayer player) {
        // ここに処理を書く
        player.level().setBlock(this.pos, Blocks.AIR.defaultBlockState(), 3);
    }
}

// 2. PayloadRegistrar で登録（RegisterPayloadHandlersEvent）
@EventBusSubscriber(modid = "mymod", bus = EventBusSubscriber.Bus.MOD)
public class MyNetworkSetup {
    @SubscribeEvent
    static void register(final RegisterPayloadHandlersEvent event) {
        PayloadRegistrar registrar = event.registrar("mymod");

        // Serverbound (client → server)
        registrar.playToServer(
            MyPacket.TYPE,
            MyPacket.STREAM_CODEC,
            (packet, ctx) -> {
                ctx.enqueueWork(() -> {
                    if (ctx.player() instanceof ServerPlayer sp) {
                        packet.handle(sp);
                    }
                });
            }
        );
    }
}

// 3. 送信（PacketDistributor）
// → Server
PacketDistributor.sendToServer(new MyPacket(42, pos));

// → 特定プレイヤー
PacketDistributor.sendToPlayer(serverPlayer, new MyPacket(42, pos));

// → 近傍プレイヤー
PacketDistributor.sendToPlayersNear(
    (ServerLevel) level, null,
    pos.getX(), pos.getY(), pos.getZ(), 64,
    new MyPacket(42, pos));

// → Entity 追跡中プレイヤー
PacketDistributor.sendToPlayersTrackingEntityAndSelf(entity,
    new MyPacket(42, pos));
```

### 4.4 Clientbound パケットのパターン

```java
// Clientbound: サーバー → クライアント
public record StatusPacket(int energy, boolean active)
        implements CustomPacketPayload {

    public static final Type<StatusPacket> TYPE =
        new Type<>(ResourceLocation.fromNamespaceAndPath("mymod", "status"));
    public static final StreamCodec<RegistryFriendlyByteBuf, StatusPacket> STREAM_CODEC =
        StreamCodec.composite(
            ByteBufCodecs.VAR_INT, StatusPacket::energy,
            ByteBufCodecs.BOOL, StatusPacket::active,
            StatusPacket::new
        );

    @Override
    public Type<StatusPacket> type() { return TYPE; }

    // クライアント専用コードは別クラスに分離
    @OnlyIn(Dist.CLIENT)
    public static class ClientHandler {
        public static void handle(StatusPacket packet) {
            Minecraft mc = Minecraft.getInstance();
            // クライアント側処理
        }
    }
}

// 登録（Clientbound）
registrar.playToClient(
    StatusPacket.TYPE,
    StatusPacket.STREAM_CODEC,
    (packet, ctx) -> ctx.enqueueWork(() ->
        StatusPacket.ClientHandler.handle(packet))
);
```

### 4.5 単一フィールドパケットの簡略パターン

```java
// .map() で簡潔に
public record SimplePacket(BlockPos pos) implements CustomPacketPayload {
    public static final Type<SimplePacket> TYPE =
        new Type<>(ResourceLocation.fromNamespaceAndPath("mymod", "simple"));

    public static final StreamCodec<ByteBuf, SimplePacket> STREAM_CODEC =
        BlockPos.STREAM_CODEC.map(SimplePacket::new, SimplePacket::pos);

    @Override
    public Type<SimplePacket> type() { return TYPE; }
}
```

### 4.6 双方向パケット

```java
// Bidirectional: クライアント↔サーバー両方
public record ConfigValuePacket(String key, int value)
        implements CustomPacketPayload {

    public static final Type<ConfigValuePacket> TYPE =
        new Type<>(ResourceLocation.fromNamespaceAndPath("mymod", "config"));

    public static final StreamCodec<RegistryFriendlyByteBuf, ConfigValuePacket>
        STREAM_CODEC = StreamCodec.composite(
            ByteBufCodecs.STRING_UTF8, ConfigValuePacket::key,
            ByteBufCodecs.VAR_INT, ConfigValuePacket::value,
            ConfigValuePacket::new
        );

    @Override
    public Type<ConfigValuePacket> type() { return TYPE; }
}

// 登録（Bidirectional）— フロー方向で分岐
registrar.playBidirectional(
    ConfigValuePacket.TYPE,
    ConfigValuePacket.STREAM_CODEC,
    (payload, context) -> {
        if (context.flow().isClientbound()) {
            // クライアント側処理
        } else if (context.flow().isServerbound()) {
            // サーバー側処理
        }
    }
);
```

### 4.7 StreamCodec ビルダーパターン早見表

```java
// パターンA: composite() — 最大6フィールドまで
StreamCodec.composite(
    codec1, record::field1,
    codec2, record::field2,
    record::new
);

// パターンB: ofMember() — 複雑なシリアライズ
StreamCodec.ofMember(RecordType::write, RecordType::decode);

// パターンC: .map() — 単一フィールド変換
BaseStreamCodec.map(RecordType::new, RecordType::field);

// パターンD: 手動ビルド
StreamCodec.of(
    (buf, obj) -> { /* write */ },
    (buf) -> { /* read */ }
);
```

---

## 5. ResourceLocation ファクトリパターン

### 5.1 変更点

Forge 1.20.1: `new ResourceLocation(namespace, path)` が直接使用可能だった
NeoForge 1.21.1: `ResourceLocation.fromNamespaceAndPath(namespace, path)` 静的ファクトリ必須

### 5.2 Before → After

```java
// Before (Forge 1.20.1)
ResourceLocation id = new ResourceLocation("mymod", "my_block");
ResourceLocation vanilla = new ResourceLocation("stone");
// パース
ResourceLocation parsed = new ResourceLocation("mymod:my_block");

// After (NeoForge 1.21.1)
ResourceLocation id = ResourceLocation.fromNamespaceAndPath("mymod", "my_block");
ResourceLocation vanilla = ResourceLocation.withDefaultNamespace("stone");
// パース
ResourceLocation parsed = ResourceLocation.parse("mymod:my_block");
// パース（安全）
ResourceLocation parsed2 = ResourceLocation.tryParse("mymod:my_block");
```

### 5.3 ユーティリティメソッドへの集約

```java
// 全Modで推奨: ヘルパーメソッドを定義
public class MyMod {
    public static final String MOD_ID = "mymod";

    public static ResourceLocation id(String path) {
        return ResourceLocation.fromNamespaceAndPath(MOD_ID, path);
    }
}

// 使用
ResourceLocation id = MyMod.id("my_packet");
// → ResourceLocation.fromNamespaceAndPath("mymod", "my_packet")
```

### 5.4 全メソッド早見表

| 目的 | Forge 1.20.1 | NeoForge 1.21.1 |
|---|---|---|
| Mod ID + path | `new ResourceLocation(modid, path)` | `ResourceLocation.fromNamespaceAndPath(modid, path)` |
| Vanilla (minecraft:) | `new ResourceLocation(path)` | `ResourceLocation.withDefaultNamespace(path)` |
| 文字列パース | `new ResourceLocation(string)` | `ResourceLocation.parse(string)` |
| 安全パース | `ResourceLocation.tryCreate(string)` | `ResourceLocation.tryParse(string)` |
| 妥当性チェック | `ResourceLocation.isValidResourceLocation(string)` | `ResourceLocation.isValidPath(string)` |

---

## 6. DeferredRegister 型付きAPI変更

### 6.1 変更点

```java
// Before (Forge 1.20.1)
DeferredRegister<Block> BLOCKS = DeferredRegister.create(
    ForgeRegistries.BLOCKS, "mymod");
DeferredRegister<Item> ITEMS = DeferredRegister.create(
    ForgeRegistries.ITEMS, "mymod");

// After (NeoForge 1.21.1)
// オプションA: 型専用メソッド
DeferredRegister.Blocks BLOCKS = DeferredRegister.createBlocks("mymod");
DeferredRegister.Items ITEMS = DeferredRegister.createItems("mymod");

// オプションB: 汎用メソッド（レジストリキー指定）
DeferredRegister<Block> BLOCKS = DeferredRegister.create(
    BuiltInRegistries.BLOCK, "mymod");
DeferredRegister<Item> ITEMS = DeferredRegister.create(
    BuiltInRegistries.ITEM, "mymod");
```

### 6.2 Registry キーの移行

```java
// Before (Forge 1.20.1) — ForgeRegistries.*
ForgeRegistries.BLOCKS
ForgeRegistries.ITEMS
ForgeRegistries.BLOCK_ENTITY_TYPES
ForgeRegistries.ENTITY_TYPES
ForgeRegistries.FLUIDS
ForgeRegistries.SOUND_EVENTS

// After (NeoForge 1.21.1) — BuiltInRegistries.* または Registries.*
BuiltInRegistries.BLOCK
BuiltInRegistries.ITEM
BuiltInRegistries.BLOCK_ENTITY_TYPE
BuiltInRegistries.ENTITY_TYPE
BuiltInRegistries.FLUID
BuiltInRegistries.SOUND_EVENT

// Data Component, Attachment などは Registries.*
Registries.DATA_COMPONENT_TYPE
NeoForgeRegistries.ATTACHMENT_TYPES
```

### 6.3 全 DeferredRegister 使用例

```java
public class MyRegistries {
    // Blocks
    public static final DeferredRegister.Blocks BLOCKS =
        DeferredRegister.createBlocks("mymod");

    // Items
    public static final DeferredRegister.Items ITEMS =
        DeferredRegister.createItems("mymod");

    // BlockEntityTypes
    public static final DeferredRegister<BlockEntityType<?>> BLOCK_ENTITIES =
        DeferredRegister.create(BuiltInRegistries.BLOCK_ENTITY_TYPE, "mymod");

    // EntityTypes
    public static final DeferredRegister<EntityType<?>> ENTITIES =
        DeferredRegister.create(BuiltInRegistries.ENTITY_TYPE, "mymod");

    // Data Components
    public static final DeferredRegister<DataComponentType<?>> DATA_COMPONENTS =
        DeferredRegister.create(Registries.DATA_COMPONENT_TYPE, "mymod");

    // Attachments
    public static final DeferredRegister<AttachmentType<?>> ATTACHMENTS =
        DeferredRegister.create(NeoForgeRegistries.ATTACHMENT_TYPES, "mymod");

    // Creative Mode Tabs
    public static final DeferredRegister<CreativeModeTab> CREATIVE_TABS =
        DeferredRegister.create(BuiltInRegistries.CREATIVE_MODE_TAB, "mymod");

    // 全登録実行
    public static void init(IEventBus modBus) {
        BLOCKS.register(modBus);
        ITEMS.register(modBus);
        BLOCK_ENTITIES.register(modBus);
        ENTITIES.register(modBus);
        DATA_COMPONENTS.register(modBus);
        ATTACHMENTS.register(modBus);
        CREATIVE_TABS.register(modBus);
    }
}
```

---

## 7. @OnlyIn → クライアント分離

### 7.1 変更の本質

`@OnlyIn(Dist.CLIENT)` は**パッケージ変更**（`net.minecraftforge.api.distmarker` → `net.neoforged.api.distmarker`）されたが、アノテーション自体は存続。`DistExecutor` は廃止。

### 7.2 Before → After

```java
// Before (Forge 1.20.1)
import net.minecraftforge.api.distmarker.Dist;
import net.minecraftforge.api.distmarker.OnlyIn;

@OnlyIn(Dist.CLIENT)
public class MyClientOnlyClass { }

// 実行時クライアントチェック
DistExecutor.unsafeRunWhenOn(Dist.CLIENT,
    () -> () -> doClientThing());

// After (NeoForge 1.21.1)
import net.neoforged.api.distmarker.Dist;
import net.neoforged.api.distmarker.OnlyIn;

// アノテーションは同じ使い方
@OnlyIn(Dist.CLIENT)
public class MyClientOnlyClass { }

// DistExecutor の代わり: 単純なレベルチェック
if (FMLEnvironment.dist == Dist.CLIENT) {
    doClientThing();
}
```

### 7.3 イベントハンドラのクライアント分離

```java
// Before (Forge 1.20.1)
@Mod.EventBusSubscriber(value = Dist.CLIENT, modid = "mymod")
public class ClientEvents {
    @SubscribeEvent
    public static void onClientSetup(FMLClientSetupEvent event) { }
}

// After (NeoForge 1.21.1) — クラスレベル
@EventBusSubscriber(value = Dist.CLIENT, modid = "mymod")
public class ClientEvents {
    @SubscribeEvent
    static void registerKeyMappings(
            RegisterKeyMappingsEvent event) { }
}

// After (NeoForge 1.21.1) — メソッドレベルも可能
@SubscribeEvent
@OnlyIn(Dist.CLIENT)
static void clientOnlyHandler(SomeEvent event) { }
```

### 7.4 クライアント専用パケットハンドラ

```java
// ClientboundPacket のハンドラで安全なクライアントクラス参照
public record EffectPacket(Vec3 pos, int color)
        implements CustomPacketPayload {

    // クライアント限定のハンドラを内部クラスに
    @OnlyIn(Dist.CLIENT)
    public static class ClientHandler {
        public static void handle(EffectPacket packet) {
            // Minecraft.getInstance() やクライアント専用APIを使用
        }
    }
}

// ハンドラ登録時: Supplier で遅延参照
registrar.playToClient(
    EffectPacket.TYPE,
    EffectPacket.STREAM_CODEC,
    (packet, ctx) -> ctx.enqueueWork(() ->
        EffectPacket.ClientHandler.handle(packet))
);
```

---

## 8. イベントバス命名変更（FORGE → GAME）

### 8.1 イベントバス構造

```java
// Before (Forge 1.20.1)
// 2つのイベントバス
MinecraftForge.EVENT_BUS  // 一般ゲームイベント
FMLJavaModLoadingContext.get().getModEventBus()  // Mod初期化イベント

// After (NeoForge 1.21.1)
// 2つのイベントバス（命名変更）
NeoForge.EVENT_BUS        // 一般ゲームイベント（旧 MinecraftForge.EVENT_BUS）
IEventBus modEventBus     // Mod初期化イベント（@Mod コンストラクタ経由）
```

### 8.2 Mod メインクラス

```java
// Before (Forge 1.20.1)
@Mod("mymod")
public class MyMod {
    public MyMod() {
        IEventBus modBus = FMLJavaModLoadingContext.get().getModEventBus();
        modBus.addListener(this::commonSetup);
        MinecraftForge.EVENT_BUS.register(this);
    }
}

// After (NeoForge 1.21.1)
@Mod("mymod")
public class MyMod {
    public MyMod(IEventBus modEventBus, ModContainer modContainer) {
        // modEventBus がコンストラクタで注入される
        modEventBus.addListener(this::commonSetup);

        // 一般イベントは NeoForge.EVENT_BUS
        NeoForge.EVENT_BUS.addListener(this::onServerTick);
    }
}
```

### 8.3 イベント登録パターン

```java
// === Mod Bus ===（modEventBus）
modEventBus.addListener(CapabilitySetup::registerCapabilities);
modEventBus.addListener(MyNetworkSetup::register);
modEventBus.addListener(MyDataComponents.DR::register);

// === Game Bus ===（NeoForge.EVENT_BUS）
NeoForge.EVENT_BUS.addListener(MyEvents::onServerTick);
NeoForge.EVENT_BUS.addListener(MyEvents::onPlayerLogin);
NeoForge.EVENT_BUS.addListener(MyEvents::onLivingDamage);

// @EventBusSubscriber も同様
// Mod Bus
@EventBusSubscriber(modid = "mymod", bus = EventBusSubscriber.Bus.MOD)
public class ModBusEvents { }

// Game Bus
@EventBusSubscriber(modid = "mymod", bus = EventBusSubscriber.Bus.GAME)
public class GameBusEvents { }
```

### 8.4 主要イベント移行早見表

| Forge 1.20.1 イベント | NeoForge 1.21.1 イベント |
|---|---|
| `FMLCommonSetupEvent` | `@Mod` コンストラクタ本体で実行（イベント不要） |
| `FMLClientSetupEvent` | 同上（`Dist.CLIENT` チェックで分岐） |
| `RegistryEvent.Register<T>` | `DeferredRegister.register(modBus)` |
| `RegisterCapabilitiesEvent` | 同じ（継続使用） |
| `RegisterPayloadHandlersEvent` | 同じ（継続使用） |
| `ServerTickEvent` | 同じ（パッケージ変更） |
| `ServerStartingEvent` | `ServerAboutToStartEvent` |
| `PlayerEvent.PlayerLoggedInEvent` | 同じ（パッケージ変更） |

---

## 9. Mixin 互換性レベル（JAVA_17 → JAVA_21）

### 9.1 mixins.json の更新

```json
// Before (Forge 1.20.1)
{
    "required": true,
    "minVersion": "0.8.5",
    "compatibilityLevel": "JAVA_17",
    "package": "com.mymod.mixin",
    "refmap": "mymod.refmap.json",
    "mixins": ["MixinSomeClass"],
    "client": ["MixinSomeClientClass"]
}

// After (NeoForge 1.21.1)
{
    "required": true,
    "minVersion": "0.8.5",
    "compatibilityLevel": "JAVA_21",
    "package": "com.mymod.mixin",
    "refmap": "mymod.refmap.json",
    "mixins": ["MixinSomeClass"],
    "client": ["MixinSomeClientClass"]
}
```

### 9.2 Mixin プラグインの更新

```java
// Before (Forge 1.20.1)
import org.spongepowered.asm.mixin.MixinEnvironment;
import org.spongepowered.asm.mixin.extensibility.IMixinConfigPlugin;

// After (NeoForge 1.21.1)
// 同じ SpongePowered Mixin API だが Fabric Mixin fork 推奨
// Botania は Fabric Mixin に移行 (build.gradle 依存の変更のみ)
```

### 9.3 build.gradle の Mixin 設定

```gradle
// After (NeoForge 1.21.1 — NeoGradle)
neoForge {
    // Mixin は自動的に処理される
    // RefMap 生成は NeoGradle が担当
    // 追加設定が不要な場合が多い
}

// mixins.json の refmap ファイル名を確認:
// "refmap": "mymod.refmap.json" — ビルド時に自動生成される
```

---

## 10. mods.toml → neoforge.mods.toml

### 10.1 ファイル名と場所

```
Before (Forge 1.20.1):
  src/main/resources/META-INF/mods.toml

After (NeoForge 1.21.1):
  src/main/resources/META-INF/neoforge.mods.toml
```

### 10.2 内容の変更点

```toml
# Before (Forge 1.20.1) — mods.toml
modLoader="javafml"
loaderVersion="[47,)"          # Forge version range

[[mods]]
modId="mymod"
version="1.0.0"
displayName="My Mod"
description="A mod"
# ...

[[dependencies.mymod]]
modId="forge"
mandatory=true
versionRange="[47,)"
ordering="NONE"
side="BOTH"

[[dependencies.mymod]]
modId="minecraft"
mandatory=true
versionRange="[1.20.1,1.21)"
ordering="NONE"
side="BOTH"

# ==== After (NeoForge 1.21.1) — neoforge.mods.toml ====
modLoader="javafml"
loaderVersion="[3,)"           # NeoForge version range（1から開始）

[[mods]]
modId="mymod"
version="1.0.0"
displayName="My Mod"
description="A mod"
# 新しいフィールド
# displayURL="https://example.com"
# logoFile="logo.png"
# credits="Author"
# authors="Author1, Author2"

[[dependencies.mymod]]
modId="neoforge"               # forge → neoforge
mandatory=true
versionRange="[21.0,)"
ordering="NONE"
side="BOTH"

[[dependencies.mymod]]
modId="minecraft"
mandatory=true
versionRange="[1.21.1,1.22)"   # 1.21.1 範囲
ordering="NONE"
side="BOTH"
```

### 10.3 依存関係のキーポイント

- `modId="forge"` → `modId="neoforge"`
- `loaderVersion` は `[3,)` から始まる（NeoForge のバージョン体系）
- Forge Mod の互換性レイヤーを使用する場合は `modId="minecraftforge"` 依存も追加

---

## 11. その他の移行ポイント

### 11.1 パッケージ変更一覧

| カテゴリ | Forge 1.20.1 | NeoForge 1.21.1 |
|---|---|---|
| イベントバス | `MinecraftForge.EVENT_BUS` | `NeoForge.EVENT_BUS` |
| Mod アノテーション | `@Mod("id")` | `@Mod("id")`（同じ） |
| Sided アノテーション | `net.minecraftforge.api.distmarker` | `net.neoforged.api.distmarker` |
| レジストリ | `ForgeRegistries.BLOCKS` | `BuiltInRegistries.BLOCK` |
| Data Component | (なし) | `net.minecraft.core.component.DataComponentType` |
| Attachment | (なし) | `net.neoforged.neoforge.attachment.AttachmentType` |
| Capability | `net.minecraftforge.common.capabilities` | `net.neoforged.neoforge.capabilities` |
| ネットワーク | `net.minecraftforge.network` | `net.neoforged.neoforge.network` |
| PacketDistributor | `net.minecraftforge.network` | `net.neoforged.neoforge.network`（同じ） |

### 11.2 Item.Properties の新メソッド

```java
// Before (Forge 1.20.1) — NBT hack や FireResistant フラグ
new Item.Properties().fireResistant()

// After (NeoForge 1.21.1) — Data Component ベース
new Item.Properties()
    .fireResistant()               // 同じ
    .setNoRepair()                 // 修理不可（新設: NBT hack 不要）
    .component(MyData.KEY.get(), defaultValue)  // デフォルトComponent設定
```

### 11.3 ツールTier / 防具Material

```java
// Before (Forge 1.20.1)
Tiers.MY_TIER = TierSortingRegistry.registerTier(...)
ArmorMaterials.MY_ARMOR = new ArmorMaterial(...)

// After (NeoForge 1.21.1)
// ToolMaterial, ArmorMaterial は Record 化
// Tier は ToolMaterial を実装
public static final ToolMaterial MY_TIER = new ToolMaterial(
    BlocksTags.INCORRECT_FOR_MY_TOOL,
    500,  // durability
    6.0F, // speed
    2.0F, // attackDamageBonus
    14,   // enchantmentValue
    () -> Ingredient.of(MyItems.MY_INGOT.get())
);
```

### 11.4 Damage Type / ダメージシステム

```java
// Before (Forge 1.20.1) — DamageSource
DamageSource source = DamageSource.mobAttack(entity);

// After (NeoForge 1.21.1) — DamageSource + DamageType
// DamageType は Data Component になった
DamageSource source = new DamageSource(
    entity.damageSources().mobAttack(entity).typeHolder(),
    entity
);
```

### 11.5 タグの更新（Convention Tags）

```java
// Before (Forge 1.20.1) — forge: プレフィックス
// #forge:ingots/iron
// #forge:ores/copper

// After (NeoForge 1.21.1) — c: プレフィックス（Fabric と統一）
// #c:ingots/iron
// #c:ores/copper
// ConventionTags ではなく CommonTags に移行傾向
```

### 11.6 エンチャント

```java
// Before (Forge 1.20.1)
Enchantment enchant = new MyEnchantment(
    Enchantment.Rarity.RARE,
    EnchantmentCategory.WEAPON,
    new EquipmentSlot[]{EquipmentSlot.MAINHAND}
);

// After (NeoForge 1.21.1) — Enchantment は Data Component 化
// Enchantment は Registry に直接登録（ビルダーパターン）
public static final DeferredRegister<Enchantment> ENCHANTMENTS =
    DeferredRegister.create(BuiltInRegistries.ENCHANTMENT, "mymod");

public static final RegistryObject<Enchantment> MY_ENCHANT =
    ENCHANTMENTS.register("my_enchant",
        () -> new Enchantment(...));
```

### 11.7 ブロックエンティティ

```java
// Before (Forge 1.20.1)
BlockEntityType<MyBlockEntity> TYPE =
    BlockEntityType.Builder.of(MyBlockEntity::new, MY_BLOCK.get())
        .build(null);

// After (NeoForge 1.21.1)
// Supplier 型が変更（Block ではなく BlockEntityType.BlockEntitySupplier<T>）
public static final DeferredRegister<BlockEntityType<?>> BLOCK_ENTITIES =
    DeferredRegister.create(BuiltInRegistries.BLOCK_ENTITY_TYPE, "mymod");

public static final Supplier<BlockEntityType<MyBlockEntity>> MY_BE =
    BLOCK_ENTITIES.register("my_be",
        () -> new BlockEntityType<>(
            MyBlockEntity::new,
            Set.of(MY_BLOCK.get())
        ));
```

### 11.8 Creative Mode Tab

```java
// After (NeoForge 1.21.1) — 新しいビルダーパターン
public static final DeferredRegister<CreativeModeTab> CREATIVE_TABS =
    DeferredRegister.create(BuiltInRegistries.CREATIVE_MODE_TAB, "mymod");

public static final Supplier<CreativeModeTab> MY_TAB =
    CREATIVE_TABS.register("my_tab", () -> CreativeModeTab.builder()
        .title(Component.translatable("itemGroup.mymod"))
        .icon(() -> new ItemStack(MyItems.MY_ITEM.get()))
        .displayItems((params, output) -> {
            output.accept(MyItems.MY_ITEM.get());
            output.accept(MyBlocks.MY_BLOCK.get());
        })
        .build());
```

---

## 12. 包括的移行チェックリスト

### Phase 1: ビルドシステム
- [ ] `build.gradle` の `net.minecraftforge.gradle` → `net.neoforged.moddev`
- [ ] `minecraft_version` → `1.21.1`
- [ ] `neoforge_version` → `21.1.x` 以降
- [ ] Java 21 の設定（`java.toolchain.languageVersion = 21`）
- [ ] `mixin { add sourceSets.main, "mymod.refmap.json" }` の確認

### Phase 2: 設定ファイル
- [ ] `mods.toml` → `neoforge.mods.toml`（リネーム）
- [ ] `modId="forge"` → `modId="neoforge"`
- [ ] `loaderVersion` の範囲更新
- [ ] `minecraft` 依存のバージョン範囲を `[1.21.1,1.22)` に

### Phase 3: パッケージインポート
- [ ] `net.minecraftforge` → `net.neoforged.neoforge`（大部分）
- [ ] `net.minecraftforge.api.distmarker` → `net.neoforged.api.distmarker`
- [ ] `MinecraftForge.EVENT_BUS` → `NeoForge.EVENT_BUS`
- [ ] `ForgeRegistries.*` → `BuiltInRegistries.*` または `Registries.*`
- [ ] `new ResourceLocation(...)` → `ResourceLocation.fromNamespaceAndPath(...)`

### Phase 4: Capability 移行
- [ ] 全 `LazyOptional<T>` コードを削除
- [ ] 全 `ICapabilityProvider` 実装を削除
- [ ] `invalidateCaps()` override を削除
- [ ] `BlockCapability<T, Direction>` 定義を新規作成
- [ ] `RegisterCapabilitiesEvent` ハンドラを実装
- [ ] `level.getCapability()` の呼び出しを `T` 直接返却に更新

### Phase 5: Data Component 移行
- [ ] `DeferredRegister<DataComponentType<?>>` を新規作成
- [ ] 各 Component に Codec + StreamCodec を定義
- [ ] `Item.Properties.component()` でデフォルト値設定
- [ ] `stack.getOrCreateTag()` → `stack.getOrDefault(component, default)`
- [ ] `tag.put*()` → `stack.set(component, value)`
- [ ] `tag.get*()` → `stack.getOrDefault(component, default)`
- [ ] 全 NBT 操作コードを削除

### Phase 6: Data Attachment 移行
- [ ] Entity Capability → `AttachmentType<T>` 定義
- [ ] `DeferredRegister<AttachmentType<?>>` を作成
- [ ] `entity.getCapability()` → `entity.getData(attachment)`
- [ ] BlockEntity の能力公開は `BlockCapability` で維持

### Phase 7: ネットワーク移行
- [ ] `SimpleChannel` を全削除
- [ ] 全パケットを `record implements CustomPacketPayload` に変換
- [ ] `StreamCodec` を全パケットに定義
- [ ] `RegisterPayloadHandlersEvent` ハンドラを実装
- [ ] `PacketDistributor.sendToServer/packetsToPlayer/...` に配送更新

### Phase 8: Mixin
- [ ] `compatibilityLevel` → `JAVA_21`
- [ ] `@Overwrite` → `@Inject` に置換（存在する場合）
- [ ] Minecraft クラス名変更の追従

### Phase 9: テストと検証
- [ ] `gradlew build` が成功すること
- [ ] Data Component が NBT に正しくシリアライズされること
- [ ] ネットワークパケットが正常に送受信されること
- [ ] Capability が正しくプロバイドされること
- [ ] 既存ワールドのデータ互換性（DataFixer の必要性判断）

---

## 付録A: 全移行パターン一覧表

| # | パターン | Forge 1.20.1 | NeoForge 1.21.1 |
|---|---|---|---|
| 1 | アイテムデータ | `CompoundTag` on `ItemStack` | `DataComponentType<T>` + Codec + StreamCodec |
| 2 | Entity データ | `EntityCapability` + `LazyOptional` | `AttachmentType<T>` |
| 3 | BlockEntity 能力 | `ICapabilityProvider` + `LazyOptional` | `BlockCapability<T, Direction>` + `RegisterCapabilitiesEvent` |
| 4 | Item 能力 | `ICapabilityProvider.initCapabilities()` | `ItemCapability<T, Void>` + `RegisterCapabilitiesEvent` |
| 5 | ネットワーク | `SimpleChannel` + discriminator | `CustomPacketPayload` record + `PayloadRegistrar` |
| 6 | ResourceLocation | `new ResourceLocation(ns, p)` | `ResourceLocation.fromNamespaceAndPath(ns, p)` |
| 7 | Registry | `DeferredRegister.create(ForgeRegistries.X, id)` | `DeferredRegister.create(BuiltInRegistries.X, id)` |
| 8 | イベントバス | `MinecraftForge.EVENT_BUS` | `NeoForge.EVENT_BUS` |
| 9 | Mod バス取得 | `FMLJavaModLoadingContext.get().getModEventBus()` | `@Mod` コンストラクタ注入 |
| 10 | Mixin レベル | `JAVA_17` | `JAVA_21` |
| 11 | Mod 設定 | `mods.toml` | `neoforge.mods.toml` |
| 12 | 依存 modId | `forge` | `neoforge` |
| 13 | Convention タグ | `forge:ingots/iron` | `c:ingots/iron` |
| 14 | クライアント分離 | `@OnlyIn(Dist.CLIENT)` + `DistExecutor` | `@OnlyIn(Dist.CLIENT)` + 直接チェック |
| 15 | Item repair 無効化 | NBT hack | `Item.Properties.setNoRepair()` |
| 16 | Enchantment | `Enchantment` コンストラクタ | Registry 直接登録 |
| 17 | ツールTier | `TierSortingRegistry` | `ToolMaterial` record |
| 18 | 防具Material | `ArmorMaterial` クラス | `ArmorMaterial` record |
| 19 | ビルドシステム | ForgeGradle | NeoGradle (`net.neoforged.moddev`) |
| 20 | パケット配送 | `SimpleChannel.sendToServer()` | `PacketDistributor.sendToServer()` |

## 付録B: 重要な実装事例

### Botania の Data Component パターン

- 80+ Data Components、すべて `persistent` + `networkSynchronized` の dual serialization
- `snake_case` 命名バリデーション（`[a-z]+(?:_[a-z0-9]+)*`）
- `Unit` Component で boolean フラグを表現、`persistent`/`transient` を区別
- `DefaultManaItemImpl` record — NBT を完全に排除

### AE2 の BlockCapability パターン

- `BlockCapability` を 3段階のイベント優先度で登録（HIGH, NORMAL, LOW）
- `serverPlayer.connection.send()` による直接パケット送信
- 非同期クラフト計算（`CachedThreadPool`）
- ロックフリーなストレージ操作のキューイング

### Created のネットワーク抽象化

- Package レベルの `@FieldsAreNonnullByDefault` + `@MethodsReturnNonnullByDefault` 設定

---

> **最終更新**: 2026-06-07
> **検証済みバージョン**: NeoForge 21.1.x, Minecraft 1.21.1
