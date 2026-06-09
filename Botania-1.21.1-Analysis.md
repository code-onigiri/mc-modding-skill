# Botania 1.21.1 NeoForge — Advanced Implementation Analysis

## Architecture Overview

Botania uses a **3-module multi-loader architecture**:
- **Xplat** (`Xplat/src/`) — Shared code compiled into both loader artifacts via source substitution. Contains all game logic, block entities, items, data components, networking packet definitions, and the API.
- **NeoForge** (`NeoForge/src/`) — NeoForge-specific: events, capability registrations, networking wiring, Mixins, client models, and the `ForgeXplatImpl` bridge.
- **Fabric** (`Fabric/src/`) — Mirror of NeoForge for Fabric loader.

Xplat code is **source-pasted** into each loader's `src/` at build time. Xplat has its own `build.gradle` for publishing a Mojmap artifact to Maven for addon authors, but this JAR never appears at runtime.

The core abstraction layer is the `XplatAbstractions` interface (ServiceLoader-discovered), with `ForgeXplatImpl` providing all NeoForge-specific implementations. A secondary `ClientXplatAbstractions` handles client-only splits.

---

## 1. Mana System — Complete Data Component Migration

### The ManaItem API as a Capability

`ManaItem` is a **capability interface** (`ItemApiNoContext<ManaItem>`), not an abstract class:

```java
// ManaItem.java
public interface ManaItem {
    ResourceLocation ID = botaniaRL("mana_item");
    ItemApiNoContext<ManaItem> LOOKUP = new ItemApiNoContext<>(ID, ManaItem.class);
    int getMana();
    int getMaxMana();
    void addMana(int mana);
    boolean canReceiveManaFromPool(BlockEntity pool);
    boolean acceptDispatchedManaFromItem(ItemStack otherStack);
    // ... more transfer permission methods
}
```

### DefaultManaItemImpl — Zero-NBT, Pure Data Components

The default implementation is a **record** that wraps an `ItemStack` and delegates entirely to Data Components:

```java
// DefaultManaItemImpl.java
public record DefaultManaItemImpl(ItemStack stack) implements ManaItem {
    @Override
    public int getMana() {
        if (stack.has(BotaniaDataComponents.CREATIVE_MANA)) return getMaxMana();
        return stack.getOrDefault(BotaniaDataComponents.MANA, 0);
    }

    @Override
    public boolean canReceiveManaFromPool(BlockEntity pool) {
        return stack.has(BotaniaDataComponents.CAN_RECEIVE_MANA_FROM_POOL);
    }

    @Override
    public void addMana(int mana) {
        if (stack.has(BotaniaDataComponents.CREATIVE_MANA)) return;
        DataComponentHelper.setIntNonZero(stack, BotaniaDataComponents.MANA,
            Math.min(getMana() + mana, getMaxMana()));
        // Also updates MANA_BACKLOG for mana mirror tracking
    }
}
```

**Key design decisions:**
- **Transfer permissions are independent Data Components**, not boolean fields on the item class. This means *any item with the right components could theoretically be a mana item* (a 1.21-notes.md goal).
- `CAN_ACCEPT_MANA_FROM_ITEMS`, `CAN_RECEIVE_MANA_FROM_POOL`, `CAN_PROVIDE_MANA_TO_ITEMS`, `CAN_DRAIN_MANA_TO_POOL`, `CREATIVE_MANA` — all `Unit` components.
- `MANA_BACKLOG` tracks accumulated mana delta for mana mirror synchronization.
- Mana items are registered per-Item in a `Map<Item, Function<ItemStack, ManaItem>>` — only 5 items by default (mana tablet, mana ring, greater mana ring, mana mirror, terra shatterer).

### Block Entity Mana — Still NBT-Based

Block-level mana storage (ManaPoolBlockEntity, ManaSpreaderBlockEntity, flowers) still uses `int mana` fields serialized to NBT in `saveAdditional`/`loadAdditional`. The 1.21-notes.md acknowledges this should eventually move to Data Components for BEs too.

### ManaItemHandler — ServiceLoader Orchestrator

`ManaItemHandler` is a ServiceLoader interface (`ServiceUtil.findService()`) that orchestrates mana transfer between items, pools, and sparks. It dispatches mana from generating items to consuming items, handles pool charging/draining, and fires `ManaItemEvent`/`ManaDiscountEvent`/`ManaProficiencyEvent` for addon integration.

