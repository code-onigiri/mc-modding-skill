# 統合/互換モジュール — 非自明な設計パターン

## 概要

Mod間の連携・他ModのAPI統合・プラグインシステムの設計。単なる `if (ModLoader.isLoaded())` を超えた、疎結合で拡張可能な統合アーキテクチャ。

## 1. 完全Mod統合インターフェース + ServiceLoader SPI

統合ポイントの宣言、機能問い合わせ、API取得、イベント購読を一貫したインターフェースで提供する。

```java
public interface IModIntegration {
    String modId();
    boolean isPresent();
    void onConstruction(ModConstructionContext ctx);
    void onCommonSetup(CommonSetupContext ctx);
    void onClientSetup(ClientSetupContext ctx);
    <T> Optional<T> getApi(Class<T> apiClass);
    boolean hasCapability(ResourceLocation capabilityId);
    void registerEventListeners(IEventBus modBus, IEventBus forgeBus);
    void sendImc(InterModCommsEvent event);
    default ResourceLocation key(String path) {
        return ResourceLocation.fromNamespaceAndPath(modId(), path);
    }
}
public record ModConstructionContext(ModContainer container, IEventBus modBus) {}
public record CommonSetupContext(RegistryAccess registryAccess) {}
public record ClientSetupContext(Minecraft minecraft) {}
```

```java
public class ModIntegrationManager {
    private static final Map<String, IModIntegration> INTEGRATIONS = new HashMap<>();
    private static boolean initialized = false;

    public static synchronized void init() {
        if (initialized) return;
        ServiceLoader<IModIntegration> loader = ServiceLoader.load(IModIntegration.class);
        for (IModIntegration integration : loader) {
            if (integration.isPresent()) INTEGRATIONS.put(integration.modId(), integration);
        }
        initialized = true;
    }

    public static <T> Optional<T> getApi(String modId, Class<T> apiClass) {
        IModIntegration integration = INTEGRATIONS.get(modId);
        return integration != null ? integration.getApi(apiClass) : Optional.empty();
    }
    public static Optional<IModIntegration> get(String modId) { return Optional.ofNullable(INTEGRATIONS.get(modId)); }
    public static boolean isLoaded(String modId) { return INTEGRATIONS.containsKey(modId); }
    public static void onCommonSetup(CommonSetupContext ctx) { INTEGRATIONS.values().forEach(i -> i.onCommonSetup(ctx)); }
    public static void onClientSetup(ClientSetupContext ctx) { INTEGRATIONS.values().forEach(i -> i.onClientSetup(ctx)); }
}
```

```java
// ServiceLoader SPI — 実装クラスを META-INF/services/ に宣言
public interface IModService { String serviceName(); int priority(); default boolean isAvailable() { return true; } }
public interface IEnergyConversionService extends IModService {
    long convertToFE(long amount, String fromUnit);
    long convertFromFE(long amount, String toUnit);
}

public class ServiceLocator {
    private static final Map<Class<? extends IModService>, List<IModService>> CACHE = new HashMap<>();

    public static <T extends IModService> List<T> getServices(Class<T> serviceClass) {
        return (List<T>) CACHE.computeIfAbsent(serviceClass, clazz -> {
            List<IModService> services = new ArrayList<>();
            ServiceLoader.load(clazz).forEach(services::add);
            services.sort(Comparator.comparingInt(IModService::priority).reversed());
            return services;
        });
    }

    public static <T extends IModService> Optional<T> getPrimary(Class<T> serviceClass) {
        List<T> services = getServices(serviceClass);
        return services.isEmpty() ? Optional.empty() : Optional.of(services.get(0));
    }
    public static void clearCache() { CACHE.clear(); }
}
```

## 2. JEI / REI / EMI プラグイン — レシピ転送・可視性・サブタイプ登録

XEI抽象化層で3つのレシピビューアーを統一的に扱う。commonモジュールにロジックを配置し、各プラットフォームは薄いアダプターのみ持つ。

