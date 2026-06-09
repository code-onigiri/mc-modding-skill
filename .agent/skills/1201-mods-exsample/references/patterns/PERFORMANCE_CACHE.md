# パフォーマンス/キャッシュ — 非自明な設計パターン

## 概要

大規模Modが直面するパフォーマンス課題への実践的解決策。レシピルックアップ最適化・遅延初期化・ネットワーク同期軽量化・並列処理。

## パターン一覧

### 1. RecipeDB 木構造インデックス (GregTech)

- バニラの逐次スキャンに代わる独自レシピ検索エンジン
- `Branch` 木構造で材料をインデックス化 → O(1) / O(log n) 検索
- 複数キー（アイテム/流体/タグ）で同時インデックス
- ステージング対応（`StagingRecipeDB`）
- 参照: GregTech `RecipeDB.java`, `Branch.java`

### 2. 入力キャッシュ階層 (Mekanism)

- レシピタイプごとに入力キャッシュを保持（`SingleInputRecipeCache` / `DoubleInput` / `TripleInput` / `EitherSide`）
- ハッシュマップベースのO(1)ルックアップ
- リロード時にフラッシュ（`ReloadListener`）
- 参照: Mekanism `IInputRecipeCache.java`, 各キャッシュ実装

### 3. RecipeCapability マルチ入力パターン (GregTech)

- `RecipeCapability<T>` で入出力の型を統一（アイテム/流体/エネルギー）
- `GTRecipeType` は `maxInputs`/`maxOutputs` をCapability型ごとのMapで保持
- すべてのレシピは `RecipeCapability` のタグ付きunionとして設計
- 参照: GregTech `GTRecipeType.java`, `RecipeCapability.java`

### 4. LazyTagLookup 遅延タグ解決 (Mekanism)

- タグ参照を `Lazy<ITag<TYPE>>` でラップし、レジストリ準備完了まで解決を遅延
- @ObjectHolder的な早期タグアクセス問題を回避
- 参照: Mekanism `LazyTagLookup.java`

### 5. Lazy with 有効期限 (KubeJS)

- 通常のSupplier + 時刻ベースの有効期限
- `Lazy.of(supplier, expiresInMs)` → 期限切れで再計算
- 参照: KubeJS `Lazy.java`

### 6. ForkJoinPool 並列レシピ処理

- 専用スレッドプールでレシピ適用を並列化
- カスタムThreadFactory + 例外ラッパー

### 7. DynamicHandler メモリ効率 (Mekanism)

- ラムダでタンク構成を指定 → 継承よりインスタンス数削減
- 不要なタンクオブジェクトの生成を回避
- 参照: Mekanism `DynamicHandler.java`

### 8. PacketHandler 方向別整列 (Mekanism)

- `to_client/` / `to_server/` サブパッケージでパケットを明確に分離
- 送信方向の間違いをコンパイル時に防止
- バージョン完全一致プロトコル（`Version` クラスによる厳格チェック）

### 9. EnumMap による効率的方向管理 (Mekanism)

- `EnumMap<RelativeSide, List<TANK>>` で方向→タンクのマッピング
- 通常のHashMapより高速（ordinalベースの配列アクセス）
- 参照: Mekanism `BasicHolder.java`

## BlockEntityキャッシュ/パフォーマンスパターン

### A. BE内キャッシュ戦略

```java
public class ProcessingBE extends BlockEntity {
    private Recipe cachedRecipe;
    private final Map<Direction, LazyOptional<?>> neighborCache = new EnumMap<>(Direction.class);
    private NetworkRef networkCache;
    @OnlyIn(Dist.CLIENT)
    private RenderData renderCache;
}
```

### B. ティック最適化パターン

- フラグベース遅延更新 (Create): networkDirty → nextTickで再計算
- lazyTick (Create Behaviour): N Tickごとに動作 (default 20Tick=1s)
- イベント駆動 (Mekanism): 変化時のみパケット送信
- チャンクアクティベーション考慮: inactive時はティックを完全停止