---

## 2. Data Components — The Heart of Item State

### Registration Pattern

`BotaniaDataComponents` defines **~80+ DataComponentType fields** with a strict internal API:

```java
// BotaniaDataComponents.java
public class BotaniaDataComponents {
    private static final Map<String, DataComponentType<?>> ALL = new HashMap<>();

    // Persistent boolean flag
    public static final DataComponentType<Unit> ACTIVE = makeUnit(LibComponentNames.ACTIVE);
    // Transient flag (not persisted, network-only)
    public static final DataComponentType<Unit> ACTIVE_TRANSIENT = makeTransientUnit(...);

    // Complex typed component
    public static final DataComponentType<Integer> MANA = make(LibComponentNames.MANA,
        builder -> builder.persistent(ExtraCodecs.POSITIVE_INT)
            .networkSynchronized(ByteBufCodecs.VAR_INT));

    protected static <T> DataComponentType<T> make(String name, UnaryOperator<...> builder) {
        // Validates snake_case naming
        if (!name.matches("[a-z]+(?:_[a-z0-9]+)*")) throw new IllegalArgumentException(...);
        DataComponentType<T> type = builder.apply(DataComponentType.builder()).build();
        ALL.put(name, type);
        return type;
    }

    protected static DataComponentType<Unit> makeUnit(String name) {
        return make(name, b -> b.persistent(Unit.CODEC)
            .networkSynchronized(StreamCodec.unit(Unit.INSTANCE)));
    }

    protected static DataComponentType<Unit> makeTransientUnit(String name) {
        return make(name, b -> b.networkSynchronized(StreamCodec.unit(Unit.INSTANCE)));
    }

    public static void registerComponents(BiConsumer<DataComponentType<?>, ResourceLocation> consumer) {
        for (var entry : ALL.entrySet()) {
            consumer.accept(entry.getValue(), botaniaRL(entry.getKey()));
        }
    }
}
```

**Key patterns:**
- **Name validation**: Enforces `snake_case` at registration time — catches typos early.
- **Unit components**: Both persistent (`makeUnit`) and transient (`makeTransientUnit`) flavors for boolean flags.
- **`cacheEncoding()`**: Used on complex persistent components (lists, maps, custom records) to avoid re-encoding.
- **Size-limited codecs**: `sizeLimitedListOf(N)`, `ExtraCodecs.nonEmptyList(...)` prevent oversized payloads.

### Component Categories

| Category | Examples | Purpose |
|---|---|---|
| **General flags** | `ACTIVE`, `ACTIVE_TRANSIENT`, `PHANTOM_INKED`, `RESOLUTE_IVY` | Toggle states, cosmetic markers |
| **Mana properties** | `MANA`, `MAX_MANA`, `MANA_BACKLOG`, `CAN_ACCEPT_MANA_FROM_ITEMS`, `CAN_RECEIVE_MANA_FROM_POOL`, `CAN_PROVIDE_MANA_TO_ITEMS`, `CAN_DRAIN_MANA_TO_POOL`, `CREATIVE_MANA` | Mana storage & transfer permissions |
| **Wand properties** | `WAND_COLOR1`, `WAND_COLOR2`, `WAND_BIND_MODE`, `BINDING_POS`, `BINDING_SIDE` | Wand of the Forest state |
| **Lens properties** | `LENS_TINT`, `LENS_RAINBOW_TINT`, `ATTACHED_LENS` | Composite/tinted lenses |
| **Brew data** | `BREW`, `MAX_USES`, `REMAINING_USES`, `RANDOM_SEED` | Vials, flasks, incense |
| **Crafting halo** | `HALO_ROTATION_BASE`, `LAST_RECIPE_ID`, `STORED_RECIPES` | Assembly/Manufactory Halo |
| **Laputa Shard** | `SHARD_LEVEL`, `SHARD_POINTY`, `SHARD_HEIGHT_SCALE`, `LAPUTA_STATE` | Island creation shard |
| **Mana Blaster** | `CLIP`, `CLIP_POS`, `ATTACHED_LENSES`, `COOLDOWN` | Lens clip system |
| **Block entity data** | `DECAY_TICKS`, `STREAK_LENGTH`, `LAST_FOODS`, `LAST_FLOWERS`, `NEXT_COLOR`, `COLOR_SEQUENCE` | Gourmaryllis/Rafflowsia/Spectrolus state |
| **Misc** | `SOULBOUND`, `ANCIENT_WILLS`, `COSMETIC_OVERRIDE`, `BOUND_POSITIONS` | Relics, wills, bauble cosmetics |

