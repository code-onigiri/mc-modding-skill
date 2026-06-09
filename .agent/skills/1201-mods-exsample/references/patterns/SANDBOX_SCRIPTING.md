# サンドボックス/スクリプト — 設計パターン

KubeJS/Rhinoに代表される「Minecraft内でJSを安全に実行する」設計。クラスフィルター・型変換・イベントブリッジ・サンドボックス分離が必要。

## ClassFilter

```java
package dev.example.sandbox.filter;
import java.net.URL;
import java.util.*;
import java.util.regex.Pattern;
import java.util.concurrent.ConcurrentHashMap;

public interface ClassFilter {
    enum Result { ALLOW, DENY, DEFAULT }
    Result checkClass(String className);
    Result checkPackage(String packageName);
    Result checkResource(URL resourceUrl);
    void addWhitelist(String pattern);
    void addBlacklist(String pattern);
}

public class SandboxClassFilter implements ClassFilter {
    private final Set<String> whitelistExact = new HashSet<>(), blacklistExact = new HashSet<>();
    private final Set<Pattern> whitelistPattern = new HashSet<>(), blacklistPattern = new HashSet<>();
    private final Map<String, Result> cache = new ConcurrentHashMap<>();

    public SandboxClassFilter() {
        whitelistExact.addAll(Arrays.asList("java.lang.Object","java.lang.String","java.lang.Number","java.lang.Boolean","java.lang.Class","java.util.List","java.util.Map","java.util.Set","java.util.ArrayList","java.util.HashMap","java.util.Optional"));
        blacklistExact.addAll(Arrays.asList("java.lang.Runtime","java.lang.ProcessBuilder","java.lang.reflect.Method","java.lang.reflect.Field","java.lang.reflect.Constructor","java.io.File","java.io.FileWriter","java.net.Socket","java.net.URL","java.net.HttpURLConnection","java.lang.Thread"));
        whitelistPattern.addAll(Arrays.asList(Pattern.compile("^java\\.lang\\.(?!reflect)"),Pattern.compile("^java\\.util\\."),Pattern.compile("^net\\.minecraft\\..*"),Pattern.compile("^dev\\.example\\.sandbox\\.api\\..*")));
        blacklistPattern.addAll(Arrays.asList(Pattern.compile("^java\\.lang\\.reflect\\..*"),Pattern.compile("^java\\.io\\..*"),Pattern.compile("^java\\.net\\..*"),Pattern.compile("^java\\.security\\..*"),Pattern.compile("^javax\\.script\\..*"),Pattern.compile("^sun\\..*"),Pattern.compile("^jdk\\..*"),Pattern.compile("^com\\.sun\\..*")));
    }

    private Result r(String n, Result v) { cache.put(n, v); return v; }

    @Override public Result checkClass(String className) {
        Result c = cache.get(className);
        if (c != null) return c;
        if (blacklistExact.contains(className)) return r(className, Result.DENY);
        if (whitelistExact.contains(className)) return r(className, Result.ALLOW);
        String i = className.replace('.', '/');
        for (Pattern p : blacklistPattern) if (p.matcher(className).matches()||p.matcher(i).matches()) return r(className, Result.DENY);
        for (Pattern p : whitelistPattern) if (p.matcher(className).matches()||p.matcher(i).matches()) return r(className, Result.ALLOW);
        return r(className, Result.DENY);
    }

    @Override public Result checkPackage(String pkg) {
        if (pkg.startsWith("java.lang.reflect")||pkg.startsWith("java.io")||pkg.startsWith("java.net")) return Result.DENY;
        if (pkg.startsWith("java.lang")||pkg.startsWith("java.util")) return Result.ALLOW;
        return Result.DEFAULT;
    }

    @Override public Result checkResource(URL url) {
        String p = url.getPath();
        return (p.contains("/META-INF/") && !p.endsWith(".sf") && !p.endsWith(".dsa")) ? Result.ALLOW : Result.DENY;
    }

    @Override public void addWhitelist(String p) { add(p, whitelistExact, whitelistPattern); }
    @Override public void addBlacklist(String p) { add(p, blacklistExact, blacklistPattern); }

    private void add(String p, Set<String> e, Set<Pattern> pat) {
        if (p.endsWith(".*")) pat.add(Pattern.compile("^"+Pattern.quote(p.substring(0,p.length()-2))));
        else if (p.endsWith("**")) pat.add(Pattern.compile("^"+Pattern.quote(p.substring(0,p.length()-2)).replace("\\*\\*",".*")));
        else if (p.contains("*")) pat.add(Pattern.compile("^"+Pattern.quote(p).replace("\\*",".*")+"$"));
        else e.add(p);
        cache.clear();
    }
}
```

