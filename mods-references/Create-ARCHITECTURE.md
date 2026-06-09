# Create Mod — Architecture Analysis (Forge 1.20.1)

## 1. Kinetic/Rotational Power Transmission System

### Core Model: Speed + Stress
Create models mechanical power with two scalar values: **speed** (RPM) and **stress** (SU, stress units). Every kinetic component is a node in a dynamically recomputed graph.

```
Speed × Stress Impact = Stress consumed
Speed × Stress Capacity = Stress provided
```

When `totalStress > totalCapacity → overStressed = true → speed = 0` (network stalls).

### KineticBlockEntity (base/kinetic/KineticBlockEntity.java, 625 lines)
The central abstract class that all kinetic block entities extend. Key design:

- **Network membership**: `Long network` — a world-unique network ID. `BlockPos source` — pointer to the BE that generates speed for this component.
- **Speed propagation**: BEs don't recompute speed themselves. `RotationPropagator.handleAdded()` traverses the graph from a generator outward, computing speed for each node based on mechanical connections.
- **Lazy recalculation**: `networkDirty = true` triggers `updateNetwork()` on the next tick, not immediately. This batches changes.
- **Validation**: A configurable periodic check (`kineticValidationFrequency`, default 60 ticks) verifies sources still exist and are generating power.
- **Flicker prevention**: `flickerTally` provides a grace period after speed/direction changes to prevent audio/visual flickering.
- **Two-phase stress**: `calculateStressApplied()` (consumer side: how much stress this block adds) and `calculateAddedStressCapacity()` (generator side: how much capacity this block provides). Both multiplied by `|speed|` in the network.
- **Custom propagation hooks**: `propagateRotationTo()` (return ratio multiplier for custom connections), `isCustomConnection()`, `addPropagationLocations()` (for diagonal/chain drive connections).

### RotationPropagator (content/kinetics/RotationPropagator.java)
The BFS graph traversal engine. Walking from a generator:

1. `handleAdded(BE)` → `propagateNewSource(BE)` — BFS from the source outward, computing speed for reachable neighbors.
2. `handleRemoved(BE)` → `propagateMissingSource(BE)` — When a component breaks, BFS outward clearing source references, then each disconnected segment checks if it contains a generator. If yes, re-propagates from that generator. If no, all members stall to 0.
3. **Connection rules encoded as static methods**: `getRotationSpeedModifier()` checks shaft alignment, cogwheel meshing (large→small ratios), gearbox axis transforms, speed controller orientation, chain drives. Returns `0` if not connected.
4. **Large-to-small cog ratio**: `isLargeToSmallCog()` → ratio = 2.0× speed increase.
5. **Axis modifiers**: `getAxisModifier()` determines speed sign based on shaft axis direction.

### KineticNetwork (content/kinetics/KineticNetwork.java)
A per-world network graph stored in `TorquePropagator.networks: Map<LevelAccessor, Map<Long, KineticNetwork>>`.

- `sources: Map<KBE, Float>` — generators and their base capacities
- `members: Map<KBE, Float>` — consumers and their base stress impacts
- At capacity calculation: `actual = baseValue × |speed|`
- Supports unloading: `unloadedCapacity`/`unloadedStress` track members in unloaded chunks, preventing false overstress.

### GeneratingKineticBlockEntity vs KineticBlockEntity
- **Consumers** (`KineticBlockEntity`): `getGeneratedSpeed() = 0`, `isSource() = false`. Get speed from network.
- **Generators** (`GeneratingKineticBlockEntity`): Override `getGeneratedSpeed()` to return actual RPM. On tick, call `updateGeneratedRotation()` → `applyNewSpeed()` which notifies the network of capacity changes.
- Network ID for generators = `worldPosition.asLong()` — the anchor block pos becomes the network ID. Consumers adopt the generator's network ID.

### Stress Configuration System (CStress + BlockStressValues)
Two-layer config:
1. **Default values** set via Registrate builder transformers: `CStress.setImpact(4.0)`, `CStress.setCapacity(512.0)`. These store resource-location→value in `DEFAULT_IMPACTS`/`DEFAULT_CAPACITIES`.
2. **Runtime override** via config file (`stressValues.v2` section). `BlockStressValues.IMPACTS` and `CAPACITIES` are `SimpleRegistry<Block, DoubleSupplier>` — the config wires in providers at init time.