### NeoForge-Specific Components

`BotaniaNeoforgeDataComponents` extends `BotaniaDataComponents` to add `BOWL_FLUID` — a `SimpleFluidContent` component for the water bowl, using NeoForge's fluid API codec:

```java
public class BotaniaNeoforgeDataComponents extends BotaniaDataComponents {
    public static final DataComponentType<SimpleFluidContent> BOWL_FLUID = make("bowl_fluid",
        builder -> builder.persistent(SimpleFluidContent.CODEC)
            .networkSynchronized(SimpleFluidContent.STREAM_CODEC));
}
```

### DataComponentHelper

A utility class for safe Data Component manipulation:
- `setIntNonZero()` — Removes the component if the value is 0 (keeping component footprint minimal).
- `setIfNonDefault()` — Generic version for any type with an equality check.
- `trySetIfNonDefault()` — Returns boolean indicating whether a change was made.
- `fireProof()` — Copies vanilla `DataComponents.FIRE_RESISTANT` pattern for Botania items.

---

## 3. Data Attachments — Wrapping NeoForge AttachmentType

### The Abstraction Layer

Botania wraps NeoForge `AttachmentType` with its own `DataIdBase<T>` abstraction:

```java
// DataIdBase.java
@ApiStatus.NonExtendable
public abstract class DataIdBase<T> {
    private final ResourceLocation id;
    private final Codec<T> codec;

    public boolean existsFor(Entity entity) {
        return getFor(entity) != null;
    }

    @Nullable
    public T getFor(Entity entity) {
        return BotaniaAPI.instance().getEntityData(this, entity);
    }

    public void removeFrom(Entity entity) {
        BotaniaAPI.instance().removeEntityData(this, entity);
    }
}
```

### NeoForge Bridge: ForgeInternalEntityCapabilities

```java
// ForgeInternalEntityCapabilities.java
public final class ForgeInternalEntityCapabilities {
    private static final DeferredRegister<AttachmentType<?>> ATTACHMENT_TYPES =
        DeferredRegister.create(NeoForgeRegistries.Keys.ATTACHMENT_TYPES, BotaniaAPI.MODID);
    private static final Map<DataIdBase<?>, Supplier<? extends AttachmentType<?>>> FOR_ENTITIES =
        new Reference2ObjectOpenHashMap<>();

    public static <T> void register(DataIdBase<T> id) {
        AttachmentType.Builder<T> builder = AttachmentType.builder((Supplier<T>) () -> {
            throw new UnsupportedOperationException(
                "This data attachments must not be created implicitly. Use hasData(), " +
                "getExistingData(), or getExistingDataOrNull() instead of getData() for it.");
        }).serialize(id.getCodec());
        Supplier<AttachmentType<T>> deferredHolder =
            ATTACHMENT_TYPES.register(id.getId().getPath(), builder::build);
        FOR_ENTITIES.put(id, deferredHolder);
    }
}
```

**Critical trick**: The `AttachmentType.Builder` supplier **throws** `UnsupportedOperationException`. This forces all code to use `hasData()`/`getExistingDataOrNull()` instead of `getData()` — preventing accidental creation of default attachment instances. This is a deliberate guard against the NeoForge API's implicit creation behavior.

### Two Attachment Types

Botania distinguishes two patterns:
1. **Data holders** — Carry actual data (e.g., `ItemLifetime.HOLDER`, `GaiaFightParticipant.HOLDER`, `LooniumDrop.HOLDER`). These use proper Codec serialization.
2. **Marker data** — Binary state flags (e.g., `SlimeChunkSpawned.MARKER`, `SlowDespawn.MARKER`, `UnethicalTnt.MARKER`). These are used purely for `existsFor()` checks.

Both are registered through `BotaniaDataAttachments.registerDataAttachments()`:

```java
public static void registerDataAttachments(Consumer<DataIdBase<?>> consumer) {
    consumer.accept(GaiaFightParticipant.HOLDER);
    consumer.accept(ItemLifetime.HOLDER);
    consumer.accept(ItemSource.HOLDER);
    // ... marker data
    consumer.accept(SlimeChunkSpawned.MARKER);
    consumer.accept(SlowDespawn.MARKER);
}
```

### UnethicalTnt — Entity Tracking via Construction Event

NeoForge's `EntityEvent.EntityConstructing` event is used to track PrimedTnt entities as they're created — impossible to do via Mixin on Fabric side:

```java
public static void trackTntSpawning(EntityEvent.EntityConstructing e) {
    if (e.getEntity() instanceof PrimedTnt tnt) {
        UnethicalTnt.addTrackedTntEntity(tnt);
    }
}
```

---

## 4. Functional Flowers & BlockEntities

### All Flowers ARE BlockEntities

**Botania does NOT avoid BlockEntities for functional flowers.** Every flower (both generating and functional) has a dedicated `BlockEntityType`. The class hierarchy:

```
BlockEntity
└── SpecialFlowerBlockEntity (abstract)
    └── BindableSpecialFlowerBlockEntity<T> (abstract, binds to T via Wand of the Forest)
        ├── GeneratingFlowerBlockEntity extends BindableSpecialFlowerBlockEntity<ManaCollector>
        │   └── EndoflameBlockEntity, ThermalilyBlockEntity, GourmaryllisBlockEntity, ...
        └── FunctionalFlowerBlockEntity extends BindableSpecialFlowerBlockEntity<ManaPool>
            └── AgricarnationBlockEntity, HopperhockBlockEntity, OrechidBlockEntity, ...
```

`BindableSpecialFlowerBlockEntity<T>` manages:
- Finding the bound target via capability lookup in the chunk
- Position tracking for bindings
- HUD rendering with the Wand of the Forest

### How BlockState Properties Reduce BE Data

The 1.21-notes.md documents **moving BE data into BlockState properties** where possible:

| Block | Property Moved to BlockState |
|---|---|
| Mana Pool | `MANA_FLOW` direction |
| Mana Spreader | `POWERED` state |
| Open Crate | `POWERED` state |
| Spreader Turntable | Rotation direction/speed, `POWERED` |
| Corporea Crystal Cube | `LOCKED`, `HIDE_COUNT` |
| Corporea Retainer | Remaining count |
| Animated Torch | Target direction |
| Incense Plate | `LIT` state |
| Livingwood Avatar | `POWERED` state |
| Various flowers | `POWERED` (redstone-sensitive) |

This means **observers can detect these state changes** without needing BlockEntity syncing, and the BEs carry less persistent data.

### Non-BE Capability Providers

Blocks that don't need persistent state implement capabilities **directly on the Block** via `RegisterCapabilitiesEvent`:

```java
// ForgeCommonInitializer.java
// ManaVoid — no BlockEntity, just a state-based ManaReceiver
e.registerBlock(manaReceiverBlockCap,
    (level, pos, state, blockEntity, context) -> new ManaVoidBlock.ManaReceiverImpl(level, pos, state),
    BotaniaBlocks.manaVoid);

// Drums — no BlockEntity, ManaTrigger provided by block instance
e.registerBlock(manaTriggerBlockCap,
    (level, pos, state, blockEntity, context) -> new DrumBlock.ManaTriggerImpl(level, pos, state),
    BotaniaBlocks.canopyDrum, BotaniaBlocks.wildDrum, BotaniaBlocks.gatheringDrum);

// Force Relay — Wandable/WandBindable without BE
e.registerBlock(wandableBlockCap, ForceRelayBlock::createWandable, BotaniaBlocks.pistonRelay);
```

The `DrumBlock.ManaTriggerImpl` pattern is elegant — it captures `(Level, BlockPos, BlockState)` and delegates to the block's abstract `activate()` method, parameterized by drum subclass (CanopyDrum, WildDrum, GatheringDrum).

### Floating Flowers — Island Types as a Registry

Floating flower island types were converted from an enum to a **proper datapack registry** (`BotaniaRegistries.ISLAND_TYPES`):

```java
// IslandType.java — a record, not an enum
public record IslandType(ItemLike item, int modulatedDelay, SoundEvent changeSound) {
    public static ResourceLocation DEFAULT_ID = BotaniaAPI.botaniaRL("grass");
}
```

