# 高度な機能（Capability・Data Attachment・描画・WorldGen）

## Capability（NeoForge 1.21.1）

NeoForge 1.21.x では Capability システムが大幅に変更されました。

### 主な変更点

- `LazyOptional` は廃止されました。
- Capability は `level.getCapability(...)` や `entity.getCapability(...)` で直接取得します。
- `BlockCapabilityCache` を使って頻繁な Capability クエリを最適化できます。

### BlockEntity に Capability を持たせる

```java
public class MyBlockEntity extends BlockEntity {
    private final ItemStackHandler itemHandler = new ItemStackHandler(SLOT_COUNT) {
        @Override
        protected void onContentsChanged(int slot) {
            setChanged(); // 保存対象にマーク
            if (level != null) {
                level.sendBlockUpdated(worldPosition, getBlockState(), getBlockState(), Block.UPDATE_ALL);
            }
        }
    };

    public IItemHandler getItemHandler() {
        return itemHandler;
    }
}
```

### Capability の登録

```java
@SubscribeEvent
public static void onRegisterCapabilities(RegisterCapabilitiesEvent event) {
    event.registerBlockEntity(Capabilities.ItemHandler.BLOCK, ModBlockEntities.MY_BE.get(),
        (be, direction) -> be.getItemHandler());
}
```

### Capability の取得

```java
// Block から取得
IItemHandler handler = level.getCapability(Capabilities.ItemHandler.BLOCK, pos, direction);

// Entity から取得
IItemHandler handler = entity.getCapability(Capabilities.ItemHandler.ENTITY);

// ItemStack から取得
IItemHandler handler = stack.getCapability(Capabilities.ItemHandler.ITEM);
```

### BlockCapabilityCache（パフォーマンス最適化）

同じ位置の Capability を毎ティック取得する場合、キャッシュを使う：

```java
private BlockCapabilityCache<IItemHandler, Direction> capabilityCache;

@Override
public void onLoad() {
    super.onLoad();
    capabilityCache = BlockCapabilityCache.create(
        Capabilities.ItemHandler.BLOCK, (ServerLevel) level, worldPosition, null);
}

public void tick() {
    IItemHandler handler = capabilityCache.getCapability();
    if (handler != null) { ... }
}
```

### Capability 変更時の無効化

Capability の実装が変わる場合（例：BlockEntity の向き変更など）は無効化が必要：

```java
level.invalidateCapabilities(pos);
```

## Data Attachment（1.20.5+ / 1.21.x）

Data Attachment は BlockEntity・Entity・Chunk にデータを動的に付与するシステムです。
**ItemStack には使えません** — ItemStack には Data Component を使ってください。

### AttachmentType の登録

```java
public class ModAttachments {
    public static final DeferredRegister<AttachmentType<?>> ATTACHMENT_TYPES =
        DeferredRegister.create(NeoForgeRegistries.ATTACHMENT_TYPES, MODID);

    public static final DeferredHolder<AttachmentType<?>, AttachmentType<Integer>> COUNTER =
        ATTACHMENT_TYPES.register("counter",
            () -> AttachmentType.builder(() -> 0)
                .serialize(Codec.INT)
                .build());
}
```

### データの読み書き

```java
// BlockEntity / Entity / Chunk で共通のAPI
int count = holder.getData(ModAttachments.COUNTER.get());
holder.setData(ModAttachments.COUNTER.get(), count + 1);

if (holder.hasData(ModAttachments.COUNTER.get())) { ... }
```

`setData` は BlockEntity の場合自動的に `setChanged()` を呼び出し、Chunk の場合 `setUnsaved()` を呼び出します。

### 同期

Data Attachment のデータはデフォルトでクライアントに同期されません。必要に応じて Packet で同期してください。

## 描画・レンダリング

### BlockEntityRenderer（BER）

```java
public class ExampleRenderer implements BlockEntityRenderer<ExampleBlockEntity> {
    public ExampleRenderer(BlockEntityRendererProvider.Context context) {}

    @Override
    public void render(ExampleBlockEntity be, float partialTick, PoseStack poseStack, MultiBufferSource bufferSource, int packedLight, int packedOverlay) {
        poseStack.pushPose();
        // 描画処理
        poseStack.popPose();
    }
}
```

登録（クライアント限定）：

```java
@EventBusSubscriber(modid = MODID, value = Dist.CLIENT)
public class ClientSetup {
    @SubscribeEvent
    public static void onRegisterRenderers(EntityRenderersEvent.RegisterRenderers event) {
        event.registerBlockEntityRenderer(ModBlockEntities.EXAMPLE_BE.get(), ExampleRenderer::new);
    }
}
```

## WorldGen（ワールド生成）

### Datapack Registry

1.21.x では WorldGen は Datapack Registry として扱われます。コードから生成するには `DatapackBuiltinEntriesProvider` + `RegistrySetBuilder` を使います（DATA.md 参照）。

### BiomeModifier

Biome ごとに構造物や鉱脈を追加するには NeoForge の `BiomeModifier` を使います。詳細は NeoForge 公式ドキュメントを参照してください。