### 10. ConcurrentHashMap + LRU + TTL + Size Limit
```java
public class ConcurrentLruCache<K, V> {
    final ConcurrentHashMap<K, TimedEntry<V>> map = new ConcurrentHashMap<>();
    final ConcurrentLinkedDeque<K> order = new ConcurrentLinkedDeque<>();
    final int maxSize;
    final long ttlNanos;
    public ConcurrentLruCache(int maxSize, long ttl, TimeUnit unit) { this.maxSize = maxSize; this.ttlNanos = unit.toNanos(ttl); }
    public V get(K key, Function<K, V> loader) {
        TimedEntry<V> e = map.get(key);
        if (e != null && !e.expired()) { order.remove(key); order.addFirst(key); return e.value; }
        V v = loader.apply(key); put(key, v); return v;
    }
    public void put(K key, V value) {
        map.put(key, new TimedEntry<>(value, System.nanoTime() + ttlNanos));
        order.remove(key); order.addFirst(key);
        while (map.size() > maxSize) { K k = order.pollLast(); if (k != null) map.remove(k); }
    }
    public void evictExpired() { long now = System.nanoTime(); order.forEach(k -> { TimedEntry<V> e = map.get(k); if (e != null && e.expired(now)) { map.remove(k); order.remove(k); } }); }
    public int size() { return map.size(); }
    public void clear() { map.clear(); order.clear(); }
    record TimedEntry<V>(V value, long deadline) { boolean expired() { return System.nanoTime() >= deadline; } boolean expired(long now) { return now >= deadline; } }
}
```
### 11. LoadingCache / CacheBuilder Pattern
```java
public final class CacheBuilder<K, V> {
    private Function<K, V> loader = k -> { throw new RuntimeException(); };
    private int maxSize = Integer.MAX_VALUE;
    private long ttlNanos = Long.MAX_VALUE;
    public CacheBuilder<K, V> loader(Function<K, V> l) { this.loader = l; return this; }
    public CacheBuilder<K, V> maxSize(int m) { this.maxSize = m; return this; }
    public CacheBuilder<K, V> expireAfterWrite(long t, TimeUnit u) { this.ttlNanos = u.toNanos(t); return this; }
    public LoadingCache<K, V> build() { return new LoadingCache<>(loader, maxSize, ttlNanos); }
}
public class LoadingCache<K, V> {
    final ConcurrentHashMap<K, V> cache = new ConcurrentHashMap<>();
    final ConcurrentHashMap<K, Long> deadlines = new ConcurrentHashMap<>();
    final ConcurrentLinkedDeque<K> order = new ConcurrentLinkedDeque<>();
    final Function<K, V> loader; final int maxSize; final long ttlNanos;
    LoadingCache(Function<K, V> l, int m, long t) { this.loader = l; this.maxSize = m; this.ttlNanos = t; }
    public V get(K key) {
        V v = cache.get(key); Long d = deadlines.get(key);
        if (v != null && d != null && d > System.nanoTime()) { order.remove(key); order.addFirst(key); return v; }
        v = loader.apply(key); cache.put(key, v); deadlines.put(key, System.nanoTime() + ttlNanos);
        order.addFirst(key); while (cache.size() > maxSize) { K k = order.pollLast(); if (k != null) { cache.remove(k); deadlines.remove(k); } }
        return v;
    }
    public void invalidate(K key) { cache.remove(key); deadlines.remove(key); order.remove(key); }
    public void invalidateAll() { cache.clear(); deadlines.clear(); order.clear(); }
    public int size() { return cache.size(); }
}
```
### 12. Computed Cache with Invalidate-on-Change
```java
public class ComputedCache<K, V> {
    final ConcurrentHashMap<K, V> cache = new ConcurrentHashMap<>();
    final ConcurrentHashMap<K, Long> versions = new ConcurrentHashMap<>();
    final Function<K, V> computer;
    final ToLongFunction<K> versionProvider;
    public ComputedCache(Function<K, V> c, ToLongFunction<K> vp) { this.computer = c; this.versionProvider = vp; }
    public V get(K key) {
        long cur = versionProvider.applyAsLong(key); Long cached = versions.get(key);
        if (cached != null && cached == cur) { return cache.get(key); }
        V v = computer.apply(key); cache.put(key, v); versions.put(key, cur); return v;
    }
    public void invalidate(K key) { cache.remove(key); versions.remove(key); }
    public void invalidateAll() { cache.clear(); versions.clear(); }
    public int size() { return cache.size(); }
}
```
### 13. Caffeine Cache Integration
```java
public class CaffeineBECache {
    final Cache<BlockPos, BlockEntity> cache;
    public CaffeineBECache(int maxSize, long ttlSeconds) {
        this.cache = Caffeine.newBuilder().maximumSize(maxSize).expireAfterWrite(ttlSeconds, TimeUnit.SECONDS).recordStats().build();
    }
    public BlockEntity get(BlockPos p, Function<BlockPos, BlockEntity> l) { return cache.get(p, l); }
    public void invalidate(BlockPos p) { cache.invalidate(p); }
    public void invalidateAll() { cache.invalidateAll(); }
    public CacheStats stats() { return cache.stats(); }
    public double hitRate() { return cache.stats().hitRate(); }
    public long estimatedSize() { return cache.estimatedSize(); }
}
```
### 14. Cache Metrics
```java
public class MonitoredCache<K, V> {
    final ConcurrentHashMap<K, V> store = new ConcurrentHashMap<>();
    final AtomicLong hits = new AtomicLong(); final AtomicLong misses = new AtomicLong();
    public V get(K key, Function<K, V> loader) { V v = store.get(key); if (v != null) { hits.incrementAndGet(); return v; } misses.incrementAndGet(); v = loader.apply(key); store.put(key, v); return v; }
    public void put(K key, V value) { store.put(key, value); }
    public void remove(K key) { store.remove(key); }
    public double hitRate() { long t = hits.get() + misses.get(); return t == 0 ? 0.0 : (double) hits.get() / t; }
    public long hitCount() { return hits.get(); } public long missCount() { return misses.get(); } public int size() { return store.size(); }
    public void clear() { store.clear(); hits.set(0); misses.set(0); }
    public void resetStats() { hits.set(0); misses.set(0); }
    public MetricsSnapshot snapshot() { return new MetricsSnapshot(hits.get(), misses.get(), store.size()); }
    public record MetricsSnapshot(long hits, long misses, int size) { public double hitRate() { long t = hits + misses; return t == 0 ? 0.0 : (double) hits / t; } }
}
```
### 15. Thread-Safe Snapshot Iteration
```java
public class SnapshotCache<K, V> {
    final ConcurrentHashMap<K, V> writeCache = new ConcurrentHashMap<>();
    public V get(K key) { return writeCache.get(key); }
    public void put(K key, V value) { writeCache.put(key, value); }
    public void remove(K key) { writeCache.remove(key); }
    public Map<K, V> immutableSnapshot() { return Map.copyOf(writeCache); }
    public List<V> copyValues() { return List.copyOf(writeCache.values()); }
    public void forEach(BiConsumer<K, V> a) { writeCache.forEach(1, a); }
    public Stream<Map.Entry<K, V>> stream() { return writeCache.entrySet().stream().collect(Collectors.toUnmodifiableList()).stream(); }
    public void clear() { writeCache.clear(); }
    public int size() { return writeCache.size(); }
}
```
### 16. World-Unload Aware Cache
```java
public class WorldCacheManager {
    final ConcurrentHashMap<String, CacheRegion> regions = new ConcurrentHashMap<>();
    static String key(Level l) { return l.dimension().location().toString(); }
    static class CacheRegion {
        final ConcurrentHashMap<BlockPos, Object> store = new ConcurrentHashMap<>();
        <V> V get(BlockPos p) { return (V) store.get(p); }
        <V> void put(BlockPos p, V v) { store.put(p, v); }
        void remove(BlockPos p) { store.remove(p); }
        void clear() { store.clear(); }
        int size() { return store.size(); }
    }
    public <V> V get(Level l, BlockPos p) { CacheRegion r = regions.get(key(l)); return r != null ? r.get(p) : null; }
    public <V> void put(Level l, BlockPos p, V v) { regions.computeIfAbsent(key(l), k -> new CacheRegion()).put(p, v); }
    public void onWorldUnload(Level l) { regions.remove(key(l)); }
    public void invalidate(Level l, BlockPos p) { CacheRegion r = regions.get(key(l)); if (r != null) r.remove(p); }
    public void clearAll() { regions.clear(); }
    public int totalSize() { return regions.values().stream().mapToInt(r -> r.size()).sum(); }
}
```
### 17. BlockPos → BE Cache with Chunk Invalidation
```java
public class ChunkedBECache {
    final ConcurrentHashMap<Long, Map<BlockPos, BlockEntity>> byChunk = new ConcurrentHashMap<>();
    static long ck(BlockPos p) { return ChunkPos.asLong(p.getX() >> 4, p.getZ() >> 4); }
    public BlockEntity get(BlockPos p) { Map<BlockPos, BlockEntity> c = byChunk.get(ck(p)); return c != null ? c.get(p) : null; }
    public void put(BlockPos p, BlockEntity be) { byChunk.computeIfAbsent(ck(p), k -> new ConcurrentHashMap<>()).put(p, be); }
    public void remove(BlockPos p) { Map<BlockPos, BlockEntity> c = byChunk.get(ck(p)); if (c != null) c.remove(p); }
    public void invalidateChunk(ChunkPos p) { byChunk.remove(p.toLong()); }
    public void invalidateChunk(int x, int z) { byChunk.remove(ChunkPos.asLong(x, z)); }
    public Collection<BlockEntity> allInChunk(ChunkPos p) { Map<BlockPos, BlockEntity> c = byChunk.get(p.toLong()); return c != null ? c.values() : List.of(); }
    public void clear() { byChunk.clear(); }
    public int size() { return byChunk.values().stream().mapToInt(Map::size).sum(); }
}
```
### 18. Lazy Initialization Patterns
```java
public final class LazyPatterns {
    private LazyPatterns() {}
    public static <T> Supplier<T> dcl(Supplier<T> s) { return new Supplier<T>() { volatile T instance; public T get() { T r = instance; if (r == null) { synchronized (this) { r = instance; if (r == null) { instance = r = s.get(); } } } return r; } }; }
    public static <T> Supplier<T> ttl(Supplier<T> s, long ttl, TimeUnit u) { return new Supplier<T>() { volatile T instance; volatile long deadline; public T get() { T r = instance; if (r == null || System.nanoTime() >= deadline) { synchronized (this) { r = instance; if (r == null || System.nanoTime() >= deadline) { instance = r = s.get(); deadline = System.nanoTime() + u.toNanos(ttl); } } } return r; } }; }
    public static <K, V> Function<K, V> memoize(Function<K, V> l) { return new Function<K, V>() { final ConcurrentHashMap<K, V> c = new ConcurrentHashMap<>(); public V apply(K key) { return c.computeIfAbsent(key, l); } }; }
}
```
### 19. Complete BE Cache (TTL + LRU + Metrics)
```java
public class CompleteBECache {
    final ConcurrentHashMap<BlockPos, TimedEntry> entries = new ConcurrentHashMap<>();
    final ConcurrentLinkedDeque<BlockPos> order = new ConcurrentLinkedDeque<>();
    final int maxSize; final long ttlNanos;
    final AtomicLong hits = new AtomicLong(); final AtomicLong misses = new AtomicLong();
    final ScheduledExecutorService cleaner;
    public CompleteBECache(int maxSize, long ttl, TimeUnit unit) {
        this.maxSize = maxSize; this.ttlNanos = unit.toNanos(ttl);
        this.cleaner = Executors.newSingleThreadScheduledExecutor(r -> { Thread t = new Thread(r, "be-cache"); t.setDaemon(true); return t; });
        this.cleaner.scheduleAtFixedRate(this::evictExpired, 1, 1, TimeUnit.MINUTES);
    }
    public BlockEntity get(BlockPos p, Function<BlockPos, BlockEntity> l) {
        TimedEntry e = entries.get(p); if (e != null && !e.expired()) { hits.incrementAndGet(); order.remove(p); order.addFirst(p); return e.value; }
        misses.incrementAndGet(); BlockEntity v = l.apply(p);
        if (v != null) { entries.put(p, new TimedEntry(v, System.nanoTime() + ttlNanos)); order.remove(p); order.addFirst(p); while (entries.size() > maxSize) { BlockPos k = order.pollLast(); if (k != null) entries.remove(k); } }
        return v;
    }
    public void invalidate(BlockPos p) { entries.remove(p); order.remove(p); }
    public void invalidateChunk(int cx, int cz) { entries.forEachKey(1, p -> { if ((p.getX() >> 4) == cx && (p.getZ() >> 4) == cz) { entries.remove(p); order.remove(p); } }); }
    public void onWorldUnload() { entries.clear(); order.clear(); hits.set(0); misses.set(0); }
    void evictExpired() { long now = System.nanoTime(); order.forEach(p -> { TimedEntry e = entries.get(p); if (e != null && e.expired(now)) { entries.remove(p); order.remove(p); } }); }
    public double hitRate() { long t = hits.get() + misses.get(); return t == 0 ? 1.0 : (double) hits.get() / t; }
    public long hitCount() { return hits.get(); } public long missCount() { return misses.get(); } public int size() { return entries.size(); }
    public Map<BlockPos, BlockEntity> snapshot() { var c = new HashMap<BlockPos, BlockEntity>(); entries.forEach((p, e) -> c.put(p, e.value)); return c; }
    public void shutdown() { cleaner.shutdown(); onWorldUnload(); }
    record TimedEntry(BlockEntity value, long deadline) { boolean expired() { return System.nanoTime() >= deadline; } boolean expired(long now) { return now >= deadline; } }
}
```