The `FloatingFlowerBlockEntity` stores the `IslandType` reference and provides it as render data. Island types include grass, podzol, mycelium, coarse dirt, and enchanted soil variants.

### Block Set Flattening

All variant enums for blocks were converted to subclasses or separate block types:
- Mana pool variants (default, diluted, creative, fabulous) → **separate subclasses**, not enum-switched
- Mana spreader variants → **preset records** with behavior flags
- Platform block types → **separate subclasses**
- Grass types → **subclasses of `SpreadingSnowyDirtBlock`**
- Luminizer types → **subclasses**
- Horn/drum variants → **subclasses**

This eliminates massive `switch` statements and makes each variant independently taggable.

---

## 5. Networking — Payload System Migration

### Packet Architecture

Each packet is a **Java record** implementing `CustomPacketPayload` with a nested `Handler` class:

```java
// ArenaIndicatorEffectPacket.java
public record ArenaIndicatorEffectPacket(BlockPos pos) implements CustomPacketPayload {
    public static final Type<ArenaIndicatorEffectPacket> ID = new Type<>(botaniaRL("gai"));
    public static final StreamCodec<ByteBuf, ArenaIndicatorEffectPacket> STREAM_CODEC =
        BlockPos.STREAM_CODEC.map(ArenaIndicatorEffectPacket::new, ArenaIndicatorEffectPacket::pos);

    @Override
    public Type<ArenaIndicatorEffectPacket> type() { return ID; }

    public static class Handler {
        public static void handle(ArenaIndicatorEffectPacket packet, Player localPlayer) {
            // Client-side effect logic
        }
    }
}
```

**Conventions:**
- Short 3-letter packet IDs (e.g., `gai` = Gaia Arena Indicator, `sni` = Spark Net Indicator)
- `STREAM_CODEC` uses `StreamCodec.composite()` for multi-field packets, `.map()` for single-field
- Handler is always a static inner class with a static `handle` method
- Handler method signature: `(PacketType packet, Player player)` for client-bound, `(PacketType packet, ServerPlayer player)` for server-bound

### NeoForge Wire-Up

```java
// ForgePacketHandler.java
public static void registerPayloadHandlers(final RegisterPayloadHandlersEvent event) {
    PayloadRegistrar registrar = event.registrar("1");

    // Server-bound
    registrar.playToServer(DodgePacket.ID, DodgePacket.STREAM_CODEC,
        makeServerBoundHandler(DodgePacket::handle));

    // Client-bound
    registrar.playToClient(ArenaIndicatorEffectPacket.ID, ArenaIndicatorEffectPacket.STREAM_CODEC,
        makeClientBoundHandler(() -> ArenaIndicatorEffectPacket.Handler::handle));
}

private static <T extends CustomPacketPayload> IPayloadHandler<T>
makeServerBoundHandler(BiConsumer<T, ServerPlayer> handler) {
    return (m, ctx) -> handler.accept(m, (ServerPlayer) ctx.player());
}
```

The `makeClientBoundHandler` uses a `Supplier<BiConsumer<T, Player>>` to support the "safe client class" pattern where the Handler class may only exist on the client.

### Packet Distribution

`ForgeXplatImpl` provides the three send methods via `PacketDistributor`:

```java
@Override
public void sendToPlayer(@Nullable Player player, CustomPacketPayload packet) {
    if (player instanceof ServerPlayer serverPlayer && !player.level().isClientSide()) {
        PacketDistributor.sendToPlayer(serverPlayer, packet);
    }
}

@Override
public void sendToNear(Level level, BlockPos pos, CustomPacketPayload packet) {
    if (!level.isClientSide()) {
        PacketDistributor.sendToPlayersNear((ServerLevel) level, null,
            pos.getX(), pos.getY(), pos.getZ(), 64, packet);
    }
}

@Override
public void sendToTracking(Entity e, CustomPacketPayload packet) {
    if (!e.level().isClientSide()) {
        PacketDistributor.sendToPlayersTrackingEntityAndSelf(e, packet);
    }
}
```

### CompressedPosition — Network Optimization

For `Vec3` positions in packets, `CompressedPosition` compresses 24 bytes (3 doubles) into **10 bytes** by encoding fractional parts as 5-bit fixed-point per axis packed into a `short`:

