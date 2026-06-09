# Mekanism 1.20.1 Forge - Deep Architecture Analysis

> Generated from source inspection of `mods-references/Mekanism`
> API version 10.4.0, mod main class `mekanism.common.Mekanism`

---

## 1. Tiered Multiblock System

### 1.1 Architecture: 4-Layer Abstraction

Mekanism's multiblock system is built on four tightly coupled layers that separate **structure validation**, **data persistence**, **block entity behavior**, and **network routing**. Every multiblock (Dynamic Tank, Boiler, Induction Matrix, Evaporation Plant, SPS) uses the identical pattern.

```
BlockEntity Tile ──► IMultiblock<T> ──► MultiblockManager<T> ──► MekanismSavedData
                         │                      │
                    MultiblockData<T> ◄── MultiblockCache<T>
                         │
                 FormationProtocol<T>
                         │
                   Structure (voxel-based)
```

### 1.2 Key Classes & Their Roles

**`MultiblockManager<T extends MultiblockData>`** (`common/lib/multiblock/MultiblockManager.java`)
- Acts as a **global singleton registry** for each multiblock type
- Lives as a static field on `Mekanism` class: `tankManager`, `matrixManager`, `boilerManager`, `evaporationManager`, `spsManager`
- Constructor: `new MultiblockManager<>("dynamicTank", TankCache::new, TankValidator::new)` — name + cache factory + validator factory
- Persists all active multiblock instances to a `MekanismSavedData` file
- On world load: loads existing structures from NBT
- On world unload: `reset()` clears all managers
- `update(IMultiblock<T> tile, MultiblockCache<T> cache, boolean remote)` — called from `TileEntityMultiblock.tickServer()`, **the central entry point for all multiblock logic**

**`MultiblockData`** (`common/lib/multiblock/MultiblockData.java`)
- The **stateful data object** for a formed multiblock. Implements ALL capability interfaces directly:
  ```java
  public class MultiblockData implements IMekanismInventory, IMekanismFluidHandler,
      IMekanismStrictEnergyHandler, ITileHeatHandler, IGasTracker, IInfusionTracker,
      IPigmentTracker, ISlurryTracker
  ```
- Stores the `Set<BlockPos> locations` (all blocks in the structure)
- Owns `VoxelCuboid` rendering bounds
- Contains `InventorySlot[]`, `BasicFluidTank[]`, `GasTank[]`, `EnergyContainer[]` etc. as actual fields
- Manages `ValveData` (sided capability access) through `IValveHandler`
- **Critical pattern**: The multiblock data object IS the capability provider. Tile entities delegate to it.

**`TileEntityMultiblock<T extends MultiblockData>`** (`common/tile/prefab/TileEntityMultiblock.java`)
- Base class for all multiblock block entities
- Implements `IMultiblock<T>` and `IConfigurable`
- Constructor creates a `Structure` via `StructureHelper.fetchStructure()`
- Each tile stores a reference to the manager and the structure
- `tickServer()`: calls `manager.update(this, getMultiblockCache(), false)` → this orchestrates formation, validation, and ticking
- `getMultiblock()`: returns the `MultiblockData` if formed, null otherwise
- **Multiblock capability delegation**: `getCapability()` overrides forward to the `MultiblockData` if formed, otherwise returns null/empty:

**`Structure`** (`common/lib/multiblock/Structure.java`)
- **Voxel-based multiblock validation** — uses `VoxelCuboid`/`VoxelPlane` from the `mekanism.common.lib.math.voxel` package for collision-free shape definitions
- Each structure is defined as `Long2ObjectMap<BlockPos>` mapping relative positions to expected blocks
- Built by `StructureHelper` which reads from `IStructureValidator`
- `fetchResult(IMultiblock<T> tile)`: validates a block position against the structure, returns matching formation info
- Positions are pre-computed into `NavigableMap<BlockPos, Boolean>` for efficient lookup

**`FormationProtocol<T extends MultiblockData>`** (`common/lib/multiblock/FormationProtocol.java`)
- **Flood-fill based structure discovery** — the algorithm that finds and validates a multiblock from a controller block
- `MAX_SIZE = 18` — maximum dimension in any direction
- BFS exploration: `explore(BlockPos start, Predicate<BlockPos> checker)` walks connected blocks
- `doUpdate()`: the core formation method
  - Calls `buildStructure(validator)` which does:
    1. Validates frame/casing blocks
    2. Validates internal structure requirements  
    3. Creates `MultiblockData` instance
    4. Merges cached data from `idsFound` map (preserving stored contents across reform)
  - Returns `FormationResult` enum: `SUCCESS`, `FAIL`, `INVALID`, `TOO_SMALL`, etc.
- `CasingType` enum: `FRAME`, `VALVE`, `OTHER` — categorizes block roles
- `StructureRequirement` enum: `IGNORED`, `FRAME`, `VALVE`, `OTHER` — defines what each position requires

**`MultiblockCache<T>`** (`common/lib/multiblock/MultiblockCache.java`)
- **Persistent data cache** that survives multiblock disassembly/reassembly
- Implements ALL the same capability interfaces as MultiblockData
- Stores inventory slots, fluid tanks, gas tanks, energy, heat, chemicals as
  `BasicInventorySlot[]`, `BasicFluidTank[]`, `BasicEnergyContainer`, etc.
- `sync(T multiblock)`: copies cached data into a freshly-formed multiblock
- `merge(T multiblock, Set<ValveData> valves)`: copies current multiblock state into cache (used when structure changes/disassembles)
- Constructor factory passed to `MultiblockManager` — e.g. `TankCache::new`, `SPSCache::new`

### 1.3 Formation & Lifecycle

1. **Placement**: Controller block placed → `TileEntityMultiblock` ticks
2. **Validation check**: `manager.update()` → `FormationProtocol.doUpdate()` → flood-fill exploration
3. **On success**: Creates `MultiblockData`, merges any cached data from prior formation (contents preserved), marks all participating tiles' `multiblockUuid`
4. **Tick dispatching**: Manager calls `multiblock.ticksSinceUpdate++`, and for specific types (Boiler, SPS) calls custom `onUpdate()` methods
5. **Capability routing**: Tiles with `ValveData` expose capabilities that route to the shared `MultiblockData`
6. **Disassembly**: Breaking any block → `TileEntityMultiblock.onBreak()` → cache data via `MultiblockCache`, invalidate all tiles in the network
7. **Persistence**: `MekanismSavedData` saves all structures to disk per world

### 1.4 Design Insights

