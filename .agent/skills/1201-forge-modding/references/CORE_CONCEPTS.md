# Registry・Event・Sidednessの基礎

## Registry（登録システム）

Minecraftのすべてのオブジェクト（Block, Item, Entity など）はRegistryに登録される。Moddingでは **DeferredRegister + RegistryObject** が標準的な登録方法。

### DeferredRegister のパターン（1.20.1 Forge）

```java
public class ModBlocks {
    public static final DeferredRegister<Block> BLOCKS = DeferredRegister.create(ForgeRegistries.BLOCKS, MODID);
    public static final RegistryObject<Block> MY_BLOCK = BLOCKS.register("my_block", MyBlock::new);
}

public class ModItems {
    public static final DeferredRegister<Item> ITEMS = DeferredRegister.create(ForgeRegistries.ITEMS, MODID);
    public static final RegistryObject<Item> MY_ITEM = ITEMS.register("my_item", Item::new);
}

public class ModBlockEntities {
    public static final DeferredRegister<BlockEntityType<?>> BLOCK_ENTITY_TYPES = DeferredRegister.create(ForgeRegistries.BLOCK_ENTITY_TYPES, MODID);
    public static final RegistryObject<BlockEntityType<MyBlockEntity>> MY_BE = BLOCK_ENTITY_TYPES.register("my_be",
        () -> BlockEntityType.Builder.of(MyBlockEntity::new, ModBlocks.MY_BLOCK.get()).build(null));
}
```

すべての `DeferredRegister` はメインModクラス（コンストラクタ）で `Bus.MOD` に登録すること：

```java
@Mod(MODID)
public class MyMod {
    public MyMod() {
        IEventBus modEventBus = FMLJavaModLoadingContext.get().getModEventBus();
        ModBlocks.BLOCKS.register(modEventBus);
        ModItems.ITEMS.register(modEventBus);
        ModBlockEntities.BLOCK_ENTITY_TYPES.register(modEventBus);
    }
}
```

## Event Bus

Forge には **2つのEvent Bus** が存在する：

1. **Mod Event Bus** (`FMLJavaModLoadingContext.get().getModEventBus()`)
   - ロード時の登録・セットアップに関するイベント
   - `DeferredRegister.register()` はここに向ける
   - `FMLCommonSetupEvent`, `FMLClientSetupEvent`, `GatherDataEvent` など

2. **Forge Event Bus** (`MinecraftForge.EVENT_BUS`)
   - ゲームプレイ中のイベント
   - ブロック破壊、プレイヤーログイン、ティック など
   - 常に `MinecraftForge.EVENT_BUS.register(...)` または `@EventBusSubscriber(bus = Bus.FORGE)`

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

### @Mod.EventBusSubscriber

クラス全体を自動登録するアノテーション。`bus` と `value` を正しく指定する：

```java
// Mod Event Bus（ロード時）
@Mod.EventBusSubscriber(modid = MODID, bus = Mod.EventBusSubscriber.Bus.MOD)
public class ModEventSubscriber {
    @SubscribeEvent
    public static void onCommonSetup(FMLCommonSetupEvent event) { ... }
}

// Forge Event Bus（ゲーム中）
@Mod.EventBusSubscriber(modid = MODID, bus = Mod.EventBusSubscriber.Bus.FORGE)
public class GameEventSubscriber {
    @SubscribeEvent
    public static void onBreak(BlockEvent.BreakEvent event) { ... }
}

// クライアント限定（Mod Bus）
@Mod.EventBusSubscriber(modid = MODID, bus = Mod.EventBusSubscriber.Bus.MOD, value = Dist.CLIENT)
public class ClientEventSubscriber {
    @SubscribeEvent
    public static void onClientSetup(FMLClientSetupEvent event) { ... }
}
```

## Sidedness（サーバー/クライアント）

### Physical Side（物理的サイド）

- `Dist.CLIENT`：実際にクライアントアプリとして動作している（シングルプレイ含む）
- `Dist.DEDICATED_SERVER`：専用サーバーとして動作している

### Logical Side（論理サイド）

- `Level.isClientSide == true`：論理的にクライアント側（レンダリング、入力処理など）
- `Level.isClientSide == false`：論理的にサーバー側（ワールド更新、ゲームロジック）
- シングルプレイでも、統合サーバー（Integrated Server）が `isClientSide == false` のワールドを持つ

### 判断の優先順位

1. **ワールド内の処理** → `level.isClientSide` を使う（論理サイド）
2. **クラスロード・登録の分岐** → `Dist`（物理サイド）または `FMLClientSetupEvent` を使う
3. **絶対に `@OnlyIn` をModコードで使わない** — これはForge内部専用。Modコードで使うとマルチプレイでクラッシュする。

### クライアント専用コードの分離パターン

```java
public MyMod() {
    IEventBus modEventBus = FMLJavaModLoadingContext.get().getModEventBus();
    DistExecutor.unsafeRunWhenOn(Dist.CLIENT, () -> () -> modEventBus.addListener(this::clientSetup));
}

// または @EventBusSubscriber(modid = MODID, bus = Bus.MOD, value = Dist.CLIENT) で分離したクラスに書く
```

## ティック（Tick）

Minecraftは固定20 TPS（Ticks Per Second）。すべてのゲームロジックはティック単位で動作する。

- `LevelTickEvent` / `ServerTickEvent` / `ClientTickEvent` でティック毎の処理をフック可能
- BlockEntity の `tick()` は `BlockEntityTicker` を通じて実装する