```java
public record CompressedPosition(BlockPos blockPos, short compressedFractionalPart) {
    // 5 bits per axis, packed: X in bits [0-4], Y in [5-9], Z in [10-14]
    private static final int FRAC_BITS = 5;
    private static final int FRAC_MULT = 1 << FRAC_BITS; // 32 divisions per block

    public static CompressedPosition encode(Vec3 pos) {
        int xFrac = (int) (Mth.frac(pos.x) * FRAC_MULT);
        int yFrac = (int) (Mth.frac(pos.y) * FRAC_MULT);
        int zFrac = (int) (Mth.frac(pos.z) * FRAC_MULT);
        short encoded = (short) (xFrac | yFrac << Y_OFFSET | zFrac << Z_OFFSET);
        return new CompressedPosition(BlockPos.containing(pos.x, pos.y, pos.z), encoded);
    }
}
```

This is used as `CompressedPosition.VEC3_STREAM_CODEC` — a `StreamCodec<ByteBuf, Vec3>` that the packet records can compose with.

---

## 6. NeoForge-Specific Adaptations

### Capability Bridge Architecture

Botania defines its own **API ID system** independent of the loader:

```
Botania API IDs (Xplat)          NeoForge Bridge              NeoForge API
─────────────────────────        ─────────────────            ─────────────
BlockApiNoContext<A>      →  BotaniaForgeCapabilities  →  BlockCapability<A, Void>
BlockApiWithContext<A, C>  →  BotaniaForgeCapabilities  →  BlockCapability<A, C>
EntityApiNoContext<A>      →  BotaniaForgeCapabilities  →  EntityCapability<A, Void>
EntityApiWithContext<A, C> →  BotaniaForgeCapabilities  →  EntityCapability<A, C>
ItemApiNoContext<A>        →  BotaniaForgeCapabilities  →  ItemCapability<A, Void>
ItemApiWithContext<A, C>   →  BotaniaForgeCapabilities  →  ItemCapability<A, C>
```

`BotaniaForgeCapabilities` maps API IDs to NeoForge capabilities using `IdentityHashMap` — this is intentional because the ID objects are the same singleton instances used as map keys in both lookups.

### Capability Registration in Two Steps

1. **API registration** (`BotaniaCapabilities.registerCapabilities()`): Creates the NeoForge capability objects.
2. **Provider registration** (`RegisterCapabilitiesEvent`): Attaches implementations to items/blocks/entities.

Provider registration uses pre-built maps of `Item → Function<ItemStack, T>` for item caps, and block-list-based registration for block caps:

```java
// Item cap — declare which items get which cap
private static final Supplier<Map<Item, Function<ItemStack, ManaItem>>> MANA_ITEM =
    Suppliers.memoize(() -> Map.of(
        BotaniaItems.manaMirror, DefaultManaItemImpl::new,
        BotaniaItems.manaRing, DefaultManaItemImpl::new,
        BotaniaItems.manaRingGreater, DefaultManaItemImpl::new,
        BotaniaItems.manaTablet, DefaultManaItemImpl::new,
        BotaniaItems.terraPick, DefaultManaItemImpl::new
    ));

// Block cap — declare BE types that self-implement the interface
e.registerBlockEntity(manaReceiverBlockCap, type, (blockEntity, context) -> blockEntity);
```

The `BlockEntityConstants` class provides pre-computed `ImmutableSet`s of BE types for each capability (`SELF_MANA_RECEIVER_BES`, `SELF_WAND_BINDABLE_BES`, `SELF_SPARK_ATTACHABLE_BES`, etc.).

### Custom Datapack Registries

Four custom registries via `NewRegistryEvent`:

```java
evt.create(new RegistryBuilder<>(BotaniaRegistries.BREWS)
    .defaultKey(Brew.DEFAULT_ID).sync(true));
evt.create(new RegistryBuilder<>(BotaniaRegistries.ISLAND_TYPES)
    .defaultKey(IslandType.DEFAULT_ID).sync(true));
evt.create(new RegistryBuilder<>(BotaniaRegistries.STATE_INGREDIENT_TYPE)
    .defaultKey(StateIngredientType.DEFAULT_ID).sync(true));
evt.create(new RegistryBuilder<>(BotaniaRegistries.ITEM_SOURCE));
```