- **No ticking every block**: Only the **controller** or specifically marked blocks run `serverTick()`; structural blocks just exist
- **Cache survives reform**: Breaking a valve doesn't lose tank contents — they're cached and restored when reformed
- **Voxel shapes are pre-computed**: `StructureHelper` builds the position map once in constructor, reused for all lookups
- **UUID-based tracking**: Each multiblock has a UUID, and tiles reference it — prevents cross-talk
- **ValveData**: Sided capability access is controlled by `IValveHandler.ValveData` which records position + side for directional capability routing

---

## 2. Gas / Slurry / InfuseType / Pigment Type System

### 2.1 Custom Forge Registries
Mekanism registers **seven custom registries** through Forge — not datapack registries, but proper `IForgeRegistry` instances (six traditional registries + one codec registry):

```java
// MekanismAPI.java
public static final ResourceKey<Registry<Gas>>                    GAS_REGISTRY_NAME;
public static final ResourceKey<Registry<InfuseType>>             INFUSE_TYPE_REGISTRY_NAME;
public static final ResourceKey<Registry<Pigment>>                PIGMENT_REGISTRY_NAME;
public static final ResourceKey<Registry<Slurry>>                 SLURRY_REGISTRY_NAME;
public static final ResourceKey<Registry<ModuleData<?>>>          MODULE_REGISTRY_NAME;
public static final ResourceKey<Registry<RobitSkin>>              ROBIT_SKIN_REGISTRY_NAME;
public static final ResourceKey<Registry<Codec<? extends RobitSkin>>> ROBIT_SKIN_SERIALIZER_REGISTRY_NAME;
```

Registries are accessed lazily via `RegistryManager.ACTIVE.getRegistry(key)` and cached in static fields. The RobitSkin registry is a datapack registry; the rest are standard Forge registries.

### 2.2 Type Hierarchy: `Chemical<T>` → Subtype

All four chemical types share a **generic base class with CRTP pattern**:

```java
// API
public abstract class Chemical<CHEMICAL extends Chemical<CHEMICAL>>
    implements IChemicalProvider<CHEMICAL>, IChemicalAttributeContainer<CHEMICAL>

// Concrete types
public class Gas       extends Chemical<Gas>       implements IGasProvider
public class InfuseType extends Chemical<InfuseType> implements IInfuseTypeProvider  
public class Pigment   extends Chemical<Pigment>   implements IPigmentProvider
public class Slurry    extends Chemical<Slurry>    implements ISlurryProvider
```

Each concrete type is remarkably **thin** — 60-80 lines. The abstraction difference lives in:
- Which NBT key it uses (`GAS_NAME`, `SLURRY_NAME`, etc.)
- Which registry it reads from
- `ChemicalTags<CHEMICAL>` — a tag system for each type
- `ChemicalAttributes` — extensible attribute system (see below)

### 2.3 ChemicalStack<T> System

Mirrors the Chemical hierarchy with parallel Stack types:

```java
public abstract class ChemicalStack<CHEMICAL extends Chemical<CHEMICAL>>
    implements IHasTextComponent, IHasTranslationKey,
               IChemicalAttributeContainer<ChemicalStack<CHEMICAL>>

// Concrete
public final class GasStack       extends ChemicalStack<Gas>
public final class InfusionStack extends ChemicalStack<InfuseType>
public final class PigmentStack   extends ChemicalStack<Pigment>
public final class SlurryStack    extends ChemicalStack<Slurry>
```

Each stack stores:
- `CHEMICAL type` (reference to the singleton Chemical instance)
- `long amount` (64-bit — **no 32-bit fluid limit like vanilla**)

Key design decisions:
- **Empty sentinels**: `GasStack.EMPTY`, etc. — singleton empty instances, not null
- **Registry-safe serialization**: `readFromNBT(CompoundTag)` looks up by registry name, falls back to empty
- **Network-safe**: `readFromPacket(FriendlyByteBuf)` uses `readRegistryIdSafe()`
- **No mutable operations**: all operations return new instances or modify via the handler interfaces

### 2.4 Chemical Attributes

**`ChemicalAttribute`** (`api/chemical/attribute/ChemicalAttribute.java`)
- Abstract base for tagging chemicals with behavior metadata
- `needsValidation()` — if true, automated handlers reject this chemical unless explicitly validated (safety mechanism)
- `addTooltipText(List<Component>)` — self-describing tooltips
- Examples: `GasAttributes.Radiation` (radioactive), `GasAttributes.Coolant` (thermal properties)

**`ChemicalAttributeValidator`** — validates attribute constraints on tanks

The attribute system lets chemicals **carry metadata that affects machine behavior** without hardcoding per-chemical logic in machines.

### 2.5 Handler & Tank APIs

**Handler hierarchy** (all in API):
```
IChemicalHandler<C,S>        // base: getTanks, insertChemical, extractChemical
├── ISidedChemicalHandler    // adds sided access
├── IMekanismChemicalHandler // adds getChemicalTanks(), used internally
├── IGasHandler              // AutoRegisterCapability (Forge capability)
├── IInfusionHandler
├── IPigmentHandler
└── ISlurryHandler
```

**Tank interfaces**:
```java
IChemicalTank<C,S>           // base tank
├── IGasTank
├── IInfusionTank
├── IPigmentTank
└── ISlurryTank
```

**Internal tank implementation**: `BasicChemicalTank` in the API — generic implementation that enforces capacity, validity checks, and attribute validation. Used everywhere.

### 2.6 Design Insights

- **Long amounts**: Not limited to 32-bit int like vanilla fluids — critical for late-game gas quantities
- **Separate registries**: Each chemical type is fully independent — Gas and Slurry don't share registry space, unlike many mods that "tag" fluids
- **Empty as singleton**: `MekanismAPI.EMPTY_GAS` etc. — identity checks (`==`) are safe
- **Attribute system**: Extensible by mods via `ChemicalAttribute` subclassing and attribute containers
- **IChemicalProvider pattern**: `Gas`, `GasStack`, `GasBuilder` all implement `IGasProvider` → you can pass a type, a stack, or a builder anywhere a provider is needed
- **Capabilities as AutoRegisterCapability**: `IGasHandler`, `IInfusionHandler`, etc. use `@AutoRegisterCapability` — Forge automatically creates `Capability<T>` tokens

---

## 3. Energy / Heat Management & Transmitter Networks

### 3.1 FloatingLong: High-Precision Energy

