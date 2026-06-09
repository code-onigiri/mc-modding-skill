# Mekanism: Forge 1.20.1 → NeoForge 1.21.1 Migration Analysis

## Overview

Mekanism is one of the largest and most complex Minecraft tech mods. Its NeoForge migration required adapting a massive capability infrastructure, a custom attachment system (which became Data Components), entity/level data (which became Data Attachments), and a full networking stack. The migration is thorough and well-architected — custom abstractions were rebuilt atop the new NeoForge primitives rather than papering over the old patterns.

---

## 1. Capability System: `CapabilityToken` + `LazyOptional` → `BlockCapability` / `ItemCapability` / `EntityCapability`

### 1.20.1 Forge Pattern

```java
// Forge: CapabilityToken-based registration, no namespace
public static final Capability<IGasHandler> GAS_HANDLER = CapabilityManager.get(new CapabilityToken<>() {});
public static final Capability<IHeatHandler> HEAT_HANDLER = CapabilityManager.get(new CapabilityToken<>() {});

// Block entities implement ICapabilityProvider, return LazyOptional<T>
@Override
public <T> LazyOptional<T> getCapability(Capability<T> cap, @Nullable Direction side) {
    return capabilityCache.getCapability(cap, side);
}

// Consumers call .resolve() to unwrap:
stack.getCapability(Capabilities.GAS_HANDLER).resolve().ifPresent(handler -> { ... });
```

### 1.21.1 NeoForge Pattern

```java
// NeoForge: Each capability type gets a separate class, always namespaced
public static final BlockCapability<IHeatHandler, @Nullable Direction> HEAT =
    BlockCapability.createSided(Mekanism.rl("heat_handler"), IHeatHandler.class);

public static final ItemCapability<ILaserDissipation, Void> LASER_DISSIPATION =
    ItemCapability.createVoid(Mekanism.rl("laser_dissipation"), ILaserDissipation.class);

public static final EntityCapability<IRadiationEntity, Void> RADIATION_ENTITY =
    EntityCapability.createVoid(Mekanism.rl("radiation"), IRadiationEntity.class);
```

**Key differences in capability creation:**
- `BlockCapability.createSided(ResourceLocation, Class)` for side-aware block capabilities
- `BlockCapability.createVoid(ResourceLocation, Class)` for side-less block capabilities
- `ItemCapability.createVoid(ResourceLocation, Class)` for item capabilities (always Void context)
- `EntityCapability.createVoid(ResourceLocation, Class)` for entity capabilities
- **No more `CapabilityToken`** — the capability type itself is the key. The class literal replaces the anonymous token.
- **No more shared `Capability<T>`** — `BlockCapability`, `ItemCapability`, and `EntityCapability` are distinct types with different context generics.
- **Always namespaced** — each capability declares its `ResourceLocation` at creation time.

### Capability Provider Registration

#### 1.20.1 Forge: Event-based attachment + `@CapabilityInject`
```java
// Forge: Attach caps to entities via AttachCapabilitiesEvent
@SubscribeEvent
public void attachCaps(AttachCapabilitiesEvent<Entity> event) {
    if (event.getObject() instanceof LivingEntity) {
        event.addCapability(NAME, new DefaultRadiationEntity.Provider());
    }
}

// Forge: Block entities override getCapability() directly
```

#### 1.21.1 NeoForge: `RegisterCapabilitiesEvent` with typed registration methods
```java
// NeoForge: Register block entity capability providers
event.registerBlockEntity(CAPABILITY, type, provider);

// NeoForge: Register entity capability providers
event.registerEntity(CAPABILITY, entityType, (entity, ctx) -> 
    entity instanceof LivingEntity living ? new RadiationEntity(living) : null);

// NeoForge: Register item capability providers
event.registerItem(CAPABILITY, (stack, ctx) -> new FluidBucketWrapper(stack), item);
```

**Mekanism's registration architecture:**
1. `TileEntityTypeDeferredRegister.BlockEntityTypeBuilder` has a `.with(BlockCapability, ICapabilityProvider, BooleanSupplier)` method that accumulates providers
2. `TileEntityTypeRegistryObject.capabilities(List<CapabilityData>)` stores them
3. During `registerCapabilityProviders(RegisterCapabilitiesEvent)`, each stored provider calls `event.registerBlockEntity(capability, type, provider)`

