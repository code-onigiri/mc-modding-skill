# よく使うクラス・メソッド早見表

## レジストリ

| 目的 | クラス/メソッド |
|---|---|
| Block登録 | `DeferredRegister.Blocks.createBlocks(MODID)` |
| Item登録 | `DeferredRegister.Items.createItems(MODID)` |
| BlockEntity登録 | `DeferredRegister.create(BuiltInRegistries.BLOCK_ENTITY_TYPE, MODID)` |
| Entity登録 | `DeferredRegister.create(BuiltInRegistries.ENTITY_TYPE, MODID)` |
| Menu登録 | `DeferredRegister.create(BuiltInRegistries.MENU, MODID)` |
| DataComponent登録 | `DeferredRegister.createDataComponents(MODID)` |
| DeferredHolder | `DeferredRegister#register(...)` → `DeferredHolder<R,T>` |
| Supplier | `DeferredRegister#register(...)` → `Supplier<T>` |
| リソース位置 | `ResourceLocation.fromNamespaceAndPath(MODID, "path")` |

## イベント

| 目的 | イベントクラス | バス |
|---|---|---|
| 共通セットアップ | `FMLCommonSetupEvent` | MOD |
| クライアントセットアップ | `FMLClientSetupEvent` | MOD (CLIENT) |
| ゲームイベント | `PlayerEvent`, `BlockEvent`, `TickEvent` など | GAME |
| レシピ | `GatherDataEvent` | MOD |
| コマンド登録 | `RegisterCommandsEvent` | GAME |
| エンティティ属性 | `EntityAttributeCreationEvent` | MOD |
| レンダラー登録 | `EntityRenderersEvent.RegisterRenderers` | MOD (CLIENT) |
| Capability登録 | `RegisterCapabilitiesEvent` | MOD |
| Payload登録 | `RegisterPayloadHandlersEvent` | MOD |

## Block/Item

| 目的 | クラス/メソッド |
|---|---|
| Blockプロパティ | `BlockBehaviour.Properties.of()` |
| BlockStateプロパティ | `BlockStateProperties.FACING` など |
| VoxelShape | `Shapes.box(minX, minY, minZ, maxX, maxY, maxZ)` |
| BlockItem簡易登録 | `ITEMS.registerSimpleBlockItem("name", BLOCK)` |
| Item能力 | `new Item.Properties().food(...)` / `.durability(...)` |
| CreativeTab | `CreativeModeTab.builder()` |
| CreativeTab追加 | `BuildCreativeModeTabContentsEvent` |
| DataComponent | `DeferredRegister.createDataComponents(MODID)` |

## BlockEntity

| 目的 | クラス/メソッド |
|---|---|
| NBT保存 | `saveAdditional(CompoundTag, HolderLookup.Provider)` |
| NBT読み込み | `loadAdditional(CompoundTag, HolderLookup.Provider)` |
| Dirtyマーク | `setChanged()` |
| クライアント同期 | `level.sendBlockUpdated(pos, oldState, newState, flags)` |
| 同期パケット | `ClientboundBlockEntityDataPacket.create(this)` |
| Capability取得 | `level.getCapability(Capabilities.ItemHandler.BLOCK, pos, direction)` |
| Capabilityキャッシュ | `BlockCapabilityCache.create(...)` |

## Menu

| 目的 | クラス/メソッド |
|---|---|
| MenuType登録 | `IMenuTypeExtension.create(MyMenu::new)` |
| Menuクラス | `extends AbstractContainerMenu` |
| Screenクラス | `extends AbstractContainerScreen<T>` |
| Screen登録 | `MenuScreens.register(...)` in `FMLClientSetupEvent` |
| GUIを開く | `player.openMenu(new SimpleMenuProvider(...))` |
| Capabilityスロット | `SlotItemHandler(handler, slotIndex, x, y)` |
| stillValid | `ContainerLevelAccess.create(level, pos)` |

## Networking（Payload System）

| 目的 | クラス/メソッド |
|---|---|
| Payloadクラス | `record MyData(...) implements CustomPacketPayload` |
| StreamCodec | `StreamCodec.composite(...)` |
| 登録 | `registrar.playBidirectional(...)` / `playToClient(...)` / `playToServer(...)` |
| 送信(S→C) | `PacketDistributor.sendToPlayer(player, data)` |
| 送信(C→S) | `PacketDistributor.sendToServer(data)` |
| 受信 | `(MyData data, IPayloadContext ctx) -> { ... }` |
| スレッド確認 | `ctx.flow().isClientbound()` / `ctx.player()` |

## DataGen

| 目的 | Providerクラス |
|---|---|
| レシピ | `RecipeProvider` |
| ルートテーブル | `LootTableProvider` + `BlockLootSubProvider` |
| BlockState | `BlockStateProvider` |
| ItemModel | `ItemModelProvider` |
| BlockTag | `BlockTagsProvider` |
| ItemTag | `ItemTagsProvider` |
| Language | `LanguageProvider` |
| Datapack Registry | `DatapackBuiltinEntriesProvider` + `RegistrySetBuilder` |

## Capability（NeoForge 1.21.1）

| 目的 | クラス |
|---|---|
| アイテム | `Capabilities.ItemHandler.BLOCK` / `.ENTITY` / `.ITEM` |
| 液体 | `Capabilities.FluidHandler.BLOCK` / `.ENTITY` / `.ITEM` |
| エネルギー | `Capabilities.EnergyStorage.BLOCK` / `.ENTITY` / `.ITEM` |
| 登録 | `RegisterCapabilitiesEvent#registerBlockEntity(...)` |
| 無効化 | `level.invalidateCapabilities(pos)` |

## Data Attachment

| 目的 | クラス/メソッド |
|---|---|
| タイプ登録 | `DeferredRegister.create(NeoForgeRegistries.ATTACHMENT_TYPES, MODID)` |
| 取得 | `holder.getData(TYPE)` |
| 設定 | `holder.setData(TYPE, value)` |
| 確認 | `holder.hasData(TYPE)` |
| 削除 | `holder.removeData(TYPE)` |
