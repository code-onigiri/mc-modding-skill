# スクリプト連携 — 設計パターン

> 対象: KubeJS/Rhino | Forge 1.20.1

KubeJS/RhinoのアーキテクチャはModへのスクリプト連携機能追加の最良のリファレンスとなる。イベントブリッジ・型ラッパー・サンドボックスセキュリティの3層設計を理解する。

---

## 1. 3層アーキテクチャ

```
[JS (Rhino Engine)]  ⇔  [イベントブリッジ]  ⇔  [Java Mod API]
         │                      │                       │
    サンドボックス          スクリプト変換           型ラッパー
    ClassFilter           イベントルーティング      CodecTypeWrapper
    タイムアウト          コマンド登録            Builder Wrapper
```

サンドボックス防御:
```java
public class SandboxSecurity {
    public class SandboxClassFilter extends ClassFilter {
        @Override public boolean isAllowed(String className) {
            return !className.startsWith("java.io")
                && !className.startsWith("java.net");
        }
    }
}
```

---

## 2. Rhino/Nashorn JSエンジン統合

```java
public class ScriptEngineManager {
    private static ScriptEngine engine;
    private static Bindings globalBindings;

    public static void initialize() {
        ScriptEngineManager manager = new ScriptEngineManager();
        engine = manager.getEngineByName("rhino");
        if (engine == null) {
            engine = manager.getEngineByName("nashorn");
        }
        globalBindings = new SimpleBindings();
        globalBindings.put("console", new ConsoleBridge());
        globalBindings.put("Java", new JavaBridge());
        engine.setBindings(globalBindings, ScriptContext.GLOBAL_SCOPE);
    }

    public static ScriptResult evaluate(String scriptName, String source) {
        Bindings scriptBindings = new SimpleBindings();
        scriptBindings.put("__fileName", scriptName);
        try {
            Object raw = engine.eval(source, scriptBindings);
            return new ScriptResult(scriptName, raw, null);
        } catch (ScriptException e) {
            return new ScriptResult(scriptName, null, mapStackTrace(e, scriptName));
        }
    }

    private static String mapStackTrace(ScriptException e, String scriptName) {
        StringBuilder sb = new StringBuilder("Script error in " + scriptName + "\n" + e.getMessage() + "\n");
        for (StackTraceElement el : e.getStackTrace()) {
            String line = el.toString();
            if (line.contains(scriptName) || line.contains(".js"))
                sb.append("  at ").append(line).append("\n");
            if (line.contains("org.mozilla.javascript"))
                sb.append("  at [rhino: ").append(el.getMethodName()).append("]\n");
        }
        return sb.toString();
    }
}

public record ScriptResult(String scriptName, Object value, String error) {
    public boolean isError() { return error != null; }
    public <T> T getValue(Class<T> type) { return type.cast(value); }
}
```

---

## 3. ラッパーシステム (@RegisterAware + WrapperRegistry)

```java
@Retention(RetentionPolicy.RUNTIME)
@Target(ElementType.TYPE)
public @interface RegisterAware {
    String registry(); String name(); Class<?> target();
}

public class WrapperRegistry {
    private static final Map<Class<?>, WrapperFactory> WRAPPERS = new HashMap<>();
    public static void register(Class<?> apiClass, WrapperFactory factory) {
        WRAPPERS.put(apiClass, factory);
    }
    public static <T> T wrap(Object internal, Class<T> apiClass) {
        WrapperFactory factory = WRAPPERS.get(apiClass);
        if (factory == null) throw new IllegalArgumentException("No wrapper for " + apiClass);
        return apiClass.cast(factory.create(internal));
    }
    public interface WrapperFactory { Object create(Object internal); }
}

@RegisterAware(registry = "item", name = "ItemStackJS", target = ItemStack.class)
public class ItemStackJS {
    private final ItemStack internal;
    public ItemStackJS(ItemStack internal) { this.internal = internal; }
    public static ItemStackJS of(ItemStack stack) { return new ItemStackJS(stack); }
    public String getId() { return internal.getItem().getRegistryName().toString(); }
    public int getCount() { return internal.getCount(); }
    public boolean isEmpty() { return internal.isEmpty(); }
    public String getDisplayName() { return internal.getHoverName().getString(); }
}
```

---

## 4. イベントブリッジパターン

```java
public class EventBridge {
    private static final Map<String, List<JsCallback>> listeners = new ConcurrentHashMap<>();

    public static void on(String eventId, JsCallback callback) {
        listeners.computeIfAbsent(eventId, k -> new CopyOnWriteArrayList<>()).add(callback);
    }

    public static void off(String eventId, JsCallback callback) {
        List<JsCallback> list = listeners.get(eventId);
        if (list != null) list.remove(callback);
    }

    public static void dispatch(String eventId, EventContext context) {
        List<JsCallback> list = listeners.get(eventId);
        if (list == null) return;
        for (JsCallback cb : list) {
            try {
                ScriptResult result = cb.call(context);
                if (result.isError()) {
                    ScriptLogger.error("Event callback error: " + result.getError());
                }
                if (context.isCancelled()) break;
            } catch (Exception e) {
                ScriptLogger.error("Uncaught in event " + eventId + ": " + e.getMessage());
            }
        }
    }
}

public interface JsCallback { ScriptResult call(EventContext context); }

public class EventContext {
    private boolean cancelled = false;
    private final Map<String, Object> data = new HashMap<>();
    public void cancel() { this.cancelled = true; }
    public boolean isCancelled() { return cancelled; }
    public EventContext put(String key, Object value) { data.put(key, value); return this; }
    public <T> T get(String key) { return (T) data.get(key); }
}
```