- **Brews** — Datapack-registerable brew types (akin to potions), synced to client.
- **Island Types** — Floating flower island variants, synced to client.
- **State Ingredient Types** — For block-state-based recipe ingredients; registered but default-available.
- **Item Source** — For mana infusion item sources (pool, spreader, etc.).

### Client-Side Capabilities

`BotaniaClientCapabilities` registers two purely client-side capability types not present on server:

```java
public static void registerClientCapabilities(ApiIdRegistration registration) {
    registration.register(WandHUD.BLOCK_LOOKUP);   // HUD when looking at blocks
    registration.register(WandHUD.ENTITY_LOOKUP);  // HUD when looking at entities
    registration.register(MonocleHud.BLOCK_LOOKUP);  // Manaseer Monocle overlay
    registration.register(MonocleHud.ENTITY_LOOKUP); // Manaseer Monocle overlay
}
```

These are registered in `RegisterCapabilitiesEvent` only on the client bus (`@EventBusSubscriber(value = Dist.CLIENT)`).

### Event Substitution for Fabric Mixins

NeoForge uses events where Fabric uses Mixins. Notable examples:
- `FurnaceFuelBurnTimeEvent` → Sets blaze block burn time
- `BlockEvent.BlockToolModificationEvent` → Custom axe stripping
- `EntityTeleportEvent.EnderEntity` → Vinculotus enderman redirect
- `LivingIncomingDamageEvent` → Cloak of Virtue damage reduction
- `CriticalHitEvent` → Terrasteel helm crit multiplier
- `ExplosionEvent.Detonate` → Benevolent Goddess charm protection
- `ItemTossEvent` → Ring of Magnetization cooldown
- `AnvilUpdateEvent` → Spellbinding Cloth denial

### Mod Compatibility via NeoForge APIs
- **Curios**: `CurioIntegration` implements `EquipmentHandler` for bauble slots
- **JEI/EMI/REI**: Recipe viewer APIs loaded via compileOnly dependencies
- **Sodium/Embeddium**: Render compatibility helpers in `ForgeClientXplatImpl`
- **Patchouli**: Multiblock registration for Alfheim portal, Terra plate, Enchanter, Gaia arena

### ServiceLoader Pattern

Botania uses `ServiceUtil.findService()` to locate implementations at load time:

```java
// BotaniaAPI.java
BotaniaAPI INSTANCE = ServiceUtil.findService(BotaniaAPI.class, () -> new BotaniaAPI() {});

// XplatAbstractions.java
XplatAbstractions INSTANCE = ServiceUtil.findService(XplatAbstractions.class, null);

// ManaItemHandler.java
ManaItemHandler INSTANCE = ServiceUtil.findService(ManaItemHandler.class, null);
```

The default implementations live in Xplat and are overridden by loader-specific modules via `META-INF/services/` files.

---

## Summary of Key 1.21.1 Migration Patterns

| Pattern | 1.20.1 Approach | 1.21.1 Approach |
|---|---|---|
| Item data | NBT tags (`getOrCreateTag()`) | Data Components with Codec + StreamCodec |
| Entity data | Entity NBT or custom fields | Data Attachments via `AttachmentType` |
| Capabilities | `LazyOptional<T>` on BlockEntity | `BlockCapability`/`EntityCapability`/`ItemCapability` with `RegisterCapabilitiesEvent` |
| Networking | `SimpleChannel` with `NetworkEvent` | `CustomPacketPayload` records with `PayloadRegistrar` |
| Registry | `DeferredRegister` with `RegistryObject` | `RegisterEvent` with `BiConsumer<Registry, T>` |
| Custom registries | `RegistryBuilder` in `NewRegistryEvent` | Same, passed through `BotaniaAPI` for Xplat access |
| Client/server split | `@OnlyIn(Dist.CLIENT)` | `@EventBusSubscriber(value = Dist.CLIENT)` |
| Resource locations | `new ResourceLocation(modid, path)` | `ResourceLocation.fromNamespaceAndPath(modid, path)` |
| Block variants | Enum-switched in BE/Block | Subclass per variant + BlockState properties |
| Item repair opt-out | NBT hack | `Item.Properties.setNoRepair()` |
| Services | Direct `new` or static init | `ServiceUtil.findService()` with ServiceLoader |