This means server operators can adjust stress values without touching code, and addon developers register their blocks with `.transform(CStress.setCapacity(x))`.

### Speed Levels (IRotate.SpeedLevel)
Four tiers: NONE(0), SLOW(10 rpm, green), MEDIUM(20 rpm, blue), FAST(30 rpm, magenta). Components declare minimum required speed level. Displayed in goggles tooltip.

---

## 2. Contraption System (Moving Structures)

This is Create's most architecturally unique subsystem. Contraptions are **world structures that become mobile entities**, carrying their blocks, block entities, inventories, and block behaviors with them.

### Core Abstraction: Contraption (content/contraptions/Contraption.java, 1597 lines)
Abstract class representing a movable structure assembled from world blocks. Subtypes:
- `PistonContraption` — moved by mechanical pistons (linear)
- `PulleyContraption` — moved by rope pulleys (vertical)
- `BearingContraption` — rotated by bearings (windmill, mechanical, clockwork)
- `GantryContraption` — moved along gantry shafts
- `MountedContraption` — minecart-based
- `ElevatorContraption` — elevator pulley
- `StabilizedContraption` — sub-contraptions attached to moving bearings

### Assembly Algorithm: BFS Block Capture
`searchMovedStructure()` uses a frontier-based BFS with 100,000 block limit:

1. Start at anchor block.
2. For each block: check `movementAllowed()`, handle special blocks (chassis, stickers, slime, super glue, pistons, pulleys, bearings).
3. Expand frontier via: slime block stickiness, super glue entities, chassis ranges, piston pole chains, sticky piston heads, chest double-halves, bogey sticky surfaces.
4. `capture(world, pos)` → saves `BlockState + BlockEntity NBT` into `StructureBlockInfo`. Positions are stored as **local** (relative to anchor).
5. Block entities are fully serialized (including inventories, tank contents, etc.) — NBT is saved via `saveWithFullMetadata()`.

### Block Movement Checks API (api/contraption/BlockMovementChecks.java)
Plugin architecture for mod compatibility:
- `MovementNecessaryCheck` — should this block be moved? (air, fluids → false)
- `MovementAllowedCheck` — CAN this block be moved? (obsidian, spawners → configurable)
- `BrittleCheck` — will this block break on movement? (torches, crops → true)
- `AttachedCheck` — is block attached to a face? (levers, buttons)
- `NotSupportiveCheck` — does block support contraption against gravity?

All checks are `SimpleRegistry`-based, registration is thread-safe, and checks iterate in reverse-registration order (newest overrides oldest).

### Entity: AbstractContraptionEntity (931 lines)
The actual Minecraft `Entity` subclass. Holds a `Contraption` reference. Key responsibilities:

- **Collision**: Delegates to `ContraptionCollider.collideEntities()` each tick. Uses `OrientedBB` (oriented bounding boxes) and `ContinuousOBBCollider` for swept collision detection.
- **Movement**: Subclasses (`OrientedContraptionEntity`, `TranslatingContraption`, `ControlledContraptionEntity`) implement specific motion patterns.
- **Block interaction**: `ContraptionHandlerClient.rightClickingOnContraptionsGetsHandledLocally()` — ray-traces against contraption blocks on the client, sends `ContraptionInteractionPacket` to server.
- **Seat system**: Passengers stored in `seatMapping: Map<UUID, Integer>`.
- **Stale ticks**: After disassembly, blocks may briefly disappear — `staleTicks = 3` keeps the entity alive to cover the gap.

### Mounted Storage System
The most sophisticated contraption subsystem. When blocks are captured, inventories are converted to `MountedItemStorage`/`MountedFluidStorage` interfaces that operate independent of world position.