**`FloatingLong`** (`api/math/FloatingLong.java`, 1241 lines)
- **Custom numeric type** using `unsigned long` for integer part and `short` for decimal part
- Provides exact arithmetic (no floating-point errors) for energy values
- Operations: `add()`, `subtract()`, `multiply()`, `divide()`, `divideToInt()`, `min()`, `max()`
- `ZERO`, `ONE`, `MAX_VALUE` constants
- Implements `Comparable<FloatingLong>`, `Number`
- `readFromBuffer(FriendlyByteBuf)` / `writeToBuffer(FriendlyByteBuf)` for network sync
- Config values use `CachedFloatingLongValue` for compile-time validation
- **Why?** Ensures deterministic energy calculations — critical for multiplayer and automation — while supporting extremely large values (unsigned long range)

### 3.2 Transmitter Network Architecture

Mekanism's transmitter system is a **masterpiece of generic programming**. The hierarchy:

#### 3.2.1 Core Abstractions

```
TransmitterNetworkRegistry          // Global singleton, manages all networks
├── DynamicNetwork<A,N,T>           // Abstract network of connected transmitters
│   └── DynamicBufferedNetwork<A,N,B,T>  // Network with buffer (energy, fluid, gas)
│       ├── EnergyNetwork           // Energy distribution
│       ├── FluidNetwork            // Fluid distribution
│       ├── HeatNetwork             // Heat distribution
│       └── BoxedChemicalNetwork<C,S,TN,TT>  // Gas/Infusion/Pigment/Slurry distribution
├── Transmitter<A,N,T>              // Abstract transmitter (pipe/cable)
│   └── BufferedTransmitter<A,N,B,T>  // Transmitter with internal buffer
│       ├── UniversalCable          // Energy cables
│       ├── MechanicalPipe          // Fluid pipes
│       ├── ThermodynamicConductor  // Heat conductors
│       ├── PressurizedTube         // Gas tubes
│       └── LogisticalTransporter   // Item pipes
└── DynamicNetwork<A,N,T>           // Networks reference transmitters via generic type
```

**The generics are self-referential**:
```java
public abstract class DynamicNetwork<
    ACCEPTOR,                                          // What the network connects to (IStrictEnergyHandler, IFluidHandler, etc.)
    NETWORK extends DynamicNetwork<ACCEPTOR, NETWORK, TRANSMITTER>,  // Self-type
    TRANSMITTER extends Transmitter<ACCEPTOR, NETWORK, TRANSMITTER>   // Self-type
>
```

This enables: `getNetwork()` returns `NETWORK` (not raw `DynamicNetwork`), `setTransmitterNetwork(NETWORK)` is type-safe.

#### 3.2.2 TransmitterNetworkRegistry (`common/lib/transmitter/TransmitterNetworkRegistry.java`)

- **Global tracker** of all active networks, orphaned transmitters, and pending transmitters
- Manages network merge/split via `CompatibleTransmitterValidator`
- `registerOrphanTransmitter(TRANSMITTER)`: called when a transmitter loses its network
- `registerTransmitter(TRANSMITTER)`: called when placed/loaded
- **Network splitting**: When a transmitter breaks, the registry detaches it and uses flood-fill (via `CompatibleTransmitterValidator`) to determine if the network splits into sub-networks — each sub-network gets its own UUID and is re-registered

#### 3.2.3 UniversalCable (Energy) Structure

```java
public class UniversalCable extends BufferedTransmitter<IStrictEnergyHandler, EnergyNetwork,
        FloatingLong, UniversalCable>
    implements IMekanismStrictEnergyHandler, IUpgradeableTransmitter<UniversalCableUpgradeData>
```

- `BufferedTransmitter` adds an internal `FloatingLong buffer` — the cable's own energy storage
- `getCapacity()`: returns tier-based capacity (Basic/Advanced/Elite/Ultimate)
- `pullFromAcceptors()`: pulls energy from connected blocks into buffer
- `pushToAcceptors()`: pushes energy from buffer to connected blocks
- `getBufferWithFallback()`: returns the network buffer if connected, else local buffer
- **Tier system**: `CableTier` enum defines capacity for each tier (Basic: 8K, Advanced: 128K, Elite: 1.024M, Ultimate: 8.192M in FloatingLong)

#### 3.2.4 EnergyNetwork Distribution

```java
public class EnergyNetwork extends DynamicBufferedNetwork<IStrictEnergyHandler,
        EnergyNetwork, FloatingLong, UniversalCable>
    implements IMekanismStrictEnergyHandler
```

- `tick()`: Called from `CommonWorldTickHandler` — **NOT per-tile, but per-network**
  - Uses `EnergyAcceptorTarget` and `EnergyTransmitterSaveTarget` distribution helpers
  - Pull energy from producers, push to consumers
- Implements `IMekanismStrictEnergyHandler` → the network itself is an energy handler
- Distribution uses `EmitUtils.sendToAcceptors()` pattern

#### 3.2.5 FluidNetwork & MechanicalPipe

Fluid pipes store `FluidStack` buffers. The distribution uses `FluidHandlerTarget` which manages:
- `FluidTransmitterSaveTarget` — caching what acceptors want
- Distribution round-robin among acceptors

`MechanicalPipe` has a `BasicFluidTank` buffer inside, tier-based capacity.

#### 3.2.6 HeatNetwork

Heat uses `IHeatHandler` as the acceptor type. Heat conductors (`ThermodynamicConductor`) use `IHeatCapacitor`-like buffers. Heat transfer follows the same pattern but with temperature gradients.

### 3.3 TransmissionType & ConnectionType

**`TransmissionType`** (`common/lib/transmitter/TransmissionType.java`)
- Enum: `ENERGY`, `FLUID`, `GAS`, `INFUSION`, `PIGMENT`, `SLURRY`, `HEAT`, `ITEM`
- Each has a `Supplier<Capability<?>>` for its corresponding Forge capability
- Used for configurator interaction — setting which sides accept what

**`ConnectionType`** (`common/lib/transmitter/ConnectionType.java`)
- `NONE`, `NORMAL`, `PUSH`, `PULL` — per-side connection mode
- `NORMAL`: bi-directional
- `PUSH`: only output to that side (extract from network)
- `PULL`: only input from that side (insert into network)

### 3.4 Acceptor Cache Optimization

**`NetworkAcceptorCache`** and specific caches like `EnergyAcceptorCache`:
- Caches which sides of which blocks provide which capabilities
- Updated incrementally as transmitters are added/removed
- Avoids re-scanning every tick

**`BoxedChemicalAcceptorCache`**: For gases/infuse/pigment/slurry — wraps the chemical handler lookup.

### 3.5 Design Insights

