# 高度な機能（Capability・描画・WorldGen）

## Capability（1.20.1 Forge）

Capabilityはブロック・エンティティ・アイテム・チャンクなどに「振る舞い」を動的に付与するシステム。

### 標準Capability（IItemHandler / IEnergyStorage / IFluidHandler）

Forge提供の標準Capability：
- `IItemHandler`：インベントリアクセス
- `IFluidHandler`：液体アクセス
- `IEnergyStorage`：エネルギー（RF風）アクセス

### BlockEntityにCapabilityを持たせる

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

    private LazyOptional<IItemHandler> lazyItemHandler = LazyOptional.empty();

    public MyBlockEntity(BlockPos pos, BlockState state) {
        super(ModBlockEntities.MY_BE.get(), pos, state);
    }

    @Override
    public void onLoad() {
        super.onLoad();
        lazyItemHandler = LazyOptional.of(() -> itemHandler);
    }

    @Nonnull
    @Override
    public <T> LazyOptional<T> getCapability(@Nonnull Capability<T> cap, @Nullable Direction side) {
        if (cap == ForgeCapabilities.ITEM_HANDLER) {
            return lazyItemHandler.cast();
        }
        return super.getCapability(cap, side);
    }

    @Override
    public void invalidateCaps() {
        super.invalidateCaps();
        lazyItemHandler.invalidate();
    }
}
```

### Capabilityの取得

```java
LazyOptional<IItemHandler> cap = blockEntity.getCapability(ForgeCapabilities.ITEM_HANDLER, direction);
if (cap.isPresent()) {
    cap.ifPresent(handler -> {
        // アイテム操作
    });
}
```

### AttachCapabilitiesEvent（既存オブジェクトへの付与）

```java
@SubscribeEvent
public static void onAttachCapability(AttachCapabilitiesEvent<ItemStack> event) {
    if (event.getObject().getItem() == ModItems.MY_ITEM.get()) {
        event.addCapability(new ResourceLocation(MODID, "my_cap"), new MyCapabilityProvider());
    }
}
```

### Capabilityのデータ永続化

`ItemStackHandler` は `INBTSerializable<CompoundTag>` を実装しているため、BlockEntityの `saveAdditional` / `loadAdditional` でNBTに保存・復元できる。

```java
@Override
public void saveAdditional(CompoundTag tag, HolderLookup.Provider registries) {
    super.saveAdditional(tag, registries);
    tag.put("Inventory", itemHandler.serializeNBT(registries));
}

@Override
public void loadAdditional(CompoundTag tag, HolderLookup.Provider registries) {
    super.loadAdditional(tag, registries);
    itemHandler.deserializeNBT(registries, tag.getCompound("Inventory"));
}
```

## 描画・レンダリング

### BlockEntityRenderer（BER）

BlockEntityに対して動的な描画が必要な場合：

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
@SubscribeEvent
public static void onRegisterRenderers(EntityRenderersEvent.RegisterRenderers event) {
    event.registerBlockEntityRenderer(ModBlockEntities.EXAMPLE_BE.get(), ExampleRenderer::new);
}
```

## WorldGen（ワールド生成）

### ConfiguredFeature / PlacedFeature

1.20.1 では WorldGen は **Datapack Registry** としてJSONで定義するか、コードで `DatapackBuiltinEntriesProvider` を使って生成する。

```java
public class ModWorldGenProvider extends DatapackBuiltinEntriesProvider {
    public ModWorldGenProvider(PackOutput output, CompletableFuture<HolderLookup.Provider> registries) {
        super(output, registries, new RegistrySetBuilder()
            .add(Registries.CONFIGURED_FEATURE, context -> {
                context.register(...);
            })
            .add(Registries.PLACED_FEATURE, context -> {
                context.register(...);
            }),
            Set.of(MODID));
    }
}
```

登録：

```java
private void onGatherData(GatherDataEvent event) {
    event.getGenerator().addProvider(true, new ModWorldGenProvider(event.getGenerator().getPackOutput(), event.getLookupProvider()));
}
```

### BiomeModifier

Biomeごとに構造物や鉱脈を追加するには `BiomeModifier`（Forge提供）を使う。詳細は公式ドキュメント参照。