Native Forge → ブリッジ接続:
```java
@Mod.EventBusSubscriber(modid = "example")
public class NativeEventConnector {
    @SubscribeEvent
    public static void onBlockPlace(BlockEvent.EntityPlaceEvent event) {
        EventContext ctx = new EventContext();
        ctx.put("block", ItemStackJS.of(new ItemStack(event.getPlacedBlock().getBlock())));
        ctx.put("player", event.getEntity());
        EventBridge.dispatch("block.place", ctx);
    }

    @SubscribeEvent
    public static void onItemCrafted(PlayerItemCraftedEvent event) {
        EventContext ctx = new EventContext();
        ctx.put("player", event.getEntity());
        ctx.put("result", ItemStackJS.of(event.getCrafting()));
        EventBridge.dispatch("item.crafted", ctx);
    }
}
```

---

## 5. スクリプト読み込みライフサイクル

```java
public enum ScriptLifecycle {
    PRE_INIT, INIT, POST_INIT, RELOAD;

    private static final Map<ScriptLifecycle, List<ScriptFile>> SCRIPTS = new HashMap<>();
    static { for (ScriptLifecycle p : values()) SCRIPTS.put(p, new ArrayList<>()); }

    public static void loadScripts(ScriptLifecycle phase) {
        for (ScriptFile file : SCRIPTS.get(phase)) {
            try {
                String source = Files.readString(file.path());
                ScriptResult result = ScriptEngineManager.evaluate(file.name(), source);
                if (result.isError())
                    ScriptLogger.error("Script error in " + file.name() + ": " + result.getError());
            } catch (IOException e) {
                ScriptLogger.error("Failed to read " + file.path() + ": " + e.getMessage());
            }
        }
    }

    public static void reloadAll() {
        SCRIPTS.values().forEach(List::clear);
        scanScripts();
        for (ScriptLifecycle p : values()) loadScripts(p);
    }

    public record ScriptFile(String name, Path path) {}
}

@Mod.EventBusSubscriber(modid = "example", bus = Mod.EventBusSubscriber.Bus.MOD)
public class ScriptLifecycleHooks {
    @SubscribeEvent
    public static void onCommonSetup(FMLCommonSetupEvent event) {
        event.enqueueWork(() -> ScriptLifecycle.loadScripts(ScriptLifecycle.PRE_INIT));
    }
    @SubscribeEvent
    public static void onLoadComplete(FMLLoadCompleteEvent event) {
        ScriptLifecycle.loadScripts(ScriptLifecycle.POST_INIT);
    }
}

@Mod.EventBusSubscriber(modid = "example")
public class ReloadCommand {
    @SubscribeEvent
    public static void onRegisterCommands(RegisterCommandsEvent event) {
        event.getDispatcher().register(Commands.literal("kubejs")
            .then(Commands.literal("reload")
                .requires(src -> src.hasPermission(2))
                .executes(ctx -> {
                    ScriptLifecycle.reloadAll();
                    ctx.getSource().sendSuccess(Component.literal("Scripts reloaded"), true);
                    return 1;
                })
            )
        );
    }
}
```

---

## 6. 完全なエンドツーエンド例

### ディレクトリ構成

```
kubejs/scripts/
  _preinit_config.js   # 登録
  main.js              # イベントフック
  $postinit_effects.js # 後処理
  reload_fix.js        # リロード
```

### `_preinit_config.js`
```javascript
const CONFIG = { debugMode: false, maxStackSize: 64, customTabName: "Example Mod" };
onEvent("registries", (event) => {
    event.registerItem("silver_ingot").maxStackSize(CONFIG.maxStackSize).tab(CONFIG.customTabName);
    event.registerBlock("silver_block").strength(5.0, 6.0).requiresTool().tab(CONFIG.customTabName);
});
```

### `main.js`
```javascript
onEvent("block.place", (event) => {
    if (event.get("block").getId() == "example:silver_block")
        event.get("player").sendSystemMessage(Component.literal("§bSilver block placed!"));
});
onEvent("item.crafted", (event) => {
    if (event.get("result").getId() == "example:silver_ingot")
        event.get("player").addEffect(new MobEffectInstance(MobEffects.GLOWING, 200, 0));
});
```

### `$postinit_effects.js`
```javascript
onEvent("entity.hurt", (event) => {
    if (event.get("entity").getType() == "minecraft:zombie" && event.get("damage") > 10)
        entity.setSecondsOnFire(5);
});
onEvent("block.right_click", (event) => {
    if (event.get("block").getId() == "example:silver_block")
        event.get("player").sendSystemMessage(Component.literal("Toggled silver block entity"));
});
```

### `reload_fix.js`
```javascript
onEvent("reload", (event) => {
    event.clearRecipeCache(); event.clearTagCache(); event.reloadBlockEntities();
});
```

### Java: ブートストラップ
```java
@Mod("examplescript")
public class ExampleScriptMod {
    public ExampleScriptMod() {
        ScriptEngineManager.initialize();
        EventBridge.registerDefaults();
        ScriptLifecycle.scanScripts();
        IEventBus modBus = FMLJavaModLoadingContext.get().getModEventBus();
        modBus.addListener(ScriptedRegistry::onRegistry);
    }
}
```

この例はスクリプトシステムの全ライフサイクルを示す:
登録 → イベントフック → リロード | Java ↔ JS双方向通信 | サンドボックスセキュリティ