- **Network-level ticking**: Transmitters don't individually tick — the **network** ticks as a unit. This is O(networks) not O(cables).
- **Self-referential generics**: The CRTP-like pattern on DynamicNetwork/Transmitter enables type-safe `getNetwork()` without casts
- **Buffer in transmitter, distribution in network**: Transmitters hold local buffers; networks handle cross-network distribution
- **Orphan tracking**: When network splits, orphan transmitters are stored temporarily, then re-registered to find new networks
- **Transmitter model data**: Each transmitter stores `TransmitterModelData` (which sides have connections) for rendering
- **Upgrade system**: `TransmitterUpgradeData` subclasses persist upgradeable state when replacing lower-tier transmitters

---

## 4. Custom Recipe System

### 4.1 Recipe Type Architecture

Mekanism uses a **dual-layer recipe system**:

#### Layer 1: API Recipe Classes (`api/recipes/`)
Each recipe type is an abstract class extending `MekanismRecipe`:
```java
public abstract class MekanismRecipe implements Recipe<IgnoredIInventory> {
    private final ResourceLocation id;
    public abstract void write(FriendlyByteBuf buffer);
    public abstract boolean isIncomplete();
}
```

Key base classes:
- `ItemStackToChemicalRecipe<C,S>` — Item → Gas/Infusion/Slurry/Pigment
- `ItemStackChemicalToItemStackRecipe<C,S>` — Item+Chemical → Item
- `ChemicalChemicalToChemicalRecipe<C,S>` — Chemical+Chemical → Chemical
- `ItemStackToItemStackRecipe` — Item → Item (crushing, smelting, etc.)
- `FluidToFluidRecipe` — Fluid → Fluid (rotary condensentrator)
- `CombinerRecipe` — Item+Item → Item
- `SawmillRecipe` — Item → Item (+ secondary chance output)

Recipes also implement functional interfaces:
```java
public abstract class ItemStackToChemicalRecipe<C,S> extends MekanismRecipe
    implements Predicate<@NotNull ItemStack>
```
This means recipes themselves act as predicates for matching.

#### Layer 2: Recipe Serializers (`api/recipes/serializers/`)
- Each recipe type has a Forge `RecipeSerializer` that reads/writes from JSON and network
- JSON format uses Mekanism's custom `ItemStackIngredient`, `ChemicalStackIngredient`, `FluidStackIngredient`

### 4.2 MekanismRecipeType: The Glue

**`MekanismRecipeType<RECIPE, INPUT_CACHE>`** (`common/recipe/MekanismRecipeType.java`)
- Extends `RecipeType<RECIPE>` and `IMekanismRecipeTypeProvider<RECIPE, INPUT_CACHE>`
- Holds the recipe type's **input cache** instance — the type-safe recipe lookup system
- `findAnyRecipe(...)` methods → delegate to the `INPUT_CACHE` for fast lookup
- Creates recipes lazily: `createCachedRecipe(RECIPE, ...)` → uses the cache's `createCachedRecipe` lambdas
- Builds `NonNullList<ItemStack>` for JEI/EMI display from `getExampleInputs()` / `getExampleOutputs()`
- Registered via `RecipeTypeDeferredRegister` which is a specialized `DeferredRegister<RecipeType<?>>`

### 4.3 Recipe Caching System (Clever Performance Pattern)

The recipe cache system is a **multi-layered index** that avoids linear scanning:

#### 4.3.1 `IInputRecipeCache` Hierarchy

```
IInputRecipeCache (marker)
├── AbstractInputRecipeCache<RECIPE>
│   ├── SingleInputRecipeCache<INPUT, INGREDIENT, RECIPE, CACHE>
│   │   └── InputRecipeCache.SingleItem / .SingleFluid / .SingleChemical
│   ├── DoubleInputRecipeCache<A, IA, B, IB, RECIPE, CA, CB>
│   │   ├── InputRecipeCache.DoubleItem
│   │   ├── InputRecipeCache.ItemChemical
│   │   ├── InputRecipeCache.FluidChemical
│   │   └── DoubleSameInputRecipeCache (both inputs same type)
│   ├── EitherSideInputRecipeCache (order-independent double chemical)
│   └── TripleInputRecipeCache<A,IA,B,IB,C,IC,RECIPE,CA,CB,CC>
│       └── InputRecipeCache.ItemFluidChemical
└── RotaryInputRecipeCache (special fluid↔gas conversion)
```

#### 4.3.2 Input Caches (the innermost index)

Three type-specific cache implementations:
- **`ItemInputCache<RECIPE>`**: Maps `Item` → `Set<RECIPE>` using `ItemStackIngredient` mapping
- **`FluidInputCache<RECIPE>`**: Maps `Fluid` → `Set<RECIPE>` using `FluidStackIngredient`
- **`ChemicalInputCache<C,S,RECIPE>`**: Maps `Chemical` → `Set<RECIPE>` using `ChemicalStackIngredient`

These caches build an inverted index: for each possible input type, store the set of recipes that accept it. Then, actual lookup filters by count requirements.

#### 4.3.3 `InputIngredient` System

Mekanism's ingredient system (`api/recipes/ingredients/InputIngredient`) supports:
- **Tag-based ingredients**: match any item/fluid/chemical in a tag
- **Stack-based ingredients**: exact match
- **Multi-ingredients**: match one of several options
- **Count requirements**: min, max amounts

The cache maps from **concrete types** (items in tags expanded) → recipes, enabling O(1) first-filter lookup.

#### 4.3.4 CachedRecipe Execution Cycle

```java
public abstract class CachedRecipe<RECIPE extends MekanismRecipe> {
    protected final RECIPE recipe;
    private int operatingTicks;

    // Builder pattern for configuration
    public CachedRecipe<RECIPE> setEnergyRequirements(...)
    public CachedRecipe<RECIPE> setCanHolderFunction(BooleanSupplier)
    public CachedRecipe<RECIPE> setRequiredTicks(IntSupplier)
    public CachedRecipe<RECIPE> setOnFinish(Runnable)

    // Called each tick:
    public CachedRecipe.ProcessResult process() {
        // 1. Check canHolderFunction
        // 2. calculateOperationsThisTick(OperationTracker)
        //    - checks energy, checks inputs via isInputValid()
        //    - builds error set
        // 3. If operations > 0: increment operatingTicks
        // 4. If operatingTicks >= requiredTicks:
        //    - finishProcessing(operations) → consume inputs, produce outputs
        //    - onFinish.run()
        //    - reset operatingTicks
        // 5. Return ProcessResult (DID_SOMETHING, DID_NOTHING, etc.)
    }
}
```

