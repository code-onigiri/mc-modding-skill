# Block・Item・BlockEntity・Menuの実装

## Block

### 基本登録

```java
public static final RegistryObject<Block> EXAMPLE_BLOCK = BLOCKS.register("example_block",
    () -> new Block(BlockBehaviour.Properties.of()
        .mapColor(MapColor.STONE)
        .instrument(NoteBlockInstrument.BASEDRUM)
        .strength(1.5f, 6.0f)
        .requiresCorrectToolForDrops()
        .sound(SoundType.STONE)
    ));
```

### BlockItem（ブロックをインベントリに出す）

Blockだけを登録しても、プレイヤーはそのブロックを手に持てない。必ず `BlockItem` を `ITEMS` DeferredRegisterに登録する。

```java
public static final RegistryObject<BlockItem> EXAMPLE_BLOCK_ITEM = ITEMS.register("example_block",
    () -> new BlockItem(EXAMPLE_BLOCK.get(), new Item.Properties()));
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
public static final RegistryObject<BlockEntityType<ExampleBlockEntity>> EXAMPLE_BLOCK_ENTITY =
    BLOCK_ENTITY_TYPES.register("example_block_entity",
        () -> BlockEntityType.Builder.of(ExampleBlockEntity::new, EXAMPLE_BLOCK.get()).build(null));
```

BlockEntityを持つBlockクラスでは `newBlockEntity` をOverrideする：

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

BlockEntityのデータをクライアントに送るには、以下の3つを実装する：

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

そして、データ変更時に必ず以下を呼ぶ：

```java
setChanged(); // 保存対象をdirtyにする（必須）
if (level != null) {
    level.sendBlockUpdated(worldPosition, getBlockState(), getBlockState(), Block.UPDATE_ALL);
}
```

## Item

### 基本

```java
public static final RegistryObject<Item> EXAMPLE_ITEM = ITEMS.register("example_item",
    () -> new Item(new Item.Properties().durability(100)));
```

### Item能力の追加

```java
public static final RegistryObject<Item> EXAMPLE_FOOD = ITEMS.register("example_food",
    () -> new Item(new Item.Properties().food(new FoodProperties.Builder()
        .nutrition(4)
        .saturationModifier(0.3f)
        .build())));
```

### 独自Itemクラス

```java
public class CustomSwordItem extends SwordItem {
    public CustomSwordItem() {
        super(Tiers.IRON, new Item.Properties().attributes(SwordItem.createAttributes(Tiers.IRON, 3, -2.4f)));
    }
}
```

## Creative Mode Tab（クリエイティブタブ）

```java
public static final RegistryObject<CreativeModeTab> EXAMPLE_TAB = CREATIVE_MODE_TABS.register("example_tab",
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

### サーバー側：MenuTypeの登録

```java
public static final RegistryObject<MenuType<ExampleMenu>> EXAMPLE_MENU =
    MENU_TYPES.register("example_menu",
        () -> IForgeMenuType.create((windowId, inv, data) -> new ExampleMenu(windowId, inv, data.readBlockPos())));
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

Capabilityベースのスロット（ItemStackHandlerを使う場合）：

```java
public void addSlots(IItemHandler handler) {
    for (int i = 0; i < handler.getSlots(); i++) {
        addSlot(new SlotItemHandler(handler, i, x, y));
    }
}
```

### データスロット（同期用）

```java
public void addDataSlots(IntContainerData data) {
    addDataSlot(new DataSlot() {
        @Override public int get() { return data.get(0); }
        @Override public void set(int value) { data.set(0, value); }
    });
}
```

**注意**: ContainerDataの各スロットは16bit（0-65535）のみ格納可能。32bit整数（エネルギー量など）は上位/下位に分割して2スロット使う。

### GUIを開く

```java
NetworkHooks.openScreen(player, new SimpleMenuProvider(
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

Screenの登録は `FMLClientSetupEvent` で：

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

1.20.1 Forgeでは半透明ブロックなどのRenderType指定に `ItemBlockRenderTypes` を使うことがある：

```java
@SubscribeEvent
public static void onClientSetup(FMLClientSetupEvent event) {
    event.enqueueWork(() -> {
        ItemBlockRenderTypes.setRenderLayer(ModBlocks.MY_GLASS_BLOCK.get(), RenderType.cutout());
    });
}
```

ただし現代ではBlockState/ModelのJSON定義でRenderTypeを指定する方が推奨される（DataGenで `renderType` を設定する）。
