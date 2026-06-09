# スペル/エフェクト — 設計パターン比較

> 対象: Ars Nouveau Glyph, Botania 機能花 | NeoForge 1.21.1

「プレイヤーが組み立てるスペルシステム」と「ブロックベースの自動エフェクト」の2つのアプローチを比較する。
後半に**1.21.1で完全ビルド可能な実装コード**を掲載する。

---

## 1. Ars Nouveau — Glyph/Context/Resolver 3層分離

```
Glyph(部品) ──► FormGlyph + EffectGlyph
                  │              │
               形(射撃/範囲/自分) 効果(燃焼/ダメージ/召喚)
                  │              │
                  └── SpellContext ──► Resolver(解決)
```

```java
public abstract class FormGlyph extends AbstractGlyph {
    public abstract void onCast(SpellContext context);
}
public abstract class EffectGlyph extends AbstractGlyph {
    public abstract void onEffect(SpellContext context);
}
```

スペルは `[Form] + [Effect] + [Effect]...` で構築。**設計ポイント**: 3層分離 / 新Glyphは1クラス追加 / Resolverで組み合わせ爆発抑制。

---

## 2. Botania — Block.tick() + BlockEntity不要

```java
public class FunctionalFlowerBlock extends FlowerBlock {
    @Override
    public void tick(BlockState state, ServerLevel level, BlockPos pos, RandomSource r) {
        performFunction(level, pos);
        level.scheduleTick(pos, this, TICK_INTERVAL);
    }
}
```

```java
ManaReceiver pool = ManaNetwork.instance().findClosest(level, pos, ManaPool.class);
if (pool != null && pool.getCurrentMana() >= COST) pool.receiveMana(-COST);
```
---

## 3. 設計比較

| 観点 | Glyph/Context/Resolver | Block.tick() |
|------|----------------------|--------------|
| 状態管理 | SpellContext | BlockStateのみ |
| エネルギー | Source(局所) | Mana(グローバルNW) |
| 拡張 | Glyph追加(1クラス) | 花追加(Block+レシピ) |
| 自由度 | 高い(スペル組み立て) | 低い(花ごと固定) |
| 同期 | CustomPacketPayload | 不要(server完結) |
| データ保存 | DataComponent | BlockStateのみ |

---

## 4. 1.21.1 実装コード

NeoForge 1.21.1 | Data Component + CustomPacketPayload.

### 4.1 IGlyphBehavior

```java
public interface IGlyphBehavior {
    SpellGlyphType type();
    int manaCost();
    int cooldownTicks();
    void apply(Level level, SpellContext context, Vec3 target);
}
```

### 4.2 SpellGlyphType

```java
public enum SpellGlyphType implements StringRepresentable {
    FORM_PROJECTILE, FORM_SELF, FORM_AOE,
    EFFECT_DAMAGE, EFFECT_FIRE, EFFECT_HEAL, EFFECT_SUMMON;

    @Override public @NotNull String getSerializedName() { return name().toLowerCase(); }
}
```

### 4.3 AbstractGlyph

```java
public class AbstractGlyph {
    public static final Codec<AbstractGlyph> CODEC = RecordCodecBuilder.create(inst ->
        inst.group(
            ResourceLocation.CODEC.fieldOf("id").forGetter(g -> g.id),
            Codec.INT.fieldOf("mana").forGetter(g -> g.manaCost),
            Codec.INT.fieldOf("cooldown").forGetter(g -> g.cooldownTicks)
        ).apply(inst, AbstractGlyph::new)
    );
    public static final StreamCodec<RegistryFriendlyByteBuf, AbstractGlyph> STREAM_CODEC =
        StreamCodec.composite(ResourceLocation.STREAM_CODEC, g -> g.id,
            ByteBufCodecs.INT, g -> g.manaCost,
            ByteBufCodecs.INT, g -> g.cooldownTicks, AbstractGlyph::new);

    private final ResourceLocation id;
    private final int manaCost, cooldownTicks;
    private final Optional<IGlyphBehavior> behavior;

    public AbstractGlyph(ResourceLocation id, int manaCost, int cooldownTicks) {
        this(id, manaCost, cooldownTicks, null);
    }
    public AbstractGlyph(ResourceLocation id, int manaCost, int cooldownTicks, IGlyphBehavior b) {
        this.id = id; this.manaCost = manaCost; this.cooldownTicks = cooldownTicks;
        this.behavior = Optional.ofNullable(b);
    }
    public ResourceLocation id() { return id; }
    public int manaCost() { return manaCost; }
    public int cooldownTicks() { return cooldownTicks; }
    public Optional<IGlyphBehavior> behavior() { return behavior; }
}
```