The `OperationTracker` is the key object — it accumulates:
- `currentMax`: max operations possible (from energy + input constraints)
- `errors`: set of `RecipeError` (NOT_ENOUGH_ENERGY, NOT_ENOUGH_INPUT, NOT_ENOUGH_OUTPUT_SPACE, etc.)
- `checkAll`: flag for whether to collect all errors (expensive, only when GUI open) or short-circuit

### 4.4 Recipe Lookup Handlers (Tile Integration)

```java
public interface IRecipeLookupHandler<RECIPE extends MekanismRecipe> {
    IMekanismRecipeTypeProvider<RECIPE, ?> getRecipeType();
    RECIPE getRecipe(int cacheIndex);
    CachedRecipe<RECIPE> createNewCachedRecipe(RECIPE recipe, int cacheIndex);
}
```

Tiles implement specialized sub-interfaces:
- `ISingleRecipeLookupHandler<INPUT, RECIPE, INPUT_CACHE>`
- `IDoubleRecipeLookupHandler<INPUT_A, INPUT_B, RECIPE, INPUT_CACHE>`
- `ITripleRecipeLookupHandler<...>`
- `IEitherSideRecipeLookupHandler<...>`

These provide `getInputA()`, `getInputB()` methods and call the recipe cache's `findFirstRecipe()` with those inputs.

### 4.5 Client-Side Cache Invalidation

`MekanismRecipeType.clearCache()` is called from:
- `MekanismClient.reset()` — on leaving world
- `RecipesUpdatedEvent` — when server sends new recipes
- Reload listeners

The cache is a `List<RECIPE>` per recipe type, lazily populated on first access from `RecipeManager`.

### 4.6 Design Insights

- **Recipes ARE predicates**: `itemStackToGasRecipe.test(itemStack)` — clean, functional approach
- **Input caching is the performance hack**: Without it, each tick would iterate all recipes linearly. With it, only recipes matching the concrete input type are checked, and count validation is cheap.
- **CachedRecipe builder pattern**: `setEnergyRequirements().setRequiredTicks().setOnFinish()` — flexible, self-documenting
- **Recipe error collection is expensive**: Only done when a player has the machine GUI open (checkAll flag)
- **MekanismRecipeType is both RecipeType and provider**: A single object is both the registry entry and the accessor, no separate lookup
- **IgnoredIInventory**: Vanilla Recipe requires `Container` — Mekanism uses a no-op implementation because their recipe matching doesn't use vanilla inventory

---

## 5. Networking Architecture

### 5.1 Packet Handler Hierarchy

```
Mekanism registers **seven custom registries** through Forge — not datapack registries, but proper `IForgeRegistry` instances:
└── PacketHandler (main mod)
    └── (generators have their own GeneratorPacketHandler)
```

**`BasePacketHandler`** (`common/network/BasePacketHandler.java`)
- Creates `SimpleChannel` via `NetworkRegistry.ChannelBuilder`
- `createChannel(ResourceLocation, String version)` — standard Forge channel setup with protocol version
- Provides `registerClientToServer(Class<P>, Function<FriendlyByteBuf, P>)` and `registerServerToClient()`
- Convenience methods:
  - `sendToAll(IMekanismPacket)` — broadcast
  - `sendTo(PacketDistributor.PacketTarget, IMekanismPacket)` — custom
  - `sendToServer(IMekanismPacket)` — to server
  - `sendToAllTracking(BlockEntity, IMekanismPacket)` — chunk tracking range
  - `sendToAllTracking(LevelChunk, IMekanismPacket)`
  - `sendToAllTrackingAndPlayer(BlockEntity, IMekanismPacket, ServerPlayer)` — includes the specified player

**`IMekanismPacket`** interface:
```java
public interface IMekanismPacket {
    void handle(NetworkEvent.Context context);
    void encode(FriendlyByteBuf buffer);
    
    static <PACKET extends IMekanismPacket> void handle(PACKET message, Supplier<NetworkEvent.Context> ctx) {
        NetworkEvent.Context context = ctx.get();
        context.enqueueWork(() -> message.handle(context));
        context.setPacketHandled(true);
    }
}
```

### 5.2 Packet Categories

**Client → Server (26 packet types):**
- `PacketConfigurationUpdate` — side config changes
- `PacketGuiButtonPress` / `PacketGuiInteract` — GUI interaction
- `PacketGuiSetEnergy` / `PacketGuiSetFrequency` — GUI data
- `PacketKey` — keybind state
- `PacketModeChange` / `PacketRadialModeChange` — tool/mode switching
- `PacketNewFilter` / `PacketEditFilter` — filter management
- `PacketSecurityMode` / `PacketAddTrusted` — security
- `PacketGearStateUpdate` / `PacketUpdateModuleSettings` / `PacketRemoveModule` — MekaSuit modules
- `PacketOpenGui` — open specific GUIs
- `PacketRobit` — Robit pet commands
- `PacketQIO*` — QIO storage system interactions
- `PacketPortableTeleporterTeleport`
- `PacketWindowSelect` / `PacketDropperUse`
- `PacketQIOClearCraftingWindow` / `PacketQIOFillCraftingWindow` / `PacketQIOItemViewerSlotInteract`

**Server → Client (12 packet types):**
- `PacketUpdateTile` — sync tile entity data (side config, redstone mode, etc.)
- `PacketUpdateContainer` — sync container state (progress, energy, inventory)
- `PacketTransmitterUpdate` — transmitter network state
- `PacketTransporterUpdate` — transporter (Logistical Transporter) state
- `PacketSecurityUpdate` — security data
- `PacketPlayerData` — player-specific data (like QIO frequency)
- `PacketRadiationData` — radiation levels
- `PacketLaserHitBlock` / `PacketLightningRender` / `PacketPortalFX` — visual effects
- `PacketQIOItemViewerGuiSync` — QIO GUI state sync
- `PacketResetPlayerClient` — reset player state on dimension change
- `PacketShowModeChange`

### 5.3 Sync Architecture for Containers

Mekanism uses a **dynamic sync system** for containers:
- `SyncMapper` — annotation-based sync data collection
- `@ContainerSync` annotation — marks fields that should sync
- `ISyncableData` interface — typed sync entries (`SyncableBoolean`, `SyncableInt`, etc.)
- Containers auto-collect sync entries from annotated fields

### 5.4 Design Insights

- **Static decode factory**: `PacketAddTrusted::decode` — method references, no reflection
- **Handle on worker thread**: `context.enqueueWork(() -> message.handle(context))` — packet processing happens off the network thread
- **Single interface, simple contract**: `encode()` + `handle()` — no boilerplate
- **Targeted broadcasting**: `sendToAllTracking` for tile updates, `sendToAll` for world events
- **Transmitter updates are separate**: `PacketTransmitterUpdate` syncs transmitter network data (buffer contents, connection states) only to players tracking the chunk

