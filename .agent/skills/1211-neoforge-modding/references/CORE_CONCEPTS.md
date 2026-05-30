# Registry・Event・Sidednessの基礎

## Registry（登録システム）

Minecraftのすべてのオブジェクト（Block, Item, Entity など）はRegistryに登録される。NeoForge 1.21.x では **DeferredRegister** + **DeferredHolder**（または `Supplier`）が標準的な登録方法です。

### DeferredRegister のパターン

```java
public class ModBlocks {
    public static final DeferredRegister.Blocks BLOCKS = DeferredRegister.createBlocks(MODID);
    public static final DeferredBlock<MyBlock> MY_BLOCK = BLOCKS.register("my_block", MyBlock::new);
}

public class ModItems {
    public static final DeferredRegister.Items ITEMS = DeferredRegister.createItems(MODID);
    public static final DeferredItem<Item> MY_ITEM = ITEMS.register("my_item", Item::new);
}

public class ModBlockEntities {
    public static final DeferredRegister<BlockEntityType<?>> BLOCK_ENTITY_TYPES =
        DeferredRegister.create(BuiltInRegistries.BLOCK_ENTITY_TYPE, MODID);
    public static final DeferredHolder<BlockEntityType<?>, BlockEntityType<MyBlockEntity>> MY_BE =
        BLOCK_ENTITY_TYPES.register("my_be",
            () -> BlockEntityType.Builder.of(MyBlockEntity::new, ModBlocks.MY_BLOCK.get()).build(null));
}
```

すべての `DeferredRegister` はメインModクラスのコンストラクタで `modBus` に登録すること：

```java
@Mod(MODID)
public class MyMod {
    public MyMod(IEventBus modEventBus, ModContainer modContainer) {
        ModBlocks.BLOCKS.register(modEventBus);
        ModItems.ITEMS.register(modEventBus);
        ModBlockEntities.BLOCK_ENTITY_TYPES.register(modEventBus);
    }
}
```

### ResourceLocation

1.21.x では `new ResourceLocation(...)` は非推奨。代わりに以下を使う：

```java
ResourceLocation id = ResourceLocation.fromNamespaceAndPath(MODID, "my_path");
```

## Event Bus

NeoForge には **2つのEvent Bus** が存在する：

1. **Mod Event Bus**（コンストラクタの `IEventBus` パラメータ）
   - ロード時の登録・セットアップに関するイベント
   - `DeferredRegister.register()` はここに向ける
   - `FMLCommonSetupEvent`, `FMLClientSetupEvent`, `GatherDataEvent`, `RegisterPayloadHandlersEvent` など

2. **NeoForge Event Bus** (`NeoForge.EVENT_BUS`)
   - ゲームプレイ中のイベント
   - ブロック破壊、プレイヤーログイン、ティック など
   - `NeoForge.EVENT_BUS.addListener(...)` または `@EventBusSubscriber`

### イベントハンドラの書き方

```java
// インスタンスメソッドとして登録（Mod Event Bus）
modEventBus.addListener(this::onCommonSetup);

// 静的メソッド + @SubscribeEvent
@SubscribeEvent
public static void onCommonSetup(FMLCommonSetupEvent event) {
    event.enqueueWork(() -> {
        // ここで同期的に実行したい初期化処理
    });
}
```

### @EventBusSubscriber

NeoForge 1.21.x の最新版では、静的メソッドに `@SubscribeEvent` を付けたクラスに `@EventBusSubscriber` を付けると、**自動的に適切なBusに登録**されます（`bus` の明示が不要になった）。ただし特定のBusに限定したい場合は `bus = EventBusSubscriber.Bus.MOD` または `Bus.GAME` を指定できます。

```java
// Mod Event Bus（ロード時）
@EventBusSubscriber(modid = MODID)
public class ModEventSubscriber {
    @SubscribeEvent
    public static void onCommonSetup(FMLCommonSetupEvent event) { ... }
}

// NeoForge Event Bus（ゲーム中）
@EventBusSubscriber(modid = MODID)
public class GameEventSubscriber {
    @SubscribeEvent
    public static void onBreak(BlockEvent.BreakEvent event) { ... }
}

// クライアント限定
@EventBusSubscriber(modid = MODID, value = Dist.CLIENT)
public class ClientEventSubscriber {
    @SubscribeEvent
    public static void onClientSetup(FMLClientSetupEvent event) { ... }
}
```

## Sidedness（サーバー/クライアント）

### Physical Side（物理的サイド）

- `FMLEnvironment.dist == Dist.CLIENT`：実際にクライアントアプリとして動作している
- `FMLEnvironment.dist == Dist.DEDICATED_SERVER`：専用サーバーとして動作している

### Logical Side（論理サイド）

- `Level.isClientSide() == true`：論理的にクライアント側
- `Level.isClientSide() == false`：論理的にサーバー側
- シングルプレイでも統合サーバーが `isClientSide() == false` のワールドを持つ

### 判断の優先順位

1. **ワールド内の処理** → `level.isClientSide()` を使う（論理サイド）
2. **クラスロード・登録の分岐** → `FMLEnvironment.dist` または `FMLClientSetupEvent` を使う
3. **クライアント限定エントリポイント** → `@Mod(value = MODID, dist = Dist.CLIENT)` を使う
4. **絶対に `@OnlyIn` をModコードで使わない** — これはNeoForge内部専用。

### クライアント専用コードの分離パターン

```java
@Mod(value = MODID, dist = Dist.CLIENT)
public class MyClientMod {
    public MyClientMod(IEventBus modEventBus) {
        modEventBus.addListener(this::clientSetup);
    }
}
```

またはメインModクラス内で `FMLEnvironment.dist` を使う：

```java
@Mod(MODID)
public class MyMod {
    public MyMod(IEventBus modEventBus) {
        if (FMLEnvironment.dist == Dist.CLIENT) {
            modEventBus.addListener(this::clientSetup);
        }
    }
}
```

## ティック（Tick）

Minecraftは固定20 TPS（Ticks Per Second）。すべてのゲームロジックはティック単位で動作する。

- `LevelTickEvent` / `ServerTickEvent` / `ClientTickEvent` でティック毎の処理をフック可能
- BlockEntity の `tick()` は `EntityBlock#getTicker` で `BlockEntityTicker` を返すことで実装する