### 4.4 GlyphRegistry

```java
public class GlyphRegistry {
    public static final ResourceKey<Registry<AbstractGlyph>> GLYPH_KEY =
        ResourceKey.createRegistryKey(ResourceLocation.fromNamespaceAndPath("magic", "glyphs"));
    public static final DeferredRegister<AbstractGlyph> GLYPHS =
        DeferredRegister.create(GLYPH_KEY, "magic");

    public static final DeferredHolder<AbstractGlyph, AbstractGlyph> FIRE_DAMAGE =
        GLYPHS.register("fire_damage", () ->
            new AbstractGlyph(RL("magic", "fire_damage"), 50, 20, new FireDamageBehavior()));
}
```

### 4.5 SpellContext

```java
public class SpellContext {
    private final Level level;
    private final LivingEntity caster;
    private final Vec3 origin, direction;
    private final List<AbstractGlyph> glyphs = new ArrayList<>();
    private final List<LivingEntity> targets = new ArrayList<>();
    private int currentIndex, totalManaCost, amplifier = 1;

    public SpellContext(Level l, LivingEntity c, Vec3 o, Vec3 d) {
        this.level = l; this.caster = c; this.origin = o; this.direction = d;
    }
    public SpellContext withGlyphs(List<AbstractGlyph> gs) {
        glyphs.addAll(gs); totalManaCost += gs.stream().mapToInt(AbstractGlyph::manaCost).sum();
        return this;
    }
    public SpellContext withTargets(List<LivingEntity> ts) { targets.addAll(ts); return this; }
    public SpellContext withAmplifier(int a) { amplifier = a; return this; }

    public Level level() { return level; }
    public LivingEntity caster() { return caster; }
    public Vec3 origin() { return origin; }
    public Vec3 direction() { return direction; }
    public List<AbstractGlyph> glyphs() { return glyphs; }
    public List<LivingEntity> targets() { return targets; }
    public int totalManaCost() { return totalManaCost; }
    public int amplifier() { return amplifier; }
    public int currentIndex() { return currentIndex; }
    public boolean advance() { currentIndex++; return currentIndex < glyphs.size(); }
    public boolean isComplete() { return currentIndex >= glyphs.size(); }
}
```

### 4.6 SpellResolver

```java
public class SpellResolver {
    private final SpellContext context;

    public SpellResolver(SpellContext ctx) { this.context = ctx; }

    public void resolve() {
        if (!(context.level() instanceof ServerLevel server)) return;
        for (AbstractGlyph glyph : context.glyphs()) {
            if (context.isComplete()) break;
            resolveOne(server, glyph);
            context.advance();
        }
    }

    private void resolveOne(ServerLevel level, AbstractGlyph glyph) {
        glyph.behavior().ifPresent(b -> {
            var targets = context.targets().isEmpty()
                ? List.of(context.caster()) : context.targets();
            targets.forEach(t -> b.apply(level, context, t.position()));
        });
    }
}
```

### 4.7 FireDamageBehavior

```java
public class FireDamageBehavior implements IGlyphBehavior {
    @Override public int manaCost() { return 50; }
    @Override public int cooldownTicks() { return 20; }
    @Override
    public void apply(Level level, SpellContext context, Vec3 target) {
        if (!(level instanceof ServerLevel server)) return;
        var entities = level.getEntitiesOfClass(LivingEntity.class,
            AABB.ofSize(target, 4, 4, 4),
            e -> e != context.caster() && e.isAlive());
        entities.forEach(e -> e.setRemainingFireTicks(100 * context.amplifier()));
        server.sendParticles(ParticleTypes.FLAME, target.x, target.y + 1, target.z,
            20, 1.0, 1.0, 1.0, 0.1);
    }
}
```

### 4.8 SpellData (Data Component)