### Capability Caching and Lookup

Both versions use a `CapabilityCache` class, but the API surface changed:

| Aspect | 1.20.1 Forge | 1.21.1 NeoForge |
|--------|-------------|-----------------|
| Key type | `Capability<T>` | `BlockCapability<?, @Nullable Direction>` |
| Return type | `LazyOptional<T>` | `@Nullable T` (direct object or null) |
| Map type | `IdentityHashMap<Capability, ICapabilityResolver>` | `IdentityHashMap<BlockCapability, ICapabilityResolver>` |
| Invalidatability | `LazyOptional.invalidate()` | `capabilityCache.invalidate(cap, side)` → manual resolver null-out |
| No handler | `LazyOptional.empty()` | `null` |

**The NeoForge version returns raw `@Nullable T` — no wrapping.** This propagates to all call sites:

```java
// Forge:
Optional<IStrictEnergyHandler> cap = stack.getCapability(Capabilities.STRICT_ENERGY).resolve();
if (cap.isPresent()) {
    IStrictEnergyHandler handler = cap.get();
}

// NeoForge:
IStrictEnergyHandler handler = stack.getCapability(Capabilities.STRICT_ENERGY);
if (handler != null) { ... }
```

### Mekanism's Custom Capability Abstraction: `MultiTypeCapability`

Mekanism bundles its block/item/entity capability triples into a unified record:

```java
public record MultiTypeCapability<HANDLER>(
    BlockCapability<HANDLER, @Nullable Direction> block,
    ItemCapability<HANDLER, Void> item,
    EntityCapability<HANDLER, ?> entity
) implements IMultiTypeCapability<HANDLER, HANDLER> {

    public MultiTypeCapability(ResourceLocation name, Class<HANDLER> handlerClass) {
        this(
            BlockCapability.createSided(name, handlerClass),
            ItemCapability.createVoid(name, handlerClass),
            EntityCapability.createVoid(name, handlerClass)
        );
    }
}
```

This is used for `CHEMICAL`, `ITEM`, `STRICT_ENERGY`, `ENERGY`, `FLUID` — any capability that can appear on blocks, items, AND entities gets a single `MultiTypeCapability` declaration. The Forge version had separate `Capability<T>` declarations for each shape.

### Bounding Block Capability Proxying

The Forge version used `LazyOptional` chaining with invalidation listeners. The NeoForge version calls `event.setProxyable(capability)` on `RegisterCapabilitiesEvent`, then uses `TileEntityBoundingBlock.proxyCapability(event, capability)` which registers a provider that forwards lookups:

```java
// Forge:
@SubscribeEvent
public void attachCaps(AttachCapabilitiesEvent<BlockEntity> event) { ... }

// NeoForge:
public static void registerProxyableCapabilities(RegisterCapabilitiesEvent event) {
    event.setProxyable(CHEMICAL.block());
    event.setProxyable(STRICT_ENERGY.block());
}
```

---

## 2. Data Components: NBT Tags → `DataComponentType<T>`

### Overview

Mekanism 1.21.1 completely replaces NBT-based ItemStack data with Minecraft's `DataComponentType` system. Every piece of data previously stored in item NBT is now a strongly-typed data component with Codec-based serialization and `StreamCodec`-based network synchronization.

### 1.20.1 Forge Pattern: NBT-based

```java
// Forge: ItemStack data via NBT
ItemStack stack = ...;
stack.getOrCreateTag().putString("mode", mode.name());
// ...
String modeStr = stack.getOrCreateTag().getString("mode");

// Forge: Capability-backed item data
Optional<IGasHandler> cap = stack.getCapability(Capabilities.GAS_HANDLER).resolve();
// Data stored in LazyOptional-backed handler, internally using NBT serializeNBT/deserializeNBT
```

### 1.21.1 NeoForge Pattern: Data Components

```java
// NeoForge: Registration via DeferredRegister
public static final DataComponentDeferredRegister DATA_COMPONENTS = 
    new DataComponentDeferredRegister(Mekanism.MODID);

public static final MekanismDeferredHolder<DataComponentType<?>, DataComponentType<JetpackMode>> JETPACK_MODE =
    DATA_COMPONENTS.simple("jetpack_mode",
        builder -> builder.persistent(JetpackMode.CODEC)
              .networkSynchronized(JetpackMode.STREAM_CODEC)
    );

// NeoForge: Setting and getting
stack.set(MekanismDataComponents.JETPACK_MODE, JetpackMode.HOVER);
JetpackMode mode = stack.getOrDefault(MekanismDataComponents.JETPACK_MODE, JetpackMode.NORMAL);
```

