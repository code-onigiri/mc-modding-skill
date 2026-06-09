# 設定システム — 非自明な設計パターン

## 概要

単一のConfigクラスを超えた、大規模Modの設定管理アーキテクチャ。ファイル分割・動的生成・キャッシュ・クロスプラットフォーム対応。

## 1. ForgeConfigSpec 完全実装

### SpecPair ラッパー

```java
public record SpecPair<T>(T value, ForgeConfigSpec spec) {
    public static <T> SpecPair<T> of(T value, ForgeConfigSpec spec) {
        return new SpecPair<>(value, spec);
    }
}
```

### カテゴリ分け + SpecPair 統合例

```java
public final class ModConfig {
    private static final ForgeConfigSpec.Builder BUILDER = new ForgeConfigSpec.Builder();

    static { BUILDER.push("general"); }
    public static final BooleanValue ENABLE_FEATURE = BUILDER
        .define("enableFeature", true);
    public static final IntValue MAX_RADIUS = BUILDER
        .defineInRange("maxRadius", 32, 1, 256);
    public static final ConfigValue<List<? extends String>> DIMENSION_BLACKLIST = BUILDER
        .comment("Dimensions where this mod is disabled")
        .defineList("dimensionBlacklist", List.of("minecraft:the_end"),
            s -> s instanceof String);
    static { BUILDER.pop().push("balance"); }
    public static final DoubleValue ENERGY_MULTIPLIER = BUILDER
        .defineInRange("energyMultiplier", 1.0d, 0.1d, 10.0d);
    static { BUILDER.pop(); }

    public static final ForgeConfigSpec SPEC;
    static { SPEC = BUILDER.build(); }

    private ModConfig() {}

    public static SpecPair<ModConfig> register() {
        return SpecPair.of(new ModConfig(), SPEC);
    }
}
```

### Config 登録

```java
public final class ConfigRegistrar {
    public static void register() {
        ModLoadingContext.get().registerConfig(ModConfig.Type.COMMON, ModConfig.SPEC);
        ModLoadingContext.get().registerConfig(ModConfig.Type.CLIENT, ClientConfig.SPEC);
        ModLoadingContext.get().registerConfig(ModConfig.Type.SERVER, ServerConfig.SPEC);
    }
}
```

## 2. インターフェースベース Config (Xplat)

```java
public interface IModConfig {
    boolean enableFeature();
    int maxRadius();
    double energyMultiplier();
    List<? extends String> dimensionBlacklist();
}

public final class ForgeModConfig implements IModConfig {
    private static final ForgeConfigSpec.Builder BUILDER = new ForgeConfigSpec.Builder();

    private static final BooleanValue ENABLE_FEATURE = BUILDER.define("enableFeature", true);
    private static final IntValue MAX_RADIUS = BUILDER.defineInRange("maxRadius", 32, 1, 256);
    private static final DoubleValue ENERGY_MULTIPLIER = BUILDER
        .defineInRange("energyMultiplier", 1.0d, 0.0d, 100.0d);
    private static final ConfigValue<List<? extends String>> DIM_BLACKLIST = BUILDER
        .defineList("dimensionBlacklist", List.of(), s -> s instanceof String);

    public static final ForgeConfigSpec SPEC;
    static { SPEC = BUILDER.build(); }

    @Override public boolean enableFeature() { return ENABLE_FEATURE.get(); }
    @Override public int maxRadius() { return MAX_RADIUS.get(); }
    @Override public double energyMultiplier() { return ENERGY_MULTIPLIER.get(); }
    @Override public List<String> dimensionBlacklist() {
        return DIM_BLACKLIST.get().stream().map(String.class::cast).toList();
    }
}
```

## 3. CachedConfig

```java
public final class CachedValue<T> {
    private final Supplier<T> supplier;
    private volatile T cached;

    public CachedValue(Supplier<T> supplier) {
        this.supplier = supplier;
        this.cached = supplier.get();
    }

    public T get() {
        T value = cached;
        if (value == null) {
            synchronized (this) {
                value = cached;
                if (value == null) {
                    value = supplier.get();
                    cached = value;
                }
            }
        }
        return value;
    }

    public void invalidate() { cached = null; }
}

public final class CachedConfigManager {
    private final List<Runnable> invalidators = new CopyOnWriteArrayList<>();

    public <T> CachedValue<T> wrap(Supplier<T> supplier) {
        CachedValue<T> cached = new CachedValue<>(supplier);
        invalidators.add(cached::invalidate);
        return cached;
    }

    @SubscribeEvent
    public void onConfigReload(ConfigEvent.Reloading event) {
        invalidators.forEach(Runnable::run);
    }

    public static final CachedConfigManager INSTANCE = new CachedConfigManager();
}
```