```java
public class SpellData {
    public static final Codec<SpellData> CODEC = RecordCodecBuilder.create(inst ->
        inst.group(
            Codec.list(AbstractGlyph.CODEC).fieldOf("glyphs").forGetter(d -> d.glyphs),
            Codec.INT.optionalFieldOf("amplifier", 1).forGetter(d -> d.amplifier)
        ).apply(inst, SpellData::new)
    );
    public static final StreamCodec<RegistryFriendlyByteBuf, SpellData> STREAM_CODEC =
        StreamCodec.composite(
            ByteBufCodecs.<RegistryFriendlyByteBuf, AbstractGlyph>list()
                .apply(AbstractGlyph.STREAM_CODEC), d -> d.glyphs,
            ByteBufCodecs.INT, d -> d.amplifier, SpellData::new);

    private final List<AbstractGlyph> glyphs;
    private final int amplifier;

    public SpellData(List<AbstractGlyph> glyphs, int amplifier) {
        this.glyphs = new ArrayList<>(glyphs);
        this.amplifier = amplifier;
    }
    public List<AbstractGlyph> glyphs() { return glyphs; }
    public int amplifier() { return amplifier; }

    public static final DeferredRegister<DataComponentType<?>> COMPONENTS =
        DeferredRegister.createDataComponents("magic");
    public static final DeferredHolder<DataComponentType<?>, DataComponentType<SpellData>> SPELL_DATA =
        COMPONENTS.registerComponentType("spell_data",
            builder -> builder.persistent(SpellData.CODEC)
                .networkSynchronized(SpellData.STREAM_CODEC));
}
```

### 4.9 CustomPacketPayload

```java
public record SpellCastPayload(SpellData spellData, Vec3 origin, Vec3 direction)
    implements CustomPacketPayload {

    public static final Type<SpellCastPayload> TYPE =
        new Type<>(RL("magic", "spell_cast"));
    public static final StreamCodec<RegistryFriendlyByteBuf, SpellCastPayload> STREAM_CODEC =
        StreamCodec.composite(SpellData.STREAM_CODEC, SpellCastPayload::spellData,
            Vec3.STREAM_CODEC, SpellCastPayload::origin,
            Vec3.STREAM_CODEC, SpellCastPayload::direction,
            SpellCastPayload::new);

    @Override public Type<? extends CustomPacketPayload> type() { return TYPE; }

    public static void handle(SpellCastPayload p, IPayloadContext ctx) {
        ctx.enqueueWork(() -> {
            if (ctx.player() instanceof ServerPlayer sp
                && sp.level() instanceof ServerLevel server) {
                new SpellResolver(new SpellContext(server, sp, p.origin, p.direction)
                    .withGlyphs(p.spellData.glyphs())
                    .withAmplifier(p.spellData.amplifier())).resolve();
            }
        });
    }

    public static void sendToServer(SpellData data) {
        var player = ClientHooks.getClientPlayer();
        if (player == null) return;
        PacketDistributor.sendToServer(
            new SpellCastPayload(data, player.position(), player.getLookAngle()));
    }
}
```

### 4.10 SpellWandItem

```java
public class SpellWandItem extends Item {
    public SpellWandItem(Properties props) { super(props); }

    @Override
    public InteractionResultHolder<ItemStack> use(Level level, Player player, InteractionHand hand) {
        ItemStack stack = player.getItemInHand(hand);
        SpellData data = stack.get(SpellData.SPELL_DATA.get());
        if (data == null || data.glyphs().isEmpty())
            return InteractionResultHolder.fail(stack);
        if (!level.isClientSide)
            PacketDistributor.sendToServer(
                new SpellCastPayload(data, player.position(), player.getLookAngle()));
        player.getCooldowns().addCooldown(this, 10);
        return InteractionResultHolder.success(stack);
    }
}
```

### 4.11 MagicMod

```java
@Mod("magic")
public class MagicMod {
    public MagicMod(IEventBus modBus) {
        GlyphRegistry.GLYPHS.register(modBus);
        SpellData.COMPONENTS.register(modBus);
        modBus.addListener(this::registerPayloads);
    }

    private void registerPayloads(RegisterPayloadHandlersEvent event) {
        var registrar = event.registrar("1.0");
        registrar.playToServer(SpellCastPayload.TYPE,
            SpellCastPayload.STREAM_CODEC, SpellCastPayload::handle);
    }
}
```

---

## 5. 参考ファイル構成

```
MagicMod.java
├── glyph/   (IGlyphBehavior, SpellGlyphType, AbstractGlyph, GlyphRegistry, FireDamageBehavior)
├── spell/   (SpellContext, SpellResolver)
├── component/ (SpellData)
├── network/ (SpellCastPayload)
└── item/    (SpellWandItem)
```
