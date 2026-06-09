# Mixin戦略 — 完全実装リファレンス

Buildable Mixin reference covering annotations, configs, plugins, organization, alternatives, and cross-loader differences for modern Minecraft versions (1.20.1 / 1.21.1).

## Complete Mixin Class Examples

```java
@Mixin(value = AbstractFurnaceBlockEntity.class, priority = 1000)
public abstract class FurnaceMixin {

    @Shadow
    protected NonNullList<ItemStack> items;

    @Shadow
    public abstract boolean isBurning();

    @Inject(method = "tick", at = @At("HEAD"), cancellable = true)
    private static void onTickStart(Level level, BlockPos pos, BlockState state, AbstractFurnaceBlockEntity be, CallbackInfo ci) {
        if (level.isClientSide) ci.cancel();
    }

    @Inject(method = "getBurnDuration", at = @At("RETURN"))
    private void onGetBurnDuration(ItemStack fuel, CallbackInfoReturnable<Integer> cir) {
        if (fuel.is(Items.LAVA_BUCKET)) cir.setReturnValue(cir.getReturnValue() * 2);
    }

    @Redirect(method = "tick", at = @At(value = "INVOKE", target = "Lnet/minecraft/world/level/Level;getDayTime()J"))
    private long redirectDayTime(Level level) { return level.getGameTime(); }

    @Overwrite
    public int getAnalogOutputSignal() { return 0; }

    @ModifyVariable(method = "createIcon", at = @At("STORE"), ordinal = 0)
    private ItemStack modifyIcon(ItemStack original) { return new ItemStack(Items.DIAMOND); }

    @Accessor("litTime")
    public abstract int getLitTime();

    @Accessor("litTime")
    public abstract void setLitTime(int value);

    @Invoker("canBurn")
    public abstract boolean invokeCanBurn(RegistryAccess registry);
}
```

### `@At` annotation variants

```java
// Method boundaries
@At("HEAD") @At("RETURN") @At("TAIL")

// Targeted invocation
@At(value = "INVOKE", target = "Lnet/minecraft/...Inventory;getItem(I)Lnet/minecraft/...ItemStack;")
@At(value = "INVOKE_ASSIGN", target = "...", ordinal = 0)

// Field access
@At(value = "FIELD", target = "Lnet/minecraft/...Inventory;selected:I", opcode = Opcodes.GETFIELD)

// Constant / string
@At(value = "CONSTANT", args = "stringValue=Hello")
@At(value = "CONSTANT", args = "intValue=64", shift = At.Shift.BEFORE)
```

### Mixin callback signature conventions

```java
// void methods → CallbackInfo
@Inject(method = "someVoidMethod", at = @At("HEAD"))
private void onSomeVoid(CallbackInfo ci) { ci.cancel(); }

// value-returning methods → CallbackInfoReturnable<T>
@Inject(method = "getValue", at = @At("RETURN"))
private void onGetValue(CallbackInfoReturnable<Integer> cir) {
    cir.setReturnValue(cir.getReturnValue() * 2);
}
// void → CallbackInfo | boolean → CallbackInfoReturnable<Boolean>
// int/double → CallbackInfoReturnable<Integer> | Object → CallbackInfoReturnable<Object>
```

## mixins.json Configuration

```json
{
  "required": true,
  "minVersion": "0.8.5",
  "package": "com.example.mod.mixin",
  "compatibilityLevel": "JAVA_17",
  "refmap": "my-mod.refmap.json",
  "client": [ "client.GuiMixin", "client.RenderLevelMixin" ],
  "mixins": [ "common.InventoryMixin", "common.BlockMixin" ],
  "server": [ "server.ServerLevelMixin" ],
  "injectors": { "defaultRequire": 1, "maxShiftBy": 5 }
}
```

### `refmap` explanation

- Generated automatically by Mixin annotation processor at compile time
- Maps obfuscated (Mojmap/Intermediary/Yarn) names to SRG/notch names
- Must match `refmap` field in `build.gradle`:

```groovy
mixin {
    add sourceSets.main, "my-mod.refmap.json"
    config "my-mod.mixins.json"
}
```

### IMixinConfigPlugin interface