### Mekanism's `DataComponentDeferredRegister`

Mekanism extends `MekanismDeferredRegister<DataComponentType<?>>` with helper methods:

```java
public class DataComponentDeferredRegister extends MekanismDeferredRegister<DataComponentType<?>> {
    public <TYPE> MekanismDeferredHolder<DataComponentType<?>, DataComponentType<TYPE>> 
        simple(String name, UnaryOperator<DataComponentType.Builder<TYPE>> operator);

    public MekanismDeferredHolder<...> registerBoolean(String name);    // Codec.BOOL + ByteBufCodecs.BOOL
    public MekanismDeferredHolder<...> registerNonNegativeInt(String name);  // POSITIVE_INT + VAR_INT
    public MekanismDeferredHolder<...> registerInt(String name);        // Codec.INT + VAR_INT
    public MekanismDeferredHolder<...> registerNonNegativeLong(String name);
    public MekanismDeferredHolder<...> registerUUID(String name);
    public MekanismDeferredHolder<...> registerComponent(String name);  // Component serialization
    public <TYPE> MekanismDeferredHolder<...> registerResourceKey(String name, ResourceKey<...>);
    public <FREQ extends Frequency> MekanismDeferredHolder<...> registerFrequencyAware(...);
}
```

### Default Component Pattern

Mekanism uses `.component()` on `Item.Properties` to set defaults:

```java
// NeoForge: Default data on item creation
super(properties.stacksTo(1).component(AdditionsDataComponents.WALKIE_DATA, WalkieData.DEFAULT));
super(block, true, properties.component(GeneratorsDataComponents.FISSION_LOGIC_TYPE, FissionReactorLogic.DISABLED));
properties.component(MekanismDataComponents.MODULE_CONTAINER, ModuleContainer.EMPTY);
```

This replaces the Forge pattern of `getOrCreateTag()` initialization or NBT-based capability deserialization.

### How Mekanism Uses Both: Data Components + Capabilities on Items

For item stacks, Mekanism uses a **dual approach**:

1. **Data Components** for persistent, serializable data: mode enums, energy/fluid/chemical contents, upgrade configs, filter lists, frequency data, etc.
2. **Capabilities** (via `event.registerItem()`) for runtime API exposure: `IStrictEnergyHandler`, `IChemicalHandler`, `IFluidHandlerItem`, `IRadiationShielding`, `ILaserDissipation`, security objects.

The *ContainerType* system bridges them: it creates capability handlers backed by data component storage:

```java
// ContainerType.ENERGY, for example:
public void registerItemCapabilities(RegisterCapabilitiesEvent event, Item item, ...) {
    event.registerItem((ItemCapability) capability.item(), getCapabilityProvider(exposeWhenStacked, requiredConfigs), item);
}
// The handler reads/writes from MekanismDataComponents.ATTACHED_ENERGY
```

This means item energy tanks stored as `AttachedEnergy` data components are exposed as `IStrictEnergyHandler` capabilities to other mods, with zero NBT.

### Component Back-compat Aliases

Mekanism registers data component aliases for renamed chemicals:

```java
static {
    DATA_COMPONENTS.addAlias(Mekanism.rl("gases"), Mekanism.rl(ATTACHED_CHEMICALS.getName()));
    DATA_COMPONENTS.addAlias(Mekanism.rl("infuse_types"), Mekanism.rl(ATTACHED_CHEMICALS.getName()));
    DATA_COMPONENTS.addAlias(Mekanism.rl("pigments"), Mekanism.rl(ATTACHED_CHEMICALS.getName()));
    DATA_COMPONENTS.addAlias(Mekanism.rl("slurries"), Mekanism.rl(ATTACHED_CHEMICALS.getName()));
}
```

This allows old saved data with `mekanism:gases` to be read as `mekanism:chemicals`.

### Components Registered (Partial List)