---

## 6. Rendering

### 6.1 Transmitter Rendering: Custom OBJ Model Pipeline

Mekanism uses a **custom OBJ loader** for transmitter (pipe/cable) models:

**`TransmitterModel`** (`client/model/obj/TransmitterModel.java`)
- A Forge `UnbakedModel` implementation
- Reads a custom JSON model format that references an OBJ file
- `TransmitterModelConfiguration` — custom `IGeometryBakingContext` that handles visibility groups

**`TransmitterBakedModel`** (`client/render/obj/TransmitterBakedModel.java`)
- The baked output
- Implements `BakedModel`, handles quads for each connection side
- Uses `ModelData` to determine which sides have connections (from `TransmitterModelData`)
- The key approach: **bake the full model once, then selectively render quads based on ModelData**

**`TransmitterModelData`** (`client/model/data/TransmitterModelData.java`)
- A `ModelData` container holding side connection states
- Updated from tile entity via `TileEntityTransmitter.getModelData()`

**`RenderTransmitterBase<TRANSMITTER extends TileEntityTransmitter>`**
- Base block entity renderer for all transmitters
- `renderModel()`: gets baked quads from cache for visible parts, renders with side-specific icon
- Uses `QuadUtils` — custom quad manipulation library (`client/render/lib/Quad.java`, `QuadUtils.java`)
- **Content rendering**: The OBJ `transmitter_contents.obj` is loaded separately via `MekanismModelCache.TRANSMITTER_CONTENTS` and rendered for connected sides with the content color/texture

### 6.2 MekanismModelCache: Central Model Registry

**`MekanismModelCache`** (`client/model/MekanismModelCache.java`)
- Singleton loaded at bake time
- Pre-loads OBJ and JSON models for:
  - MekaSuit armor (`mekasuit.obj`, mekatool models)
  - Transmitter contents (`transmitter_contents.obj`)
  - Machine animated parts (blade, shaft, etc.)
  - QIO drive status models
  - Robit models (including custom skin models)
- `BaseModelCache` provides: `registerOBJ()`, `registerJSON()`, `registerJSONAndBake()`
- `onBake(BakingCompleted)` — post-processing after model bake
- Callbacks system: `reloadCallback(Runnable)` — code that needs to run after model reload

### 6.3 EnergyCube Model: Geometry-Based

**`EnergyCubeModelLoader`** (`client/model/energycube/EnergyCubeModelLoader.java`)
- Custom `GeometryLoader` that generates cube model geometry
- `EnergyCubeGeometry` — builds face quads with tier-specific textures
- `EnergyCubeBakedModel` — applies energy level overlays (different textures for different fill levels)
- Models are generated programmatically, not loaded from OBJ/JSON

### 6.4 Custom Render Types

**`MekanismRenderType`** (`client/render/MekanismRenderType.java`)
- Defines custom `RenderType` instances:
  - `MEK_LIGHTNING` — for laser/lightning bolt rendering
  - `MEK_GUI_FADE` — GUI with greater depth test
  - `BLADE` — translucent blade rendering (liquifier, etc.)
  - `FLAME` — flame rendering for Fuelwood Heater
  - `MEKASUIT` — custom shader for MekaSuit armor
  - `SPS` — SPS multiblock rendering
  - `STANDARD`, `STANDARD_TRANSLUCENT_TARGET`, `ALARM`, `JETPACK_GLASS` — texture-based types
  - `NUTRITIONAL_PARTICLE` — custom particle rendering

### 6.5 Quad & Vertex Manipulation

Mekanism has a **custom quad manipulation system**:
**`Quad`** (`client/render/lib/Quad.java`)
- Wraps `BakedQuad` data
- `QuadTransformation` — rotate, translate, scale quads via `Matrix4f`
- `QuadUtils` — utility methods for quad manipulation
- `Vertex` — vertex-level operations

This is used extensively in transmitter rendering to combine OBJ geometry with dynamic textures.

### 6.6 Model Property Pipeline

`TileEntityTransmitter.getModelData()` returns `ModelData` with `TransmitterModelData` properties. The baked model reads these properties and only emits quads for connected sides. This is a **dynamic model data approach** rather than separate model variants — one baked model, runtime filtering.

### 6.7 Armor & Gear Rendering

- `MekaSuitArmor` — 34KB class handling all MekaSuit rendering
- `ICustomArmor` — interface for custom armor rendering
- `ISpecialGear` — mark gear for special rendering
- `MekanismArmorLayer` / `MekanismElytraLayer` — layer-based armor rendering
- `MekanismISTER` — `ItemStackTileEntityRenderer` for items that need block entity rendering in inventory
- `MekanismCurioRenderer` — Curios integration rendering

### 6.8 Design Insights

- **OBJ chosen over JSON for transmitters**: Allows partial rendering (only visible connection sides) from a single baked model
- **Model cache is a singleton**: Pre-loads all models at bake time, avoids repeated model loading
- **Separate model for contents**: `transmitter_contents.obj` renders independently for the inside-connection color/animation
- **Custom Vertex/Quad library**: Gives full control over baked quad manipulation — no dependency on other mods' APIs
- **RenderTypes memoized**: `Util.memoize(resourceLocation -> ...)` ensures RenderType instances are reused
- **ColorAtlas**: Custom texture atlas management for dynamic texture coloring (e.g., chemical colors in tanks/pipes)

---

## 7. Capability / LazyOptional Patterns

### 7.1 Capability Registration

```java
public class Capabilities {
    public static final Capability<IGasHandler> GAS_HANDLER = CapabilityManager.get(new CapabilityToken<>() {});
    public static final Capability<IInfusionHandler> INFUSION_HANDLER = ...;
    public static final Capability<IPigmentHandler> PIGMENT_HANDLER = ...;
    public static final Capability<ISlurryHandler> SLURRY_HANDLER = ...;
    public static final Capability<IHeatHandler> HEAT_HANDLER = ...;
    public static final Capability<IStrictEnergyHandler> STRICT_ENERGY = ...;
    public static final Capability<IConfigurable> CONFIGURABLE = ...;
    public static final Capability<IAlloyInteraction> ALLOY_INTERACTION = ...;
    public static final Capability<IConfigCardAccess> CONFIG_CARD = ...;
    public static final Capability<IEvaporationSolar> EVAPORATION_SOLAR = ...;
    public static final Capability<ILaserReceptor> LASER_RECEPTOR = ...;
    public static final Capability<ILaserDissipation> LASER_DISSIPATION = ...;
    public static final Capability<IRadiationShielding> RADIATION_SHIELDING = ...;
    public static final Capability<IRadiationEntity> RADIATION_ENTITY = ...;
    public static final Capability<IOwnerObject> OWNER_OBJECT = ...;
    public static final Capability<ISecurityObject> SECURITY_OBJECT = ...;
}
```