## 4. JSON / ホットリロード Config

```java
public final class JsonConfigFile {
    private static final Gson GSON = new GsonBuilder().setPrettyPrinting().create();
    private final Path path;
    private JsonObject root;

    public JsonConfigFile(Path path) { this.path = path; this.root = new JsonObject(); }

    public void load() {
        if (Files.exists(path)) {
            try (Reader reader = Files.newBufferedReader(path)) {
                root = JsonParser.parseReader(reader).getAsJsonObject();
            } catch (IOException e) {
                throw new RuntimeException("Failed to load config: " + path, e);
            }
        } else { save(); }
    }

    public void save() {
        try (Writer writer = Files.newBufferedWriter(path)) {
            GSON.toJson(root, writer);
        } catch (IOException e) {
            throw new RuntimeException("Failed to save config: " + path, e);
        }
    }

    public String getString(String key, String defaultValue) {
        if (!root.has(key)) { root.addProperty(key, defaultValue); return defaultValue; }
        return root.get(key).getAsString();
    }

    public int getInt(String key, int defaultValue) {
        if (!root.has(key)) { root.addProperty(key, defaultValue); return defaultValue; }
        return root.get(key).getAsInt();
    }
}

public final class ConfigFileManager {
    private final Map<String, JsonConfigFile> files = new ConcurrentHashMap<>();
    private final List<Runnable> changeListeners = new CopyOnWriteArrayList<>();
    private final Path configDir;

    public ConfigFileManager(Path configDir) { this.configDir = configDir; }

    public JsonConfigFile getOrCreate(String name) {
        return files.computeIfAbsent(name, n -> {
            JsonConfigFile file = new JsonConfigFile(configDir.resolve(n + ".json"));
            file.load();
            return file;
        });
    }

    public void addChangeListener(Runnable listener) { changeListeners.add(listener); }

    public void reloadAll() {
        files.values().forEach(JsonConfigFile::load);
        changeListeners.forEach(Runnable::run);
    }

    public void saveAll() { files.values().forEach(JsonConfigFile::save); }
}
```

## 5. 完全動作サンプル

### ModSettings — 全型網羅

```java
public enum ModEnvironment { AUTO, CLIENT, DEDICATED_SERVER, NONE }

public final class ModSettings {
    private static final ForgeConfigSpec.Builder BUILDER = new ForgeConfigSpec.Builder();

    static { BUILDER.push("general"); }
    public static final ConfigValue<String> GREETING_MESSAGE = BUILDER
        .comment("Message shown on login")
        .define("greetingMessage", "Welcome to the Mod!");
    public static final IntValue MAX_DEPTH = BUILDER
        .comment("Maximum world depth for features")
        .worldRestart()
        .defineInRange("maxDepth", 256, 1, 1024);
    public static final BooleanValue ENABLE_EXTRA_FEATURES = BUILDER
        .comment("Enable extra experimental features")
        .define("enableExtraFeatures", false);
    public static final DoubleValue COST_MULTIPLIER = BUILDER
        .comment("Cost multiplier for operations")
        .defineInRange("costMultiplier", 1.0d, 0.01d, 100.0d);
    public static final EnumValue<ModEnvironment> ENVIRONMENT = BUILDER
        .comment("Mod environment mode")
        .defineEnum("environment", ModEnvironment.AUTO);
    public static final ConfigValue<List<? extends Integer>> SPAWN_WEIGHTS = BUILDER
        .comment("Spawn weights per dimension")
        .defineList("spawnWeights", List.of(10, 5, 3), o -> o instanceof Integer);
    public static final ConfigValue<List<? extends String>> BLOCKED_DIMENSIONS = BUILDER
        .comment("Dimensions where features are blocked")
        .defineListAllowEmpty("blockedDimensions", List.of("minecraft:the_nether"),
            s -> s instanceof String);
    static { BUILDER.pop(); }

    public static final ForgeConfigSpec SPEC;
    static { SPEC = BUILDER.build(); }
}
```