Mekanism registers **60+ data components** including:
- Mode enums: `jetpack_mode`, `flamethrower_mode`, `disassembler_mode`, `configurator_mode`, `free_runner_mode`, `edit_mode`, `dump_mode`, `secondary_dump_mode`, `redstone_control`, `redstone_output`, `scuba_tank_mode`, `electric_bow_mode`, `bucket_mode`, `rotary_mode`, `auto`, `sorting`
- Container contents: `energy` (AttachedEnergy), `items` (AttachedItems), `fluids` (AttachedFluids), `chemicals` (AttachedChemicals), `heat_data` (AttachedHeat)
- Advanced structures: `module_container` (ModuleContainer), `side_config` (AttachedSideConfig), `ejector` (AttachedEjector), `upgrades` (UpgradeAware), `filter_aware` (FilterAware), `lock` (LockData), `overflow_aware` (OverflowAware)
- QIO system: `drive_contents` (DriveContents), `drive_metadata` (DriveMetadata), `qio_dashboard` (PortableDashboardContents)
- Frequency data: `frequency_aware` via `registerFrequencyAware()` for teleporter, QIO, entangloporter frequencies
- Entity identity on items: `owner` (UUID), `security` (SecurityMode), `robit_skin`, `robit_name`

---

## 3. Data Attachments: Capabilities → `AttachmentType<T>`

### Overview

Entity/Level/Chunk data previously stored in capabilities now uses NeoForge's `AttachmentType`. Mekanism migrated four attachments.

### 1.20.1 Forge Pattern: Capability-backed Entity Data

```java
// Forge: Entity data via LazyOptional capability
public class DefaultRadiationEntity implements IRadiationEntity, INBTSerializable<CompoundTag> {
    private double radiation;
    // serializeNBT / deserializeNBT
    public static class Provider implements ICapabilitySerializable<CompoundTag> { ... }
}

// Forge: Attached via AttachCapabilitiesEvent
event.addCapability(NAME, new DefaultRadiationEntity.Provider());

// Forge: Accessed via LazyOptional
player.getCapability(Capabilities.RADIATION_ENTITY).ifPresent(c -> {
    double rad = c.getRadiation();
});
```

This required the capability to implement `INBTSerializable<CompoundTag>`, maintain its own data fields, and be wrapped in a `Provider` class implementing `ICapabilitySerializable`.

### 1.21.1 NeoForge Pattern: AttachmentType

```java
// NeoForge: Register AttachmentType via DeferredRegister
public static final DeferredRegister<AttachmentType<?>> ATTACHMENT_TYPES = 
    DeferredRegister.create(NeoForgeRegistries.Keys.ATTACHMENT_TYPES, Mekanism.MODID);

// Entity attachment: double
public static final DeferredHolder<AttachmentType<?>, AttachmentType<Double>> RADIATION = 
    ATTACHMENT_TYPES.register("radiation",
        () -> AttachmentType.builder(IRadiationManager.INSTANCE::baselineRadiation)
              .serialize(
                  Codec.doubleRange(baseline, Double.MAX_VALUE),
                  radiation -> radiation > baseline // only serialize if above baseline
              )
              .copyHandler((radiation, holder, provider) -> 
                  radiation > baseline ? radiation : null)
              .build()
    );

// Entity attachment: enum
public static final DeferredHolder<AttachmentType<?>, AttachmentType<FlamethrowerMode>> FLAMETHROWER_MODE =
    ATTACHMENT_TYPES.register("flamethrower_mode", () ->
        AttachmentType.builder(() -> FlamethrowerMode.COMBAT)
              .serialize(FlamethrowerMode.CODEC, mode -> mode != FlamethrowerMode.COMBAT)
              .build());

// Level attachments: serializable data objects
public static final DeferredHolder<AttachmentType<?>, AttachmentType<MeltdownLevelData>> MELTDOWN_DATA =
    ATTACHMENT_TYPES.register("meltdown_data", 
        () -> AttachmentType.serializable(MeltdownLevelData::new).build());

public static final DeferredHolder<AttachmentType<?>, AttachmentType<RadiationLevelData>> RADIATION_LEVEL_DATA =
    ATTACHMENT_TYPES.register("radiation_data", 
        () -> AttachmentType.serializable(RadiationLevelData::new).build());
```

### Key Design Decisions