## Custom ClassLoader

```java
package dev.example.sandbox.loader;
import dev.example.sandbox.filter.*;
import java.io.*;
import java.net.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.BiFunction;

public class SandboxClassLoader extends URLClassLoader {
    private final SandboxClassFilter filter;
    private final ConcurrentHashMap<String, Class<?>> defined = new ConcurrentHashMap<>();
    private BiFunction<String, byte[], byte[]> transformer;
    private static final String[] R = {"java.lang.reflect","java.io","java.net","java.security","javax.script","sun.","jdk.","com.sun."};

    public SandboxClassLoader(URL[] urls, SandboxClassFilter f) { super(urls, null); this.filter = f; }

    @Override protected Class<?> loadClass(String name, boolean resolve) throws ClassNotFoundException {
        Class<?> c = findLoadedClass(name);
        if (c != null) return c;
        if (filter.checkClass(name) == ClassFilter.Result.DENY) throw new SecurityException("Blocked: "+name);
        for (String p : R) if (name.startsWith(p)) throw new SecurityException("Restricted: "+name);
        try { return getParent().loadClass(name); } catch (ClassNotFoundException e) {}
        if (defined.containsKey(name)) return defined.get(name);
        byte[] bytes = readBytes(name);
        if (transformer != null) bytes = transformer.apply(name, bytes);
        FilterContext.set(filter);
        try { c = defineClass(name, bytes, 0, bytes.length); if (resolve) resolveClass(c); defined.put(name, c); return c; }
        finally { FilterContext.remove(); }
    }

    public void setTransformer(BiFunction<String,byte[],byte[]> t) { this.transformer = t; }

    private byte[] readBytes(String name) throws ClassNotFoundException {
        try (InputStream is = findResource(name.replace('.','/')+".class").openStream(); ByteArrayOutputStream b = new ByteArrayOutputStream()) {
            byte[] buf = new byte[4096]; int n;
            while ((n = is.read(buf)) != -1) b.write(buf, 0, n);
            return b.toByteArray();
        } catch (IOException e) { throw new ClassNotFoundException("Failed to read", e); }
    }
}
```

## TypeWrappers

```java
package dev.example.sandbox.type;
import java.util.*;
import java.util.function.*;

public class TypeWrappers {
    private final Map<Class<?>, TypeAdapter<?,?>> j2s = new IdentityHashMap<>();
    private final List<TypeAdapter<?,?>> adapters = new ArrayList<>();

    public interface TypeAdapter<J,S> { Class<J> javaType(); S toScript(J j); J toJava(S s, Class<J> t); boolean canAdapt(Object v, Class<?> t); }

    public <J,S> void register(TypeAdapter<J,S> a) { j2s.put(a.javaType(), a); adapters.add(a); }

    @SuppressWarnings("unchecked")
    public <S> S wrap(Object o) {
        if (o == null) return null;
        Class<?> c = o.getClass(); TypeAdapter<?,?> a = j2s.get(c);
        if (a != null) return ((TypeAdapter<Object,S>)a).toScript(o);
        for (TypeAdapter<?,?> ad : adapters) if (ad.javaType().isAssignableFrom(c)) return ((TypeAdapter<Object,S>)ad).toScript(o);
        return (S)o;
    }

    @SuppressWarnings("unchecked")
    public <J> J unwrap(Object o, Class<J> t) {
        if (o == null) return null;
        for (TypeAdapter<?,?> a : adapters) if (a.canAdapt(o, t)) return ((TypeAdapter<J,Object>)a).toJava(o, t);
        return t.isInstance(o) ? (J)o : null;
    }

    public <T> Consumer<T> wrapConsumer(Object fn) {
        if (fn instanceof Consumer) return (Consumer<T>)fn;
        return v -> { try { fn.getClass().getMethod("call",Object.class).invoke(fn, v); } catch (Exception e) { throw new RuntimeException(e); }};
    }

    // Builtin: register(new TypeAdapter<Map<String,Object>, Object>() { ... }) for Map, List, Number, String, Boolean, Optional
}
```

