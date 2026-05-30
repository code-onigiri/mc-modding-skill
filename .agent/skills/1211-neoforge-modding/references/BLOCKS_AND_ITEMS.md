# Block・Item・BlockEntity・Menu・Data Componentの実装

## Block

### 基本登録

```java
public static final DeferredBlock<Block> EXAMPLE_BLOCK = BLOCKS.register("example_block",
    () -> new Block(BlockBehaviour.Properties.of()
        .mapColor(MapColor.STONE)
        .instrument(NoteBlockInstrument.BASEDRUM)
        .strength(1.5f, 6.0f)
        .requiresCorrectToolForDrops()
        .sound(SoundType.STONE)
    ));
```

### BlockItem（ブロックをインベントリに出す）

Blockだけを登録しても、プレイヤーはそのブロックを手に持てない。必ず `BlockItem` を `DeferredRegister.Items` に登録する。

```java
public static final DeferredItem<BlockItem> EXAMPLE_BLOCK_ITEM = ITEMS.register("example_block",
    () -> new BlockItem(EXAMPLE_BLOCK.get(), new Item.Properties()));

// 簡易版: registerSimpleBlockItem
public static final DeferredItem<BlockItem> EXAMPLE_BLOCK_ITEM = ITEMS.registerSimpleBlockItem("example_block", EXAMPLE_BLOCK);
```

### BlockState Property

```java
public static final DirectionProperty FACING = BlockStateProperties.HORIZONTAL_FACING;

@Override
protected void createBlockStateDefinition(StateDefinition.Builder<Block, BlockState> builder) {
    builder.add(FACING);
}

@Override
public BlockState getStateForPlacement(BlockPlaceContext context) {
    return defaultBlockState().setValue(FACING, context.getHorizontalDirection().getOpposite());
}
```

### VoxelShape（当たり判定）

```java
private static final VoxelShape SHAPE = Shapes.box(0, 0, 0, 1, 0.5, 1);

@Override
public VoxelShape getShape(BlockState state, BlockGetter level, BlockPos pos, CollisionContext context) {
    return SHAPE;
}
```

## BlockEntity

ステートを持つブロック（チェスト、かまどなど）には `BlockEntity` が必要。

### BlockEntityクラス

```java
public class ExampleBlockEntity extends BlockEntity {
    public ExampleBlockEntity(BlockPos pos, BlockState state) {
        super(ModBlockEntities.EXAMPLE_BLOCK_ENTITY.get(), pos, state);
    }
}
```

### BlockEntityの登録

```java
public static final DeferredHolder<BlockEntityType<?>, BlockEntityType<ExampleBlockEntity>> EXAMPLE_BLOCK_ENTITY =
    BLOCK_ENTITY_TYPES.register("example_block_entity",
        () -> BlockEntityType.Builder.of(ExampleBlockEntity::new, EXAMPLE_BLOCK.get()).build(null));
```

BlockEntityを持つBlockクラスでは `EntityBlock` インターフェースを実装し、`newBlockEntity` をOverrideする：

```java
@Override
public BlockEntity newBlockEntity(BlockPos pos, BlockState state) {
    return new ExampleBlockEntity(pos, state);
}
```

### データ永続化（NBT Save/Load）

```java
@Override
public void saveAdditional(CompoundTag tag, HolderLookup.Provider registries) {
    super.saveAdditional(tag, registries);
    tag.putInt("Counter", counter);
}

@Override
public void loadAdditional(CompoundTag tag, HolderLookup.Provider registries) {
    super.loadAdditional(tag, registries);
    counter = tag.getInt("Counter");
}
```

### クライアント同期（必須パターン）

```java
@Override
public CompoundTag getUpdateTag(HolderLookup.Provider registries) {
    CompoundTag tag = super.getUpdateTag(registries);
    saveAdditional(tag, registries);
    return tag;
}

@Override
public void handleUpdateTag(CompoundTag tag, HolderLookup.Provider registries) {
    loadAdditional(tag, registries);
}

@Override
public Packet<ClientGamePacketListener> getUpdatePacket() {
    return ClientboundBlockEntityDataPacket.create(this);
}
```

データ変更時に必ず以下を呼ぶ：

```java
setChanged(); // 保存対象にマーク（必須）
if (level != null) {
    level.sendBlockUpdated(worldPosition, getBlockState(), getBlockState(), Block.UPDATE_ALL);
}
```

## Item

### 基本

```java
public static final DeferredItem<Item> EXAMPLE_ITEM = ITEMS.register("example_item",
    () -> new Item(new Item.Properties().durability(100)));
```

### Item能力の追加

```java
public static final DeferredItem<Item> EXAMPLE_FOOD = ITEMS.register("example_food",
    () -> new Item(new Item.Properties().food(new FoodProperties.Builder()
        .nutrition(4)
        .saturationModifier(0.3f)
        .build())));
```

## Data Component（1.20.5+ / 1.21.x）

ItemStack の NBT は廃止され、**Data Component** に置き換わりました。ItemStack へのデータ付与には Data Component を使います。

### Data Component Type の登録

```java
public class ModDataComponents {
    public static final DeferredRegister.DataComponents DATA_COMPONENT_TYPES = DeferredRegister.createDataComponents(MODID);

    public static final DeferredHolder<DataComponentType<?>, DataComponentType<Integer>> CHARGE =
        DATA_COMPONENT_TYPES.registerComponentType("charge",
            builder -> builder.persistent(Codec.INT).networkSynchronized(ByteBufCodecs.INT));
}
```

`persistent(Codec)` は保存用、`networkSynchronized(StreamCodec)` は同期用です。両方、または片方を提供します。