- `MountedStorageManager` — central coordinator. During assembly: builds `itemsBuilder`/`fluidsBuilder` maps. On `initialize()`: freezes them into `ImmutableMap`s.
- `MountedItemStorage` extends `IItemHandlerModifiable` — it IS the item handler during movement. When the contraption stops and disassembles, `unmount()` writes back to the placed block entity.
- `MountedItemStorageType` — registry system linking block types to storage providers. Allows external blocks to mount their inventories.
- **Synced storage**: `SyncedMountedStorage` marks dirty inventories that need client sync. `MountedStorageSyncPacket` sends diffs.
- **Fallback system**: If no specific storage type exists, `FallbackMountedStorage` wraps a generic `ItemStackHandler` — positions that had inventories in-world still work during movement.
- **Creative crate integration**: `hasUniversalCreativeCrate` flag signals all items in the contraption are free.

### Actors / Movement Behaviours
Blocks that perform actions while moving:

- `MovementBehaviour` — registered per-block via `SimpleRegistry`. Defines `tick()`, `visitNewPosition()`, `stop()`, `createVisual()` (for Flywheel rendering).
- `MovingInteractionBehaviour` — handles player right-clicks on moving blocks.
- Built-in actors: drills (break blocks), saws (cut trees, craft), harvesters (crop farming), ploughs (till soil), rollers (pave paths), deployers (use items, place blocks), portable storage interfaces, train controls, seats, bells, campfires.

### ContraptionCollider (800 lines)
Swept collision detection between the moving contraption and all entities in its bounding box:

1. Transforms entity position/motion to **local space** via rotation matrix.
2. Uses `simplifiedEntityColliders` (optimized compound AABBs, computed off-thread via `CompletableFuture`) or falls back to individual block VoxelShapes.
3. `ContinuousOBBCollider` computes separation manifold for each entity-OBB pair.
4. Two-pass: horizontal then vertical — resolves horizontal collisions first, then vertical. This handles Minecraft's step-up behavior correctly.
5. Client-side player safety: `safetyLock` mechanism prevents local player clipping.

### ContraptionWorld
A `WrappedLevel` that delegates `getBlockState()` to `contraption.getBlocks()`. Used for:
- Block entity tick contexts during movement
- Collision shape queries
- Rendering shim

---

## 3. Schematicannon / Printer System

### SchematicPrinter (content/schematics/SchematicPrinter.java)
Serializes printing progress and iterates through a loaded schematic:

- **Three stages**: `BLOCKS → DEFERRED_BLOCKS → ENTITIES`. Deferred blocks are those requiring neighbor updates (torches, redstone).
- **SchematicLevel**: A virtual `LevelAccessor` populated by `StructureTemplate.placeInWorld()`. The printer reads blockstates from this level.
- **Progress tracking**: `currentPos` iterates layer-by-layer through the schematic bounds.
- **Blueprint NBT**: Anchor position, rotation, and mirror stored on the schematic item. `SchematicItem.loadSchematic()` deserializes the `.nbt` structure file.
- **Placement predicates**: `shouldPlaceCurrent()` checks world state — replace mode (don't replace, replace solid, replace any), block equality.

### SchematicannonBlockEntity (885 lines)
Coordinates:
- **Inventory scanning**: Scans adjacent blocks for `IItemHandler` capabilities (chests, barrels, creative crates).
- **Material checklist**: `MaterialChecklist` tracks gathered vs required items.
- **Printer orchestration**: Each tick processes one block/entity from the printer, attempts placement, launches `LaunchedItem` (flying block visual) animations.
- **Fuel system**: Uses gunpowder stored in the internal inventory. `remainingFuel` decremented per operation.

---

## 4. Custom Rendering System (Flywheel Integration)

Create was the original developer of Flywheel, now a separate library (`dev.engine_room.flywheel`). The integration is deep.

### Visuals vs Renderers
Create has **dual rendering paths**:
- **Traditional BER** (`KineticBlockEntityRenderer`, `ContraptionEntityRenderer`): Used when Flywheel is unavailable or for certain blocks. Delegates to vanilla rendering.
- **Flywheel Instanced Rendering** (`*Visual` classes): High-performance GPU instancing. Each kinetic component has a corresponding `*Visual` class that generates an `InstancedModel` or `TransformedInstance`.

### ContraptionVisual (content/contraptions/render/ContraptionVisual.java)
The crown jewel of Create's rendering. Renders an entire moving contraption as a single Flywheel draw call:

1. **Structure**: `ClientContraption.getRenderedBlocks()` provides block positions + states. `ForgeBlockModelBuilder` bakes them into a single Flywheel `BakedModel` → single `TransformedInstance`.
2. **Children**: Each block entity in the contraption gets its own `BlockEntityVisual` instance (created via `VisualizerRegistry`).
3. **Actors**: `ActorVisual` instances for moving blocks with custom rendering (drills, saws, deployers, etc).
4. **Update cycle**: `beginFrame()` checks `structureVersion` and `childrenVersion` — only rebuilds when the contraption actually changed.
5. **Lighting**: Uses `ShaderLightVisual` with configurable `lightPaddingBlocks` to capture surrounding chunk light sections.
6. **Matrix embedding**: The entire contraption is rendered with a single translation+rotation matrix via `VisualEmbedding`, avoiding per-block matrix pushes.

### Flywheel Instance Hierarchy
- `RotatingInstance` / `SingleAxisRotatingVisual` — base for simple rotating components (shafts, cogs). Just rotates a single model around an axis.
- `OrientedRotatingVisual` — rotating components with directional orientation (bearings).
- `BracketedKineticBlockEntityVisual` — shaft/cogwheel with bracket rendering.
- `KineticEffectHandler` — client-side effect manager (rotation indicator particles, overstress effects).

### VirtualRenderWorld
A lightweight `BlockAndTintGetter` implementation for rendering contraption blocks. Used by actor visuals that need to query block states within the contraption (not the world).

---

## 5. Particle System

### AirFlowParticle (content/kinetics/fan/AirFlowParticle.java)
Custom translucent particle for fan air streams. Key design:
- Binds to an `IAirCurrentSource` (fan BE) for direction/speed queries
- `FanProcessingType` controls tint color based on what's being processed (haunting = red, splashing = blue, smelting = orange)
- Uses `SimpleAnimatedParticle` with 8-frame sprite sheet

### RotationIndicatorParticle / SteamJetParticle
- Rotation indicators show speed direction on shafts/cogs
- Steam jets emitted from steam engines based on boiler heat level
- Both use `ParticleRenderType.PARTICLE_SHEET_TRANSLUCENT`

---

## 6. Config System

### Hierarchical Config Structure
```
CServer
├── CKinetics
│   ├── CStress (per-block stress values)
│   ├── fan (encased fan settings)
│   └── contraptions (movement limits)
├── CFluids
├── CLogistics
├── CSchematics
├── CEquipment
├── CTrains
└── CRecipes
```

All config classes extend `ConfigBase` (from Catnip). Uses Forge's `ForgeConfigSpec.Builder` under the hood.

### Key Config Features
- **Per-block stress**: `CStress` stores `Map<ResourceLocation, ConfigValue<Double>>` — each block gets its own config entry. Versioned (`v2`) so defaults reset when the mod changes stress balancing.
- **Contraption limits**: `maxBlocksMoved`, `maxChassisRange`, `maxPistonPoles`, `maxRopeLength`.
- **Movement policies**: Per-block-type movement settings (obsidian, spawners, amethyst) configurable as MOVABLE/NO_PICKUP/UNMOVABLE.
- **Speed thresholds**: `mediumSpeed` (30 RPM), `fastSpeed` (100 RPM) control tooltip coloring and particle speeds.

---

## 7. Mixin Usage

Create's mixins are surgical and purposeful — **no core gameplay overrides**. They modify vanilla behavior only where Create's systems intersect with vanilla expectations.

### Common Mixins
| Mixin | Target | Purpose |
|---|---|---|
| `BlockMixin` | `Block.popResource()` | Captures block drops into deployer's fake-player context |
| `EntityMixin` | `Entity.canEnterPose()` | Cardboard armor crouch stealth |
| `PlayerMixin` | `Player.aiStep()` | Prevents contraption passengers from picking up items in massive hitbox |
| `ShulkerBoxBlockMixin` | `ShulkerBoxBlock` | Prevents shulker box stacking with backpack |
| `BeehiveBlockMixin` | `BeehiveBlock` | Ensures campfire under beehive on contraption counts |

### Client Mixins
| Mixin | Target | Purpose |
|---|---|---|
| `EntityContraptionInteractionMixin` | `Entity.move()` | **Critical**: Makes entities collide with contraption blocks as if real. Injects step sounds, sprint particles, and view bobbing for entities standing on moving contraptions |
| `LevelRendererMixin` | `LevelRenderer` | Multi-pos block destruction progress (for multi-block structures like crushing wheels) |
| `GameRendererMixin` | `GameRenderer` | Item frame map rendering (train schedule in item frames) |
| `CameraMixin` | `Camera` | Contraption camera smoothing |
| `HeavyBootsOnPlayerMixin` | `LivingEntity` | Diving boots sink effect |
| `HumanoidArmorLayerMixin` / `HumanoidModelMixin` | Vanilla armor rendering | Backtank/diving helmet custom armor layering |

### Accessor Mixins (24 total)
Widener/Accessor pattern — expose private vanilla fields without behavior change:
- `DispenserBlockAccessor` — get `DISPENSER_REGISTRY`
- `FallingBlockEntityAccessor` — access `fallDamageMax`, `cancelDrop`
- `LivingEntityAccessor` — `jumping`, `jumpDelay`
- `ServerLevelAccessor` — `entityManager`, `dragonParts`
- `SystemReportAccessor` — add entries to crash reports

### Mixin Plugin (`CreateMixinPlugin`)
Conditionally disables JourneyMap/Xaero's minimap mixins if those mods aren't loaded.

### Key Pattern: MixinExtras
Create heavily uses `com.llamalad7.mixinextras` (MixinExtras) library:
- `@WrapWithCondition` — conditionally suppress method calls (e.g., `Block.popResource`)
- `@ModifyExpressionValue` — replace method return values
- `@ModifyReturnValue` — post-process return values
- `@Local` — capture local variables in `@Inject` targets
- `@Unique` — add fields/methods without shadowing

---

## 8. Data-Driven Recipe System

### ProcessingRecipe Architecture
```
ProcessingRecipe<T extends Container> implements Recipe<T>
├── PressingRecipe
├── CuttingRecipe
├── MillingRecipe / CrushingRecipe
├── MixingRecipe / CompactingRecipe
├── DeployerApplicationRecipe / ItemApplicationRecipe
├── HauntingRecipe / SplashingRecipe
├── FanBlastingRecipe / FanSmokingRecipe / FanWashingRecipe
└── MechanicalCraftingRecipe (shaped crafting on crafter)
```

### ProcessingRecipeSerializer
Custom JSON serializer (NOT Codec-based — uses Gson). Reads JSON with mixed item/fluid ingredients:
```json
{
  "ingredients": [
    {"item": "minecraft:iron_ingot"},
    {"fluid": "minecraft:water", "amount": 250}
  ],
  "results": [
    {"item": "create:iron_sheet"},
    {"fluid": "create:potion", "amount": 250, "nbt": {...}}
  ],
  "processingTime": 200,
  "heatRequirement": "heated"
}
```

### ProcessingRecipeParams
Builder pattern for constructing recipes in code (datagen):
```java
new ProcessingRecipeBuilder<>(CuttingRecipe::new, id)
    .withItemIngredients(Ingredient.of(Items.OAK_LOG))
    .withItemOutputs(new ProcessingOutput(stack, chance))
    .duration(50)
    .build();
```

### ProcessingOutput
Weighted/chance-based output system. Each output has a `chance` (0-1) for random output rolling. Supports biome-dependent output variation.

### RecipeFinder / RecipeApplier
Utility classes for matching recipes against inventories at runtime. `RecipeFinder` collects available items, `RecipeApplier` handles recipe application (consuming inputs, producing outputs, applying chance-based results).

### IRecipeTypeInfo Pattern
Each recipe type registers via `IRecipeTypeInfo` — links `RecipeType`, `RecipeSerializer`, and JSON ID. Used by JEI plugin and datagen.

### MechanicalCraftingRecipe
Special shaped crafting recipe for the Mechanical Crafter. Uses a `RecipeGridHandler` that manages the connected crafter grid, handles item routing, and prevents dupes via `ConnectedInputHandler`.

---

## 9. Unique Architectural Patterns

### SimpleRegistry — Custom Lightweight Registry
Create avoids vanilla `Registry` for most internal registries. Instead uses `SimpleRegistry<K, V>`:
- `create()` — mutable, thread-safe
- `.register(key, value)` / `.registerProvider(provider)` (lazy fallback)
- `.get(key)` — single lookup
- Used for: `BlockStressValues.IMPACTS`, `MovementBehaviour.REGISTRY`, `MountedItemStorageType.REGISTRY`, `BoilerHeater.REGISTRY`, etc.

This is much lighter than vanilla registries (no synchronization, no datapack integration overhead). Combined with Registrate's `.onRegisterAfter()`, it creates a two-phase system: defaults registered at mod init, config overrides applied post-init.

### API / Implementation Split
Create maintains a clean package boundary:
- `com.simibubi.create.api.*` — public API interfaces, registries, extension points
- `com.simibubi.create.impl.*` — platform-specific implementations (Forge)
- `com.simibubi.create.content.*` — actual mod content
- `com.simibubi.create.foundation.*` — shared infrastructure
- `com.simibubi.create.infrastructure.*` — config, commands, datagen, worldgen

The API layer is designed for addon mods to depend on without pulling in all content classes. Examples:
- `api/contraption/storage/MountedItemStorage.java` — interface addons implement to make their blocks' inventories work on contraptions
- `api/contraption/BlockMovementChecks.java` — addons register movement rules for their blocks
- `api/behaviour/movement/MovementBehaviour.java` — addons register actor behaviors for their blocks
- `api/boiler/BoilerHeater.java` — addons register heat sources for steam boilers
- `api/stress/BlockStressValues.java` — addons register stress impact/capacity for their kinetic blocks

### Regritate Integration Pattern
Create builds on Registrate extensively:
```java
// AllBlocks.java
public static final BlockEntry<ShaftBlock> SHAFT = REGISTRATE.block("shaft", ShaftBlock::new)
    .initialProperties(() -> Blocks.OAK_PLANKS)
    .properties(p -> p.noOcclusion())
    .transform(axeOrPickaxe())
    .transform(CStress.setImpact(0))       // API: stress impact
    .onRegister(BlockStressValues.setGeneratorSpeed(0)) // API: generator RPM
    .blockstate(BlockStateGen.axisBlockProvider(true))
    .simpleItem()
    .register();
```

Each builder transformer wires the block into Create's internal registries at registration time.

### WrappedLevel / VirtualWorld
Create wraps `Level` instances extensively to provide isolated views:
- `ContraptionWorld` — contraption's block view (for collision/rendering)
- `SchematicLevel` — schematic's block view (for printer)
- `VirtualRenderWorld` — lightweight block access for actor rendering

### Single-axis Rotation Model
Every kinetic block uses `RotatedPillarKineticBlock` or `DirectionalKineticBlock` base classes that enforce axis-aligned rotation. The `IRotate.getRotationAxis(state)` method is the single source of truth for which axis a block rotates around. All rendering, propagation, and interaction derive from this.

### Contraption Click Handling
Right-clicking on a moving contraption is handled specially:
1. `ContraptionHandlerClient` intercepts client input
2. Ray-casts against ALL loaded contraption entities
3. Sends `ContraptionInteractionPacket` to server with contraption entity ID + local block pos
4. Server resolves: `MovementBehaviour` or `MovingInteractionBehaviour` handles the interaction
5. Fallback: `MountedItemStorage.handleInteraction()` for GUI opening

### Optimization Patterns
- **Off-thread collision optimization**: `simplifiedEntityColliders` computed asynchronously via `CompletableFuture.supplyAsync()`
- **Incremental validation**: Kinetics validated every N ticks, not every tick
- **Structure versioning**: Contraption visuals only rebuild when `structureVersion`/`childrenVersion` change
- **Section-based lighting**: ContraptionVisual only captures light from nearby chunk sections
- **WeakReference caching**: `ContraptionHandler.loadedContraptions` uses `WeakHashMap<Level, Map<UUID, WeakReference<ContraptionEntity>>>` for lookup
- **Lazy client data**: `AtomicReference<ClientContraption>` ensures client-only data is never loaded on server