## Script Timeout

```java
package dev.example.sandbox.timeout;
import java.util.concurrent.*;

public class ScriptTimeoutController {
    private final ScheduledExecutorService watchdog;
    private final ConcurrentHashMap<Long, ScriptExecution> active = new ConcurrentHashMap<>();
    private final long defaultMs;

    public ScriptTimeoutController(long defaultMs) {
        this.defaultMs = defaultMs;
        this.watchdog = Executors.newSingleThreadScheduledExecutor(r -> { Thread t = new Thread(r, "Watchdog"); t.setDaemon(true); return t; });
    }

    public static class ScriptExecution {
        private final Thread t; private final long deadline;
        private volatile boolean timedOut; private volatile StackTraceElement[] stack;
        ScriptExecution(Thread t, long ms) { this.t = t; deadline = System.currentTimeMillis() + ms; }
        void interruptIfExpired() { if (System.currentTimeMillis()>=deadline&&!timedOut) { timedOut=true; stack=t.getStackTrace(); t.interrupt(); } }
        public boolean isTimedOut() { return timedOut; }
        public StackTraceElement[] getDeadlineStack() { return stack; }
    }

    public ScriptExecution beginExecution(long timeoutMs) {
        ScriptExecution e = new ScriptExecution(Thread.currentThread(), timeoutMs);
        active.put(Thread.currentThread().getId(), e);
        watchdog.scheduleAtFixedRate(e::interruptIfExpired, timeoutMs/2, 100, TimeUnit.MILLISECONDS);
        return e;
    }

    public void endExecution() { active.remove(Thread.currentThread().getId()); }
    public void shutdown() { watchdog.shutdownNow(); }
}
```

## Event Bridge

```java
package dev.example.sandbox.event;
import java.util.*;
import java.util.concurrent.*;

public class ScriptEventBus {
    private final Map<String, List<ScriptEventHandler>> handlers = new ConcurrentHashMap<>();
    private final Map<Class<?>, String> typeMappings = new HashMap<>();

    public interface ScriptEventHandler { String getEventType(); int getPriority(); ScriptEventResult handle(ScriptEvent e); }

    public enum ScriptEventResult { PASS, SUCCESS, INTERRUPT_FALSE, EXIT }

    public static class ScriptEvent {
        private final String type; private final Map<String,Object> data;
        private boolean cancelled; private Object result;
        public ScriptEvent(String type, Map<String,Object> data) { this.type=type; this.data=new HashMap<>(data); }
        public String getType() { return type; }
        public Map<String,Object> getData() { return data; }
        public boolean isCancelled() { return cancelled; }
        public void setCancelled(boolean c) { cancelled = c; }
        public Object getResult() { return result; }
        public void setResult(Object r) { result = r; }
    }

    public void registerEventType(Class<?> fc, String st) { typeMappings.put(fc, st); }

    public void subscribe(String type, ScriptEventHandler h) {
        handlers.computeIfAbsent(type, k -> new CopyOnWriteArrayList<>()).add(h);
        handlers.get(type).sort(Comparator.comparingInt(ScriptEventHandler::getPriority));
    }

    public ScriptEventResult post(String type, Map<String,Object> data) {
        ScriptEvent e = new ScriptEvent(type, data);
        List<ScriptEventHandler> list = handlers.get(type);
        if (list == null) return ScriptEventResult.PASS;
        for (ScriptEventHandler h : list) {
            if (e.isCancelled()) break;
            ScriptEventResult r = h.handle(e);
            if (r == ScriptEventResult.INTERRUPT_FALSE || r == ScriptEventResult.EXIT) return r;
        }
        return ScriptEventResult.PASS;
    }

    public String mapEventType(Class<?> c) { return typeMappings.getOrDefault(c, c.getSimpleName()); }

    public Map<String,Object> toScriptData(Object e) {
        Map<String,Object> d = new HashMap<>(); d.put("eventClass", e.getClass().getName()); d.put("_source", e); return d;
    }
}
```