```java
package com.example.mod.mixin.plugin;

public class MyMixinPlugin implements IMixinConfigPlugin {

    private static final Map<String, Boolean> conditions = new HashMap<>();

    @Override
    public void onLoad(String mixinPackage) {
        conditions.put("mixin.client.OptifineFixMixin", ModList.get().isLoaded("optifine"));
        conditions.put("mixin.common.JEIIntegrationMixin", ModList.get().isLoaded("jei"));
    }

    @Override
    public boolean shouldApplyMixin(String targetClassName, String mixinClassName) {
        return conditions.getOrDefault(mixinClassName, true);
    }

    @Override
    public void acceptTargets(Set<String> myTargets, Set<String> otherTargets) {}

    @Override
    public List<String> getMixins() { return null; }

    @Override
    public void preApply(String targetClassName, ClassNode targetClass, String mixinClassName, IMixinInfo mixinInfo) {}

    @Override
    public void postApply(String targetClassName, ClassNode targetClass, String mixinClassName, IMixinInfo mixinInfo) {}
}
```

Point `mixins.json` to the plugin:

```json
{ "plugin": "com.example.mod.mixin.plugin.MyMixinPlugin" }
```

## Mixin Alternatives (when NOT to mixin)

### Interface Injection / AccessTransformer

```java
// AccessTransformer (META-INF/accesstransformer.cfg)
public net.minecraft.world.entity.player.Inventory f_35996_  # selected
```

### Capability / Attachment

```java
// Forge — ICapabilityProvider
public class MyBlockEntity extends BlockEntity {
    private final MyData data = new MyData();

    @Override
    public <T> LazyOptional<T> getCapability(Capability<T> cap, Direction side) {
        if (cap == MyCaps.MY_DATA) return LazyOptional.of(() -> data).cast();
        return super.getCapability(cap, side);
    }
}
```

### Event subscribers

```java
// Replaces @Inject/@Redirect for many cases
@SubscribeEvent
public static void onLivingDamage(LivingHurtEvent event) {
    if (event.getEntity().getType() == EntityType.ZOMBIE)
        event.setAmount(event.getAmount() * 0.5f);
}
```

### CoreMod / Plugin class loader (extreme cases)

- `IFMLLoadingPlugin` (Forge 1.12) or `IClassTransformer` (Fabric)
- Use only when Mixin cannot express the transformation
- Risks: class loading deadlocks, fragile across versions

## Forge vs NeoForge Mixin Differences

### Minecraft 1.20.1 (Forge)

```groovy
mixin {
    add sourceSets.main, "my-mod.refmap.json"
    config "my-mod.mixins.json"
}
```

- Requires **MixinBooter** for some compat
- **MixinExtras** for `@ModifyExpressionValue`, `@WrapOperation`

### Minecraft 1.21.1 (NeoForge)

```groovy
mixin {
    configs { main { refmap.set("my-mod.refmap.json") } }
}
```

- NeoForge bundles Mixin natively — no MixinBooter needed
- `@OnlyIn(Dist.CLIENT)` replaced by DistExecutor:

```java
@Inject(method = "render", at = @At("HEAD"))
private void onRender(CallbackInfo ci) {
    if (FMLEnvironment.dist == Dist.CLIENT) return;
}
```

### Cross-loader mixin config

| Directory | Loader | Config |
|-----------|--------|--------|
| `src/main/resources/mixins.my_mod.json` | common | xplat |
| `src/forge/resources/mixins.my_mod_forge.json` | Forge | Forge-only |
| `src/fabric/resources/mixins.my_mod_fabric.json` | Fabric | Fabric-only |

## Pitfalls to Avoid

```java
// — Mixin conflict: two mods @Overwrite the same method → crash
// Solution: use @Inject + @Redirect; reserve @Overwrite only for internal mixins
// Set distinct priority values per mixin class

// — Shadow field type mismatch
// @Shadow private int x;  // Runtime error if field is long or object
// Solution: match exact type from target class

// — CallbackInfo must not cancel at RETURN
@Inject(method = "doSomething", at = @At("RETURN"))
private void badExample(CallbackInfo ci) {
    ci.cancel();  // ILLEGAL — cannot cancel at RETURN
}

// — Cancellation side effects: ci.cancel() skips ALL remaining instructions
// If another mod injects at @At("INVOKE") before your HEAD cancellation, it still runs
// Use cancellable=true and ci.cancel() only when you control the full method path

// — Per-mixin class loading: avoid referencing mod-specific classes in shared mixins
// Solution: use plugin shouldApplyMixin to skip on incompatible loaders
```
