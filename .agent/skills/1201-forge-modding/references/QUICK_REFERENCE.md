# よく使うクラス・メソッド早見表

## レジストリ

| 目的 | クラス/メソッド |
|---|---|
| Block登録 | `DeferredRegister.create(ForgeRegistries.BLOCKS, MODID)` |
| Item登録 | `DeferredRegister.create(ForgeRegistries.ITEMS, MODID)` |
| BlockEntity登録 | `DeferredRegister.create(ForgeRegistries.BLOCK_ENTITY_TYPES, MODID)` |
| Entity登録 | `DeferredRegister.create(ForgeRegistries.ENTITY_TYPES, MODID)` |
| Menu登録 | `DeferredRegister.create(ForgeRegistries.MENU_TYPES, MODID)` |
| RegistryObject取得 | `BLOCKS.register("name", Supplier)` → `.get()` |
| リソース位置 | `new ResourceLocation(MODID, "path")` |

## イベント

| 目的 | イベントクラス | バス |
|---|---|---|
| 共通セットアップ | `FMLCommonSetupEvent` | MOD |
| クライアントセットアップ | `FMLClientSetupEvent` | MOD (CLIENT) |
| アイテム登録 | `RegisterEvent` (または DeferredRegister) | MOD |
| レシピ | `GatherDataEvent` | MOD |
| コマンド登録 | `RegisterCommandsEvent` | GAME |
| ブロック破壊 | `BlockEvent.BreakEvent` | GAME |
| プレイヤーログイン | `PlayerEvent.PlayerLoggedInEvent` | GAME |
| ティック | `TickEvent.ServerTickEvent` | GAME |
| エンティティ属性 | `EntityAttributeCreationEvent` | MOD |
| レンダラー登録 | `EntityRenderersEvent.RegisterRenderers` | MOD (CLIENT) |

## Block/Item

| 目的 | クラス/メソッド |
|---|---|
| Blockプロパティ | `BlockBehaviour.Properties.of()` |
| BlockStateプロパティ | `BlockStateProperties.FACING` など |
| VoxelShape | `Shapes.box(minX, minY, minZ, maxX, maxY, maxZ)` |
| BlockItem登録 | `new BlockItem(block, new Item.Properties())` |
| Item能力 | `new Item.Properties().food(...)` / `.durability(...)` |
| CreativeTab | `CreativeModeTab.builder()` |
| CreativeTab追加 | `BuildCreativeModeTabContentsEvent` |

## BlockEntity

| 目的 | クラス/メソッド |
|---|---|
| NBT保存 | `saveAdditional(CompoundTag, HolderLookup.Provider)` |
| NBT読み込み | `loadAdditional(CompoundTag, HolderLookup.Provider)` |
| Dirtyマーク | `setChanged()` |
| クライアント同期 | `level.sendBlockUpdated(pos, oldState, newState, flags)` |
| 同期パケット | `ClientboundBlockEntityDataPacket.create(this)` |
| Capability | `ForgeCapabilities.ITEM_HANDLER` |
| LazyOptional | `LazyOptional.of(() -> handler)` |

## Menu

| 目的 | クラス/メソッド |
|---|---|
| MenuType登録 | `IForgeMenuType.create(...)` |
| Menuクラス | `extends AbstractContainerMenu` |
| Screenクラス | `extends AbstractContainerScreen<T>` |
| Screen登録 | `MenuScreens.register(...)` in `FMLClientSetupEvent` |
| GUIを開く | `NetworkHooks.openScreen(...)` |
| Capabilityスロット | `SlotItemHandler(handler, slotIndex, x, y)` |

## Networking

| 目的 | クラス/メソッド |
|---|---|
| Channel作成 | `NetworkRegistry.newSimpleChannel(...)` |
| メッセージ登録 | `INSTANCE.messageBuilder(...).encoder(...).decoder(...).consumerMainThread(...).add()` |
| 送信(S→C) | `INSTANCE.send(PacketDistributor.PLAYER.with(() -> player), packet)` |
| 送信(C→S) | `INSTANCE.sendToServer(packet)` |
| メインスレッド戻し | `ctx.enqueueWork(() -> { ... })` |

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

## Capability

| 目的 | クラス |
|---|---|
| アイテム | `IItemHandler` / `ItemStackHandler` |
| 液体 | `IFluidHandler` |
| エネルギー | `IEnergyStorage` |
| 登録イベント | `AttachCapabilitiesEvent` |
| 無効化 | `invalidateCaps()` / `LazyOptional.invalidate()` |