1. **Conditional serialization**: Radiation only saves above baseline, reducing NBT/Disk I/O for the common case.
2. **`copyHandler`** controls persistence on death: radiation *doesn't* copy (resets to baseline on respawn, as the comment says), while MeltdownLevelData uses `.serializable(MeltdownLevelData::new)` which auto-copies.
3. **No `Provider` class needed**: Data is accessed directly on entity/level without LazyOptional indirection.
4. **Codec-based**: All serialization uses Codecs, not `serializeNBT`/`deserializeNBT`.

### Usage Pattern

```java
// Access entity-level attachment
double radiation = player.getData(MekanismAttachmentTypes.RADIATION);

// Set entity-level attachment
player.setData(MekanismAttachmentTypes.RADIATION, radiation + magnitude);

// Level attachment
MeltdownLevelData data = level.getExistingDataOrNull(MekanismAttachmentTypes.MELTDOWN_DATA);
RadiationLevelData data = level.getData(MekanismAttachmentTypes.RADIATION_LEVEL_DATA);

// Sync to client via network
context.player().setData(MekanismAttachmentTypes.RADIATION, radiation);
```

### What Was NOT Migrated to Attachments

Mekanism still uses **capabilities** for the following on entities:
- `IRadiationEntity` (wraps the attachment — capability exposed for interop)
- Security (`IOwnerObject`, `ISecurityObject`) — these remain as capabilities
- Energy/Item/Fluid handlers — these remain as capabilities

The `RadiationEntity` capability implementation now **backs itself with the attachment**:

```java
// NeoForge: Capability delegates to Attachment
public class RadiationEntity implements IRadiationEntity {
    private final LivingEntity entity;
    
    public double getRadiation() {
        return entity.getData(MekanismAttachmentTypes.RADIATION);
    }
    
    public void set(double magnitude) {
        entity.setData(MekanismAttachmentTypes.RADIATION, Math.max(baseline, magnitude));
    }
}
```

This means: capabilities are still the public API for other mods, but internally they read/write attachments — a clean separation of concerns.

---

## 4. Networking: `SimpleChannel` → `CustomPacketPayload` + `PayloadRegistrar`

### 1.20.1 Forge Pattern

```java
// Forge: SimpleChannel with integer discriminators
private final SimpleChannel netHandler = NetworkRegistry.ChannelBuilder.named(name)
    .clientAcceptedVersions(protocolVersion::equals)
    .serverAcceptedVersions(protocolVersion::equals)
    .networkProtocolVersion(() -> protocolVersion)
    .simpleChannel();

// Registration with discriminator ints
netHandler.registerMessage(id++, PacketType.class, PacketType::encode, PacketType::decode, PacketType::handle);

// Sending
PacketDistributor.TRACKING_CHUNK.with(chunk).send(msg);
```

### 1.21.1 NeoForge Pattern

```java
// NeoForge: Event-based registration, no integer discriminators
modEventBus.addListener(RegisterPayloadHandlersEvent.class, event -> {
    PayloadRegistrar registrar = event.registrar(version.toString());
    registerClientToServer(new PacketRegistrar(registrar, true));
    registerServerToClient(new PacketRegistrar(registrar, false));
});

// Each packet is a record implementing CustomPacketPayload
public record PacketUpdateTile(BlockPos pos, CompoundTag updateTag) implements IMekanismPacket {
    public static final CustomPacketPayload.Type<PacketUpdateTile> TYPE = 
        new CustomPacketPayload.Type<>(Mekanism.rl("update_tile"));
    public static final StreamCodec<ByteBuf, PacketUpdateTile> STREAM_CODEC = 
        StreamCodec.composite(
            BlockPos.STREAM_CODEC, PacketUpdateTile::pos,
            ByteBufCodecs.TRUSTED_COMPOUND_TAG, PacketUpdateTile::updateTag,
            PacketUpdateTile::new
        );

    @Override
    public CustomPacketPayload.Type<PacketUpdateTile> type() { return TYPE; }

    @Override
    public void handle(IPayloadContext context) { ... }
}
```

### Mekanism's Custom `BasePacketHandler` Abstraction

Mekanism wraps the `PayloadRegistrar` into a `PacketRegistrar` record with clean methods:

```java
protected record PacketRegistrar(PayloadRegistrar registrar, boolean toServer) {
    public <MSG extends IMekanismPacket> void configuration(
        CustomPacketPayload.Type<MSG> type, StreamCodec<? super FriendlyByteBuf, MSG> reader
    ) {
        if (toServer) registrar.configurationToServer(type, reader, IMekanismPacket::handle);
        else registrar.configurationToClient(type, reader, IMekanismPacket::handle);
    }

    public <MSG extends IMekanismPacket> void play(
        CustomPacketPayload.Type<MSG> type, StreamCodec<? super RegistryFriendlyByteBuf, MSG> reader
    ) {
        if (toServer) registrar.playToServer(type, reader, IMekanismPacket::handle);
        else registrar.playToClient(type, reader, IMekanismPacket::handle);
    }
}
```

### Key Differences

| Aspect | 1.20.1 Forge | 1.21.1 NeoForge |
|--------|-------------|-----------------|
| Channel setup | `SimpleChannel` with integer disc IDs | `PayloadRegistrar` with type keys |
| Identification | Integer discriminator | `CustomPacketPayload.Type<MSG>` keyed by `ResourceLocation` |
| Packet interface | `IMekanismPacket` with `encode`/`decode`/`handle` | `IMekanismPacket extends CustomPacketPayload` with `type()` + `StreamCodec` + `handle(IPayloadContext)` |
| Codec | Manual `FriendlyByteBuf` read/write | `StreamCodec.composite(...)` declarative |
| Play vs Config | Single channel, runtime direction | Separate `playToServer`/`playToClient` vs `configurationToServer`/`configurationToClient` phases |
| Sending | `PacketDistributor.TRACKING_CHUNK` / `TRACKING_ENTITY` | `PacketDistributor.sendToPlayersTrackingChunk(ServerLevel, ChunkPos, MSG)` |

### StreamCodec Usage

Mekanism leverages `StreamCodec.composite()` extensively:

```java
// Simple record:
public static final StreamCodec<ByteBuf, PacketPlayerRadiationData> STREAM_CODEC = 
    ByteBufCodecs.DOUBLE.map(PacketPlayerRadiationData::new, PacketPlayerRadiationData::radiation);

// Multi-field record:
StreamCodec.composite(
    UUIDUtil.STREAM_CODEC, PacketBatchSecurityUpdate::securityMap,
    ByteBufCodecs.map(HashMap::new, UUIDUtil.STREAM_CODEC, SecurityData.STREAM_CODEC), ...,
    PacketBatchSecurityUpdate::new
);
```

This replaces the Forge pattern of manual `buffer.writeDouble()` / `buffer.readDouble()` calls inside encode/decode methods.

### Bundle Packets

The NeoForge version uses `ClientboundBundlePacket` for sending multiple payloads at once:

```java
private static Packet<?> makeClientboundPacket(CustomPacketPayload... payloads) {
    if (payloads.length > 1) {
        List<Packet<?>> packets = new ArrayList<>(payloads.length);
        for (CustomPacketPayload payload : payloads) {
            packets.add(new ClientboundCustomPayloadPacket(payload));
        }
        return new ClientboundBundlePacket(packets);
    }
    return new ClientboundCustomPayloadPacket(payloads[0]);
}
```

### Configuration Phase

Mekanism uses the configuration phase for bulk security data sync:

```java
public class SyncAllSecurityData implements ICustomConfigurationTask {
    @Override
    public void run(Consumer<CustomPacketPayload> sender) {
        sender.accept(new PacketBatchSecurityUpdate());
        listener().finishCurrentTask(type());
    }
}
```

---

## 5. `ResourceLocation(rl)` → `ResourceLocation.fromNamespaceAndPath()`

### 1.20.1 Forge Pattern

```java
public static ResourceLocation rl(String path) {
    return new ResourceLocation(Mekanism.MODID, path);
}

// External references
new ResourceLocation("forge", name)
new ResourceLocation("block/water_still")
```

### 1.21.1 NeoForge Pattern

```java
public static ResourceLocation rl(String path) {
    return ResourceLocation.fromNamespaceAndPath(MODID, path);
}

// External references
ResourceLocation.fromNamespaceAndPath("c", name)  // "c" replaces "forge" for common tags
ResourceLocation.fromNamespaceAndPath(MekanismHooks.CRAFTTWEAKER_MOD_ID, path)
```

**Consistency**: Every `new ResourceLocation(...)` in the Forge codebase became `ResourceLocation.fromNamespaceAndPath(...)` in NeoForge. The helper method `Mekanism.rl(path)` was updated too.

**Tag namespaces change**: `"forge"` → `"c"` for common/shared tags.

---

## 6. DeferredRegister Typed API