15 custom capabilities total. Each chemical type has its own handler capability.

### 7.2 Capability Resolver System

Mekanism uses a **resolver pattern** to handle `getCapability()`:

**`ICapabilityResolver`** (`common/capabilities/resolver/ICapabilityResolver.java`)
- `getSupportedCapabilities()` — list of supported caps
- `resolve(Capability<T>, Direction)` — returns `LazyOptional<T>` for the requested capability
- `invalidate(Capability<?>, Direction)` / `invalidateAll()` — capability invalidation

**`BasicCapabilityResolver`** (`common/capabilities/resolver/BasicCapabilityResolver.java`)
- Wraps a single supplier for one or more capabilities
- Factory methods:
  - `create(Capability, NonNullSupplier)` — basic, re-evaluates on each access
  - `persistent(Capability, NonNullSupplier)` — uses `NonNullLazy` to cache the value
  - `constant(Capability, T)` — always returns the same instance (common for `this`)
  - `security(ISecurityObject)` — registers both OWNER_OBJECT and SECURITY_OBJECT

**`BasicSidedCapabilityResolver`** — extends to add side-specific capability resolution.

**`CapabilityHandlerManager`** (`common/capabilities/resolver/manager/CapabilityHandlerManager.java`)
- Generic base that ties a **holder** (tank/container holder) to a capability via **proxies**
- Subclasses: `EnergyHandlerManager`, `FluidHandlerManager`, `ItemHandlerManager`, `HeatHandlerManager`, `ChemicalHandlerManager`

**`ChemicalHandlerManager`** (`common/capabilities/resolver/manager/ChemicalHandlerManager.java`)
- Generic: `ChemicalHandlerManager<CHEMICAL, STACK, TANK, HANDLER, SIDED_HANDLER>`
- Concrete subclasses: `GasHandlerManager`, `InfusionHandlerManager`, `PigmentHandlerManager`, `SlurryHandlerManager`
- Each creates a proxy handler that wraps the tank holder

### 7.3 Capability Proxy System

Proxy handlers wrap tank/container holders to expose capabilities on specific sides:

```java
// ProxyHandler base
public class ProxyHandler {
    @Nullable final Direction side;
    final boolean readOnly;
    final BooleanSupplier readOnlyInsert; // from IHolder
    final BooleanSupplier readOnlyExtract; // from IHolder
}
```

**`ProxyStrictEnergyHandler`**: Wraps `IEnergyContainerHolder`, implements `IStrictEnergyHandler`
**`ProxyFluidHandler`**: Wraps `IFluidTankHolder`, implements `IMekanismFluidHandler`
**`ProxyChemicalHandler.ProxyGasHandler`**: Wraps `IChemicalTankHolder<Gas, GasStack, IGasTank>`, implements `ISidedGasHandler`
(Similar for Infusion, Pigment, Slurry)
**`ProxyHeatHandler`**: Wraps `IHeatCapacitorHolder`, implements `IHeatHandler`
**`ProxyItemHandler`**: Wraps `IInventorySlotHolder`, implements `IItemHandler`

The proxy pattern: The holder provides the data containers; the proxy implements the Forge capability interface and delegates to the containers, applying side-based access rules.

### 7.4 Capability Holder System

Holders own the actual capability data and control side access:

```java
IHolder {
    boolean canInsert(@Nullable Direction side);
    boolean canExtract(@Nullable Direction side);
}
```

**`ConfigHolder`** extends `BasicHolder` — adds side config support (which sides allow insert/extract)
**`ProxiedHolder`** — wraps another holder, useful for multiblock delegation
**`QuantumEntangloporterConfigHolder`** — special holder for Quantum Entangloporter

Specialized holders:
- `IInventorySlotHolder` / `InventorySlotHolder` / `ConfigInventorySlotHolder`
- `IChemicalTankHolder<C,S,T>` / `ChemicalTankHolder` / `ConfigChemicalTankHolder`
- `IEnergyContainerHolder` / `EnergyContainerHolder` / `ConfigEnergyContainerHolder`
- `IFluidTankHolder` / `FluidTankHolder` / `ConfigFluidTankHolder`
- `IHeatCapacitorHolder` / `HeatCapacitorHolder` / `ConfigHeatCapacitorHolder`

### 7.5 TileEntityMekanism Integration

`TileEntityMekanism` implements ALL handler interfaces directly:
```java
public abstract class TileEntityMekanism extends CapabilityTileEntity implements
    IFrequencyHandler, ITileDirectional, IConfigCardAccess, ITileActive, ITileSound,
    ITileRedstone, ISecurityTile, IMekanismInventory, ISustainedInventory, ITileUpgradable,
    ITierUpgradable, IComparatorSupport, ITrackableContainer, IMekanismFluidHandler,
    IMekanismStrictEnergyHandler, ITileHeatHandler, IGasTile, IInfusionTile, IPigmentTile,
    ISlurryTile, IComputerTile, ITileRadioactive, Nameable
```

Each handler interface is implemented via **composition**: the tile has fields like `currentEnergy`, `currentFluid`, `currentGas`, etc., and the interface methods delegate to those fields.

For multiblock tiles: the capability is resolved by checking if the tile is in a formed multiblock, and if so, delegating to the `MultiblockData`.

### 7.6 LazyOptional Pattern

Mekanism uses `LazyOptional` with the resolver system:
1. Resolvers create/cache `LazyOptional` instances
2. `invalidateAll()` is called when the block entity is removed or the multiblock reforms
3. Re-creation happens lazily on next `resolve()` call

The `NonNulLazy` supplier wrapping ensures the actual capability object is created only once and cached.

### 7.7 Design Insights

- **Resolver pattern isolates capability logic**: Tiles don't manually manage LazyOptional — resolvers handle caching, invalidation, and creation
- **Proxy separation**: The data (tanks, containers) is separate from the capability API implementation (proxies)
- **ConfigHolder integrates side config**: Side configuration (enabled/disabled input/output per side) is built into the holder/proxy system, not bolted on
- **Multiblock delegation is transparent**: `ProxiedHolder` and specific multiblock holders forward to `MultiblockData` capabilities
- **Each chemical type has separate capability**: Gas ≠ Infusion ≠ Slurry ≠ Pigment — no shared "chemical" capability, each is independent