### Forge→Script Dispatch

```java
package dev.example.sandbox.event;
import net.minecraftforge.eventbus.api.Event;
import net.minecraftforge.eventbus.api.IEventBus;
import java.util.function.Consumer;

public class ForgeEventBridge {
    private final ScriptEventBus s; private final IEventBus f;
    public ForgeEventBridge(ScriptEventBus s, IEventBus f) { this.s = s; this.f = f; }

    public <T extends Event> void register(Class<T> ec, String st) {
        s.registerEventType(ec, st);
        f.addListener((Consumer<T>) event -> {
            var r = s.post(s.mapEventType(ec), s.toScriptData(event));
            if (r == ScriptEventBus.ScriptEventResult.INTERRUPT_FALSE && event.isCancelable()) event.setCanceled(true);
        });
    }
}
```

## E2E Example

```java
package dev.example.sandbox;
import dev.example.sandbox.filter.SandboxClassFilter;
import dev.example.sandbox.timeout.ScriptTimeoutController;
import dev.example.sandbox.type.TypeWrappers;
import dev.example.sandbox.event.ScriptEventBus;
import net.minecraftforge.fml.common.Mod;
import net.minecraftforge.eventbus.api.IEventBus;
import org.apache.logging.log4j.LogManager;
import org.apache.logging.log4j.Logger;
import javax.script.*;
import java.io.*;
import java.nio.file.*;
import java.util.*;

@Mod("example_mod_js")
public class ExampleModJsEngine {
    private static final Logger LOGGER = LogManager.getLogger();
    private final SandboxClassFilter filter = new SandboxClassFilter();
    private final ScriptTimeoutController tc = new ScriptTimeoutController(5000);
    private final ScriptEngine engine;
    private final Path scriptDir = Paths.get("config", "example_mod_js", "scripts");

    public ExampleModJsEngine(IEventBus mb) {
        ScriptEngineManager m = new ScriptEngineManager();
        engine = m.getEngineByName("nashorn") != null ? m.getEngineByName("nashorn") : m.getEngineByName("graal.js");
        engine.put("log", (java.util.function.Consumer<String>) LOGGER::info);
        loadScripts();
    }

    private void loadScripts() {
        try {
            if (!Files.exists(scriptDir)) { Files.createDirectories(scriptDir); return; }
            Files.walk(scriptDir, 1).filter(p -> p.toString().endsWith(".js")).sorted().forEach(this::exec);
        } catch (IOException e) { LOGGER.error("Failed to load scripts", e); }
    }

    private void exec(Path f) {
        var exec = tc.beginExecution(); ScriptContext ctx = new SimpleScriptContext();
        ctx.setAttribute("__file__", f.getFileName().toString(), ScriptContext.ENGINE_SCOPE);
        try (Reader r = Files.newBufferedReader(f)) { engine.eval(r, ctx); }
        catch (Exception e) { LOGGER.error("Script failed: {}", e.getMessage()); }
        finally { tc.endExecution(); }
    }

    public void shutdown() { tc.shutdown(); }
}
```