```java
public interface IXeiPlugin {
    ResourceLocation getPluginUid();
    void registerCategories(ICategoryRegistration registration);
    void registerRecipes(IRecipeRegistration registration);
    void registerRecipeTransferHandlers(ITransferHandlerRegistration registration);
    void registerRecipeClickAreas(IClickAreaRegistration registration);
    void registerIngredients(IIngredientRegistration registration);
    void registerSubtypes(ISubtypeRegistration registration);
    void hideIngredients(IngredientHider hider);
    void hideRecipes(RecipeHider hider);
}
```

```java
// レシピ転送ハンドラー
public class MachineRecipeTransferHandler {
    public static <T> RecipeTransferHandler<T> create(
            RecipeType<T> type, Class<? extends Menu<?>> menuClass,
            int inputSlots, int outputSlots) {
        return new RecipeTransferHandler<>(type, menuClass::isInstance,
            (menu, recipe) -> {
                if (!recipeInputAvailable(menu.getPlayer().getInventory(), recipe)) return false;
                clearSlots(menu, inputSlots);
                fillInputSlots(menu, recipe);
                return true;
            });
    }
    private static boolean recipeInputAvailable(Inventory inv, Object r) { return true; }
    private static void clearSlots(Menu<?> m, int count) { for (int i = 0; i < count; i++) m.getSlot(i).set(ItemStack.EMPTY); }
    private static void fillInputSlots(Menu<?> m, Object r) {}
}

// サブタイプ登録（ポーション・エンチャントブック）
public class SubtypeRegistrar {
    public static void registerItemSubtypes(ISubtypeRegistration reg) {
        reg.registerSubtypeInterpreter(Items.POTION, (s, c) -> Potion.byItem(s).name());
        reg.registerSubtypeInterpreter(Items.ENCHANTED_BOOK, (s, c) -> {
            var e = s.get(DataComponents.ENCHANTMENTS).entrySet().stream()
                .findFirst().map(Map.Entry::getKey).orElse(null);
            return e != null ? e.getRegisteredName() : "";
        });
    }
}

// 内部アイテム/カテゴリの非表示
public class IngredientVisibilityController {
    public static void hideInternal(IngredientHider h) {
        h.hideIngredient(new ItemStack(ModItems.DEBUG_WAND.get()));
        h.hideIngredient(new ItemStack(ModBlocks.CREATIVE_SOURCE.get()));
    }
    public static void hideUnused(RecipeHider h) { h.hideRecipeCategory(ModRecipeTypes.INTERNAL_TEST); }
}
```

## 3. Jade / TOP / TheOneProbe プラグイン — Tooltip Provider / Data Access

```java
public interface ILookingAtHelper {
    Component getName(BlockEntity be);
    Component getDisplayName(BlockEntity be);
    List<Component> getInfo(BlockEntity be, Player player);
    Component getProgress(BlockEntity be, float progress);
    default void addElement(List<Component> el, String key, Component val) {
        el.add(Component.literal(key).append(": ").append(val));
    }
}
```

```java
// Jade 実装
public class JadeBlockPlugin implements IBlockComponentProvider {
    private final ILookingAtHelper helper;
    public JadeBlockPlugin(ILookingAtHelper h) { this.helper = h; }
    @Override public void appendTooltip(ITooltip t, BlockAccessor a, IPluginConfig c) {
        if (a.getBlockEntity() instanceof BlockEntity be) helper.getInfo(be, a.getPlayer()).forEach(t::add);
    }
    @Override public ResourceLocation getUid() { return ResourceLocation.parse("mymod:jade_plugin"); }
    public static void register() {
        Jade.getClientRegistration().registerBlockComponent(
            new JadeBlockPlugin(new LookingAtHelperImpl()), BlockEntity.class);
    }
}

// TOP 実装
public class TOPBlockPlugin implements ITOPPlugin, Function<ITheOneProbe, Void> {
    @Override public Void apply(ITheOneProbe probe) {
        probe.registerProvider(new IProbeInfoProvider() {
            @Override public ResourceLocation getID() { return ResourceLocation.parse("mymod:top_info"); }
            @Override public void addProbeInfo(ProbeMode m, IProbeInfo i, Player p, Level l, BlockState s, IProbeHitData d) {
                if (l.getBlockEntity(d.getPos()) instanceof BlockEntity be)
                    for (Component c : new LookingAtHelperImpl().getInfo(be, p)) i.text(c.getString());
            }
        });
        return null;
    }
}
```