---

## 8. Config System

### 8.1 Config Structure

Mekanism splits configuration across **eight config files**:

```java
public class MekanismConfig {
    public static final ClientConfig client;
    public static final CommonConfig common;
    public static final GeneralConfig general;
    public static final GearConfig gear;
    public static final StorageConfig storage;
    public static final TierConfig tiers;
    public static final UsageConfig usage;
    public static final WorldConfig world;
}
```

Each config class extends `BaseMekanismConfig` which implements `IMekanismConfig`:
```java
public abstract class BaseMekanismConfig implements IMekanismConfig {
    private final List<CachedValue<?>> cachedConfigValues = new ArrayList<>();
    public void clearCache(boolean unloading) { /* iterate and clear */ }
    public void addCachedValue(CachedValue<?> configValue) { cachedConfigValues.add(...); }
}
```

### 8.2 Cached Config Values

Mekanism uses a **typed cached value system** to avoid repeated config lookups and ensure thread safety:

```
CachedValue<T> (abstract)
├── CachedBooleanValue
├── CachedByteValue / CachedShortValue / CachedIntValue / CachedLongValue
├── CachedFloatValue / CachedDoubleValue
├── CachedFloatingLongValue
├── CachedEnumValue<T extends Enum<T>>
├── CachedResolvableConfigValue<T,V> (for server-synced values)
├── CachedResourceLocationListValue
├── CachedMapConfigValue
├── CachedOredictionificatorConfigValue
└── CachedRL2FloatMapConfigValue
```

Each `CachedValue`:
- Wraps a Forge `ConfigValue<T>`
- **Caches the resolved value on server start**
- `clearCache(boolean unloading)`: clears the cached value if not unloading (for reload support)
- `get()`: returns the cached value (or re-resolves if cache is stale)

**`CachedFloatingLongValue`** — special handling: converts numeric config into `FloatingLong` for energy values.

**`CachedResolvableConfigValue`** — values that can be resolved differently server-side vs client (e.g., when server overrides client settings).

### 8.3 TierConfig Pattern

Tier-based configuration uses a structured approach:
```java
// Config file structure:
public class TierConfig extends BaseMekanismConfig {
    // Each tier value is a CachedFloatingLongValue or CachedIntValue
    // e.g., EnergyCubeTier config: capacity, maxOutput per tier
    
    public final CachedFloatingLongValue basicEnergyCubeCapacity;
    public final CachedFloatingLongValue advancedEnergyCubeCapacity;
    // ...etc.
}
```

Actual tier objects (`EnergyCubeTier`, `CableTier`, etc.) reference config values for their properties.

### 8.4 GearConfig: Module-Based Equipment Config

**`GearConfig`** (`common/config/GearConfig.java`, 31.9KB)
- Massive config class for all MekaSuit/MekaTool module settings
- Each module has its own inner class with config values (energy usage, damage, range, etc.)
- Uses a **config listener system** (`common/config/listener/`) for GearConfig to handle value changes

### 8.5 WorldGen Config

**`WorldConfig`** uses custom config types:
- `ConfigurableConstantInt` / `ConfigurableUniformInt` — typed integer providers for worldgen
- `ConfigurableHeightProvider` / `ConfigurableHeightRange` / `ConfigurableVerticalAnchor` — height-based config
- `DisableableFeaturePlacement` — feature placement that can be fully disabled via config
- `ResizableDiskConfig` / `ResizableOreFeature` — ore generation that's config-tunable

### 8.6 Config Registration

```java
MekanismConfigHelper.registerConfig(modContainer, client);    // client-only
MekanismConfigHelper.registerConfig(modContainer, common);     // common (synced)
MekanismConfigHelper.registerConfig(modContainer, general);    // general
// ... rest are common
```

`MekanismModConfig` wraps Forge's `ModConfig.Type`:
```java
public class MekanismModConfig {
    public static MekanismModConfig create(ModConfig.Type type, ForgeConfigSpec spec, ModContainer modContainer, String fileName) {
        return new MekanismModConfig(type, spec, modContainer, fileName);
    }
}
```

### 8.7 Config Watch/Reload

- `onConfigLoad(ModConfigEvent.Loading)`: clears all caches
- `onConfigLoad(ModConfigEvent.Reloading)`: clears all caches with `unloading=false`
- Each `CachedValue` re-resolves on next `get()` after cache invalidation

### 8.8 Design Insights

- **Typed cached values**: Avoid casting/parsing at access time — the cache holds the native type
- **CachedFloatingLong**: Energy values stored as config doubles, cached as `FloatingLong` — no repeated conversion
- **Cache invalidation on reload**: Supports `/mekanism reload` or Forge config reload without restart
- **Tier config is flat**: Each tier has its own config field — no maps or dynamic lookups, just hard-referenced fields
- **GearConfig is huge but structured**: Inner config classes per module keep it manageable
- **WorldGen config uses codec-like config objects**: `ConfigurableHeightProvider` etc. — named, typed, configurable

---

## Summary: Mekanism's Engineering Philosophy

1. **Composition over inheritance (but strategic inheritance where it counts)**: Tile entities compose `ITileComponent` instances (Config, Ejector, Upgrade, Security, ChunkLoader) rather than inheriting them. But `TileEntityMekanism` provides the inherited capability surface.

2. **Type-safe generics everywhere**: The transmitter network hierarchy uses self-referential generics (`NETWORK extends DynamicNetwork<A, NETWORK, TRANSMITTER>`) to eliminate casts. The chemical system uses `Chemical<CHEMICAL extends Chemical<CHEMICAL>>`.

3. **API is procedural, implementations are data**: API classes define behavior interfaces; implementations define data (FloatingLong, ChemicalStack, etc.). This clean separation enables extensibility.

4. **Pre-computation and caching aggressively**: Recipe input caches, model data caches, multiblock structure pre-computation, config value caching — all avoid repeated work at tick time.

5. **Custom Forge registries for domain concepts**: Rather than tagging fluids or using NBT-based approaches, Mekanism registers Gas, Slurry, InfuseType, Pigment, and ModuleData as first-class Forge registries.

6. **Network ticking, not tile ticking**: Transmitter networks are ticked as units by `CommonWorldTickHandler`, not per-tile — O(networks) instead of O(cables).

7. **Builder + functional composition for recipes**: `CachedRecipe` uses a builder pattern with lambda suppliers for energy, ticks, inputs — assembles behavior from functions.

8. **Capability isolation through resolver/proxy/holder triple**: Data (holders) ≠ API (proxies) ≠ lifecycle (resolvers) — three separate concerns, cleanly divided.