### Item にデフォルト値を設定

```java
public static final DeferredItem<Item> BATTERY = ITEMS.register("battery",
    () -> new Item(new Item.Properties()
        .component(ModDataComponents.CHARGE.get(), 0)));
```

### コードからアクセス

```java
int charge = stack.getOrDefault(ModDataComponents.CHARGE.get(), 0);
stack.set(ModDataComponents.CHARGE.get(), charge + 1);
```

### 他Mod・バニラItemのデフォルトComponent変更

```java
@SubscribeEvent
public static void onModifyDefaultComponents(ModifyDefaultComponentsEvent event) {
    event.modify(Items.DIAMOND_SWORD, builder -> builder.set(ModDataComponents.CHARGE.get(), 100));
}
```

## Creative Mode Tab（クリエイティブタブ）

```java
public static final DeferredHolder<CreativeModeTab, CreativeModeTab> EXAMPLE_TAB = CREATIVE_MODE_TABS.register("example_tab",
    () -> CreativeModeTab.builder()
        .title(Component.translatable("itemGroup.examplemod.example_tab"))
        .icon(() -> new ItemStack(EXAMPLE_ITEM.get()))
        .displayItems((params, output) -> {
            output.accept(EXAMPLE_ITEM.get());
            output.accept(EXAMPLE_BLOCK_ITEM.get());
        }).build());
```

あるいは既存タブに追加する場合：

```java
@SubscribeEvent
public static void onBuildCreativeModeTabContents(BuildCreativeModeTabContentsEvent event) {
    if (event.getTabKey() == CreativeModeTabs.BUILDING_BLOCKS) {
        event.accept(EXAMPLE_BLOCK_ITEM);
    }
}
```

## Menu（ContainerMenu）とScreen

### MenuTypeの登録

```java
public static final DeferredHolder<MenuType<?>, MenuType<ExampleMenu>> EXAMPLE_MENU =
    MENU_TYPES.register("example_menu",
        () -> IMenuTypeExtension.create((windowId, inv, data) -> new ExampleMenu(windowId, inv, data.readBlockPos())));
```

### Menuクラス

```java
public class ExampleMenu extends AbstractContainerMenu {
    protected ExampleMenu(int id, Inventory inv, BlockPos pos) {
        super(ModMenuTypes.EXAMPLE_MENU.get(), id);
        // addSlot(...) でスロットを配置
    }
    // 必須Override: quickMoveStack, stillValid
}
```

`stillValid` では `ContainerLevelAccess` を使うのが推奨されます：

```java
public static ExampleMenu create(int windowId, Inventory inv, BlockPos pos) {
    return new ExampleMenu(windowId, inv, ContainerLevelAccess.create(inv.player.level(), pos));
}

@Override
public boolean stillValid(Player player) {
    return ContainerLevelAccess.create(player.level(), this.pos).evaluate((level, pos) ->
        level.getBlockState(pos).is(ModBlocks.MY_BLOCK.get()) && player.distanceToSqr(pos.getX() + 0.5, pos.getY() + 0.5, pos.getZ() + 0.5) <= 64.0, true);
}
```

### Capabilityベースのスロット

```java
public void addSlots(IItemHandler handler) {
    for (int i = 0; i < handler.getSlots(); i++) {
        addSlot(new SlotItemHandler(handler, i, x, y));
    }
}
```

### データスロット（同期用）

NeoForge 1.21.x では ContainerData のスロットは内部でintとして扱われるようパッチが当たっていますが、依然として2スロットに分けることも可能です。

```java
public void addDataSlots(IntContainerData data) {
    addDataSlot(new DataSlot() {
        @Override public int get() { return data.get(0); }
        @Override public void set(int value) { data.set(0, value); }
    });
}
```

### GUIを開く

```java
player.openMenu(new SimpleMenuProvider(
    (windowId, playerInventory, playerEntity) -> new ExampleMenu(windowId, playerInventory, worldPosition),
    Component.translatable("block.examplemod.example_block")
), buf -> buf.writeBlockPos(worldPosition));
```

### Screen（クライアント専用）

```java
public class ExampleScreen extends AbstractContainerScreen<ExampleMenu> {
    public ExampleScreen(ExampleMenu menu, Inventory inv, Component title) {
        super(menu, inv, title);
    }
    @Override
    protected void renderBg(GuiGraphics guiGraphics, float partialTick, int mouseX, int mouseY) {
        // 背景描画
    }
}
```

登録は `FMLClientSetupEvent` で：

```java
@SubscribeEvent
public static void onClientSetup(FMLClientSetupEvent event) {
    event.enqueueWork(() -> {
        MenuScreens.register(ModMenuTypes.EXAMPLE_MENU.get(), ExampleScreen::new);
    });
}
```

### BlockEntityRenderer（動的描画）

```java
@SubscribeEvent
public static void onRegisterRenderers(EntityRenderersEvent.RegisterRenderers event) {
    event.registerBlockEntityRenderer(ModBlockEntities.EXAMPLE_BE.get(), ExampleRenderer::new);
}
```

レンダリング内では `PoseStack` の `pushPose()` / `popPose()` を必ず対で呼ぶ。

## RenderType（描画タイプ）

1.21.1 NeoForge では RenderType の指定は BlockState JSON / Model JSON で行うか、BlockBehaviour.Properties で制御します。

```java
// BlockBehaviour.Properties で透過・カットアウトを指定
public static final DeferredBlock<Block> GLASS_BLOCK = BLOCKS.register("glass_block",
    () -> new Block(BlockBehaviour.Properties.of()
        .noOcclusion()
        .isViewBlocking((state, level, pos) -> false)));
```