```java
// 共通ヘルパー実装
public class LookingAtHelperImpl implements ILookingAtHelper {
    @Override public Component getName(BlockEntity be) { return be.getBlockState().getBlock().getName(); }
    @Override public Component getDisplayName(BlockEntity be) {
        return be instanceof MachineBlockEntity mbe ? mbe.getDisplayName() : getName(be);
    }
    @Override public List<Component> getInfo(BlockEntity be, Player player) {
        List<Component> el = new ArrayList<>();
        if (be instanceof EnergyStorageBE e)
            addElement(el, "Energy", Component.literal(e.getEnergy() + " / " + e.getMaxEnergy() + " FE"));
        if (be instanceof FluidStorageBE f)
            addElement(el, "Fluid", Component.literal(f.getFluidAmount() + " / " + f.getTankCapacity() + " mB"));
        if (be instanceof ProgressBE p)
            addElement(el, "Progress", Component.literal((int)(p.getProgress() * 100) + "%"));
        return el;
    }
    @Override public Component getProgress(BlockEntity be, float progress) {
        int f = Math.round(progress * 20);
        return Component.literal("|" + "█".repeat(f) + "░".repeat(20 - f) + "|");
    }
}

// エントリポイント統合
public class HUDModIntegration {
    public static void init() {
        if (ModList.get().isLoaded("jade")) JadeBlockPlugin.register();
        if (ModList.get().isLoaded("theoneprobe"))
            InterModComms.sendTo("theoneprobe", "getTheOneProbe", TOPBlockPlugin::new);
    }
}
```

## 4. Cache / Fallback — ModList キャッシュと Optional ラッパー

Optional boundsパターンでロード有無を透過的に扱う。一度ロード状態をキャッシュしてパフォーマンスを確保する。

```java
public final class ModCache {
    private static final Map<String, Boolean> CACHE = new ConcurrentHashMap<>();
    public static boolean isLoaded(String modId) { return CACHE.computeIfAbsent(modId, ModList.get()::isLoaded); }
    public static void invalidate(String modId) { CACHE.remove(modId); }
    public static void invalidateAll() { CACHE.clear(); }
}
```

```java
public class OptionalModIntegration<T> {
    private final String modId;
    private final Supplier<T> factory;
    private T instance;
    private boolean resolved = false;

    public OptionalModIntegration(String modId, Supplier<T> factory) {
        this.modId = modId; this.factory = factory;
    }

    public Optional<T> get() {
        if (!resolved) {
            if (ModCache.isLoaded(modId)) instance = factory.get();
            resolved = true;
        }
        return Optional.ofNullable(instance);
    }

    public boolean isPresent() { return get().isPresent(); }
    public void ifPresent(Consumer<T> a) { get().ifPresent(a); }
    public <R> Optional<R> map(Function<T, R> m) { return get().map(m); }
    public T orElse(T fallback) { return get().orElse(fallback); }
}
```

```java
// 使用例
public class IntegrationRegistry {
    public static final OptionalModIntegration<JadeIntegration> JADE =
        new OptionalModIntegration<>("jade", JadeIntegration::new);
    public static final OptionalModIntegration<TOPIntegration> TOP =
        new OptionalModIntegration<>("theoneprobe", TOPIntegration::new);

    public static void initAll() {
        JADE.ifPresent(JadeIntegration::register);
        TOP.ifPresent(TOPIntegration::register);
    }
}
```

## 5. 完全E2E例 — JEI + Jade 統合Mod