### Mega-Register Pattern

Mekanism does **not** use `DeferredRegister.Blocks`, `DeferredRegister.Items`, etc. — it uses its own `MekanismDeferredRegister` subclass extending the base `DeferredRegister<T>`:

```java
public class MekanismDeferredRegister<T> extends DeferredRegister<T> {
    // Custom holder creator
    private final Function<ResourceKey<T>, ? extends MekanismDeferredHolder<T, ?>> holderCreator;
    
    @Override
    protected <I extends T> MekanismDeferredHolder<T, I> createHolder(
        ResourceKey<? extends Registry<T>> registryKey, ResourceLocation key
    ) {
        return (MekanismDeferredHolder<T, I>) holderCreator.apply(ResourceKey.create(registryKey, key));
    }
}
```

This allows child registers to provide their own holder types:
- `TileEntityTypeDeferredRegister` — uses `TileEntityTypeRegistryObject` (which can hold capability providers and tickers)
- `DataComponentDeferredRegister` — uses `MekanismDeferredHolder` with typed component helpers
- `FluidDeferredRegister` — uses `FluidRegistryObject` with source/flowing/block/bucket
- `ModuleDeferredRegister` — uses `ModuleRegistryObject`
- `ContainerTypeDeferredRegister` — uses `ContainerTypeRegistryObject`

### Registration Order in `Mekanism.java`

```java
MekanismItems.ITEMS.register(modEventBus);
MekanismBlocks.BLOCKS.register(modEventBus);
MekanismFluids.FLUIDS.register(modEventBus);
MekanismArmorMaterials.ARMOR_MATERIALS.register(modEventBus);
MekanismAttachmentTypes.ATTACHMENT_TYPES.register(modEventBus);  // <-- new
MekanismContainerTypes.CONTAINER_TYPES.register(modEventBus);
MekanismCreativeTabs.CREATIVE_TABS.register(modEventBus);
MekanismCriteriaTriggers.CRITERIA_TRIGGERS.register(modEventBus);
MekanismDataComponents.DATA_COMPONENTS.register(modEventBus);    // <-- new
MekanismEntityTypes.ENTITY_TYPES.register(modEventBus);
MekanismTileEntityTypes.TILE_ENTITY_TYPES.register(modEventBus);
// ... 20+ more registers
```

The two new registers are `ATTACHMENT_TYPES` and `DATA_COMPONENTS` — both NeoForge/Minecraft 1.21.1 additions.

---

## 7. NeoForge-Specific Adaptations

### 7.1 `@OnlyIn` → Client-Side Event Registration

Mekanism has **zero** `@OnlyIn` annotations in the NeoForge version. Instead, client-only code lives in `mekanism/client/` and is registered via `DistExecutor` or event bus listeners that only fire on the client. The `clientExtra()` method in `Mekanism.java` calls `DistExecutor.unsafeRunWhenOn(Dist.CLIENT, ...)`.

### 7.2 Custom Registry Types (Chemicals)

Mekanism still uses its custom `Chemical` registry (`MekanismAPI.CHEMICAL_REGISTRY`). This is registered via `NewRegistryEvent`:

```java
private void registerRegistries(NewRegistryEvent event) {
    event.register(MekanismAPI.CHEMICAL_REGISTRY);
    event.register(MekanismAPI.CHEMICAL_INGREDIENT_TYPES);
    event.register(MekanismAPI.MODULE_REGISTRY);
    event.register(MekanismAPI.ROBIT_SKIN_SERIALIZER_REGISTRY);
}
```

These custom registries are then populated with `DatapackDeferredRegister` — a Mekanism abstraction for data-driven registries:

```java
private static final DatapackDeferredRegister<RobitSkin> ROBIT_SKINS = 
    DatapackDeferredRegister.robitSkins(Mekanism.MODID);
```

### 7.3 BlockEntity Capability Registration via Builder Pattern

Mekanism's `BlockEntityTypeBuilder.with()` method accumulates capability providers:

```java
// In TileEntityTypeDeferredRegister:
builder.with(PeripheralCapability.get(), (ICapabilityProvider<? super TILE, @Nullable Direction, IPeripheral>) PROVIDER, supportsComputer);
builder.with(Capabilities.HEAT, CapabilityTileEntity.HEAT_HANDLER_PROVIDER, ...);
// ...
```

Then during `registerCapabilities(RegisterCapabilitiesEvent event)`, all accumulated providers are registered via `event.registerBlockEntity()`.

### 7.4 Energy Compatibility Layer

Mekanism exposes energy to other mods via an `IEnergyCompat` system that wraps its internal `IStrictEnergyHandler` into vanilla `IEnergyStorage`, Flux Networks `IFNEnergyStorage`, Grand Power `IGPEnergyStorage`, etc. Each compat implements:

```java
<OBJECT, CONTEXT> ICapabilityProvider<OBJECT, CONTEXT, ?> getProviderAs(
    ICapabilityProvider<OBJECT, CONTEXT, IStrictEnergyHandler> provider
);
```

This approach remained structurally the same as Forge but uses the new `ICapabilityProvider<OBJECT, CONTEXT, CAP>` functional interface instead of `LazyOptional` wrapping.

### 7.5 `Lazy<T>` from `net.neoforged.neoforge.common.util.Lazy`

```java
// NeoForge Lazy for persistent capability caching
BasicCapabilityResolver.persistent(capability, supplier instanceof Lazy ? supplier : Lazy.of(supplier));
```

The Forge version had `net.minecraftforge.common.util.Lazy`; NeoForge relocates it to `net.neoforged.neoforge.common.util.Lazy`. Same pattern.

### 7.6 `FriendlyByteBuf` vs `RegistryFriendlyByteBuf`

The NeoForge payload system uses two buffer types:
- `FriendlyByteBuf` for configuration-phase packets (no registry access)
- `RegistryFriendlyByteBuf` for play-phase packets (registry access available)

Mekanism's `PacketRegistrar` correctly uses the appropriate type for each phase.

### 7.7 Datapack Registry System

Mekanism uses `ResourceKey.create(datapackRegistryName, ResourceLocation.fromNamespaceAndPath(...))` instead of Forge's `new ResourceLocation(...)` for datapack data keys.

---

## Summary: Migration Complexity

| System | Forge 1.20.1 | NeoForge 1.21.1 | Migration Effort |
|--------|-------------|-----------------|-----------------|
| Capability declaration | `CapabilityManager.get(new CapabilityToken<>(){})` | `BlockCapability.createSided(ResourceLocation, Class)` | High — 15+ capability types, each split into block/item/entity variants |
| Capability lookup | `LazyOptional<T>` with `.resolve().ifPresent()` | `@Nullable T` with null checks | High — hundreds of call sites updated |
| Capability registration | `AttachCapabilitiesEvent` / `@CapabilityInject` / `getCapability()` override | `RegisterCapabilitiesEvent` with typed methods | High — registration moved to events, builder pattern for block entities |
| ItemStack data | `CompoundTag` (NBT) via `serializeNBT`/`deserializeNBT` | `DataComponentType<T>` with Codec + StreamCodec | Very High — 60+ components, entire NBT layer replaced |
| Entity/Level data | `ICapabilitySerializable<CompoundTag>` with `AttachCapabilitiesEvent` | `AttachmentType<T>` with `AttachmentType.builder()` | Medium — 4 attachments, clean migration |
| Networking | `SimpleChannel` with integer discriminators, manual encode/decode | `CustomPacketPayload` + `PayloadRegistrar` + `StreamCodec.composite()` | High — 50+ packets rewritten |
| ResourceLocation | `new ResourceLocation(modid, path)` | `ResourceLocation.fromNamespaceAndPath(modid, path)` | Low — mechanical rename, `Mekanism.rl()` helper updated |
| DeferredRegister | Base `DeferredRegister<T>` | Same API, but `MekanismDeferredRegister<T>` subclass already existed | Low — custom infrastructure already abstracted it |
| Sided code | `@OnlyIn(Dist.CLIENT)` on methods | `DistExecutor` / separate client module | Low — Mekanism already used DistExecutor |
| Bounding block proxies | `LazyOptional` chaining | `event.setProxyable()` + `event.registerBlockEntity()` | Medium |

**Total: ~200+ files changed, ~60 data components created, ~50 packets migrated, ~4 attachment types, ~15 capabilities split.** Mekanism's custom abstraction layers (MultiTypeCapability, CapabilityCache, PacketRegistrar, ContainerType, DataComponentDeferredRegister) absorbed much of the breaking change, localizing the migration to well-defined boundaries.