```java
@Mod("integratedmod")
public class IntegratedMod {
    public static final String MOD_ID = "integratedmod";

    public IntegratedMod(IEventBus modBus, ModContainer container) {
        ModIntegrationManager.init();
        modBus.addListener(this::commonSetup);
    }

    private void commonSetup(CommonSetupContext ctx) {
        ModIntegrationManager.onCommonSetup(ctx);
        HUDModIntegration.init();
    }
}
```

```java
@JeiPlugin
public class IntegratedJeiPlugin implements IXeiPlugin {
    @Override public ResourceLocation getPluginUid() { return ResourceLocation.parse("integratedmod:jei_plugin"); }
    @Override public void registerCategories(ICategoryRegistration r) { r.addCategory(new MachineRecipeCategory()); }
    @Override public void registerRecipes(IRecipeRegistration r) {
        r.addRecipes(MachineRecipeCategory.TYPE, RecipeFinder.getMachineRecipes());
        r.addIngredientInfo(VanillaTypes.ITEM_STACK, new ItemStack(ModItems.SPECIAL_INGOT.get()),
            Component.translatable("info.integratedmod.special_ingot"));
    }
    @Override public void registerRecipeTransferHandlers(ITransferHandlerRegistration r) {
        r.addTransferHandler(MachineRecipeTransferHandler.create(MachineRecipeCategory.TYPE, MachineMenu.class, 3, 2));
    }
    @Override public void registerSubtypes(ISubtypeRegistration r) { SubtypeRegistrar.registerItemSubtypes(r); }
    @Override public void hideIngredients(IngredientHider h) { IngredientVisibilityController.hideInternal(h); }
    @Override public void hideRecipes(RecipeHider h) { IngredientVisibilityController.hideUnused(h); }
    @Override public void registerIngredients(IIngredientRegistration r) {}
    @Override public void registerRecipeClickAreas(IClickAreaRegistration r) {}
}
```

```java
public class IntegratedJadePlugin implements IBlockComponentProvider {
    private static final ILookingAtHelper HELPER = new LookingAtHelperImpl();
    public static void register() {
        Jade.getClientRegistration().registerBlockComponent(new IntegratedJadePlugin(), IntegratedMachineBlockEntity.class);
    }
    @Override public void appendTooltip(ITooltip t, BlockAccessor a, IPluginConfig c) {
        if (a.getBlockEntity() instanceof IntegratedMachineBlockEntity be)
            HELPER.getInfo(be, a.getPlayer()).forEach(t::add);
    }
    @Override public ResourceLocation getUid() { return ResourceLocation.parse("integratedmod:jade_plugin"); }
}
```

## パターン一覧 (参考Mod)

1. **LookingAt 抽象化 (Mekanism)**: TOP/Jade/WTHITを最小4メソッドinterfaceで抽象化、coreはinterfaceのみ依存
2. **XEI 抽象化レイヤー (GregTech)**: JEI/REI/EMIを `integration/xei/` で統一的に扱う
3. **互換モジュール ファサード (Create/AE2)**: `compat/Mods.java` Enum / `integrations/Integrations.java` 抽象化
4. **アノテーションスキャンAddon発見 (GregTech)**: `@GTAddon` + ASMスキャンで自動発見
5. **Text-file Plugin 発見 (KubeJS)**: `kubejs.plugins.txt` でゼロコンフィグ連携
6. **EquipmentHandler Fallback (Botania)**: Curios → バニラフォールバック
7. **Corporea Node Detector Plugin (Botania)**: プラグイン登録 → ローダー別実装
8. **IMCベース拡張 (Mekanism Gear)**: `MekanismIMC` でModuleData登録APIをIMC経由で公開
9. **イベント駆動ネットワーク同期 (Mekanism Transmitter)**: 各種TransferEventをForgeバスで発火

## BlockEntity統合パターン

```
他Mod API ──► 抽象化Interface ──► BE実装
LookingAtHelper ──→ LookingAtUtils ──→ 各BE情報
XEI ──→ RecipeWidget ──→ BEレシピ表示
BlockCapability ──→ IEnergyStorage ──→ EnergyBE
ServiceLoader ──→ IEnergyConversionService ──→ 単位変換
```
