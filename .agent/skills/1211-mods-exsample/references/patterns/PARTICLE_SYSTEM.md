# パーティクルシステム — 実装ガイド

> 対象: NeoForge 1.21.1
> カスタムパーティクルを実装するための完全なライフサイクル

## 概要

```
ParticleType登録 → Particleクラス実装 → ParticleProvider+Factory
  → テクスチャ/JSON配置 → スポーンコード → (任意)ネットワーク同期(Payload)
```

---

## 1. ParticleType 登録

### 1.1 シンプルなParticleType (データ不要)

```java
public class ParticleInit {
    public static final DeferredRegister<ParticleType<?>> PARTICLE_TYPES =
        DeferredRegister.create(Registries.PARTICLE_TYPE, MOD_ID);
    public static final Supplier<SimpleParticleType> GLOW_SPARK =
        PARTICLE_TYPES.register("glow_spark", () -> new SimpleParticleType(false));
}
```

### 1.2 データ付きParticleType (ParticleOptions + Codec/StreamCodec)

1.21.1では`ParticleType`コンストラクタに`MapCodec`+`StreamCodec`が必須。

```java
public class GlowParticleOptions implements ParticleOptions {
    public static final MapCodec<GlowParticleOptions> CODEC = RecordCodecBuilder.mapCodec(inst -> inst.group(
        Codec.INT.fieldOf("color").forGetter(o -> o.color),
        Codec.FLOAT.fieldOf("scale").forGetter(o -> o.scale)
    ).apply(inst, GlowParticleOptions::new));
    public static final StreamCodec<ByteBuf, GlowParticleOptions> STREAM_CODEC = StreamCodec.composite(
        ByteBufCodecs.VAR_INT, o -> o.color,
        ByteBufCodecs.FLOAT, o -> o.scale,
        GlowParticleOptions::new
    );
    private final int color;
    private final float scale;
    public GlowParticleOptions(int color, float scale) { this.color = color; this.scale = scale; }
    @Override public ParticleType<?> getType() { return ParticleInit.GLOW_PARTICLE.get(); }
    @Override public void writeToNetwork(FriendlyByteBuf buf) { STREAM_CODEC.encode(buf, this); }
    @Override public String writeToString() { return String.format("%d %.2f", color, scale); }
}

public class GlowParticleType extends ParticleType<GlowParticleOptions> {
    public GlowParticleType() { super(false, GlowParticleOptions.CODEC, GlowParticleOptions.STREAM_CODEC); }
}

public static final Supplier<ParticleType<GlowParticleOptions>> GLOW_PARTICLE =
    PARTICLE_TYPES.register("glow_particle", GlowParticleType::new);
```

| 種類 | データ | 用途 |
|------|--------|------|
| `SimpleParticleType` | なし | 煙・輝き・打破 |
| 独自`ParticleType<T>` + `ParticleOptions` | 任意 | 色指定発光・軌跡 |

---

## 2. Particle クラス実装

### 2.1 TextureSheetParticle 継承 (標準)

```java
public class GlowSparkParticle extends TextureSheetParticle {
    private final SpriteSet sprites;
    private final float initialScale;

    protected GlowSparkParticle(ClientLevel level, double x, double y, double z,
                                 double vx, double vy, double vz,
                                 int color, float scale, SpriteSet sprites) {
        super(level, x, y, z, vx, vy, vz);
        this.sprites = sprites;
        this.initialScale = scale;
        this.gravity = 0.1f;
        this.friction = 0.9f;
        this.lifetime = 30 + random.nextInt(20);
        this.quadSize = scale * 0.5f;
        this.rCol = ((color >> 16) & 0xFF) / 255f;
        this.gCol = ((color >> 8) & 0xFF) / 255f;
        this.bCol = (color & 0xFF) / 255f;
        this.xd = vx + (random.nextDouble() - 0.5) * 0.1;
        this.yd = vy + random.nextDouble() * 0.1;
        this.zd = vz + (random.nextDouble() - 0.5) * 0.1;
        this.setSpriteFromAge(sprites);
    }

    @Override
    public void tick() {
        super.tick();
        float lifeRatio = (float) this.age / this.lifetime;
        this.alpha = 1.0f - lifeRatio * lifeRatio;
        float scaleFactor = 1.0f + (float)Math.sin(lifeRatio * Math.PI) * 0.3f;
        this.quadSize = initialScale * 0.5f * scaleFactor;
        this.setSpriteFromAge(sprites);
    }

    @Override
    public ParticleRenderType getRenderType() { return ParticleRenderType.PARTICLE_SHEET_TRANSLUCENT; }

    @Override
    protected int getLightColor(float partialTick) { return 0xF000F0; }
}
```

### 主要オーバーライド

| メソッド | 用途 | デフォルト |
|----------|------|-----------|
| `tick()` | 位置/色/サイズ更新 | 摩擦+重力 |
| `getRenderType()` | レンダリングモード | `PARTICLE_SHEET_OPAQUE` |
| `getLightColor()` | 発光量制御 | ブロック光照度 |
| `getQuadSize()` | パーティクルサイズ | `quadSize`フィールド |

---

## 3. ParticleProvider + SpriteSet

```java
public class GlowSparkProvider implements ParticleProvider<SimpleParticleType> {
    private final SpriteSet sprites;
    public GlowSparkProvider(SpriteSet sprites) { this.sprites = sprites; }
    @Override
    public Particle createParticle(SimpleParticleType type, ClientLevel level,
                                    double x, double y, double z,
                                    double vx, double vy, double vz) {
        return new GlowSparkParticle(level, x, y, z, vx, vy, vz, 0xFFFFFF, 1.0f, this.sprites);
    }
}
```

データ付きの場合、`ParticleProvider<GlowParticleOptions>` を実装し、`options.color()` / `options.scale()` をコンストラクタに渡す。

**登録 (クライアント側のみ)**:
```java
@Mod.EventBusSubscriber(modid = MOD_ID, bus = Mod.EventBusSubscriber.Bus.MOD, value = Dist.CLIENT)
public class ClientParticleHandler {
    @SubscribeEvent
    public static void registerParticleFactories(RegisterParticleProvidersEvent event) {
        event.registerSpriteSet(ParticleInit.GLOW_SPARK.get(), GlowSparkProvider::new);
        event.registerSpriteSet(ParticleInit.GLOW_PARTICLE.get(), GlowParticleProvider::new);
    }
}
```

---

## 4. テクスチャ設定

### 4.1 ファイル構成

```
src/main/resources/assets/modid/textures/particle/
  ├── glow_spark.png
  ├── glow_trail_0.png
  ├── glow_trail_1.png
  └── glow_trail_2.png
```

推奨サイズ: 8x8〜32x32 (2の累乗)、透過PNG。

### 4.2 particles.json

```json
{
  "glow_spark": { "textures": ["modid:glow_spark"] },
  "glow_trail": { "textures": ["modid:glow_trail_0", "modid:glow_trail_1", "modid:glow_trail_2"] }
}
```

配置: `assets/modid/particles.json`。キー名 = レジストリ名と一致。
複数テクスチャ = フレームアニメーション。`setSpriteFromAge(sprites)` で自動補間。

---

## 5. パーティクルスポーン

### 5.1 Block / Entity

```java
// Block: animateTick()
@Override
public void animateTick(BlockState state, Level level, BlockPos pos, RandomSource random) {
    level.addParticle(ParticleInit.GLOW_SPARK.get(),
        pos.getX() + random.nextDouble(), pos.getY() + random.nextDouble(), pos.getZ() + random.nextDouble(),
        0, 0.05, 0);
}

// Entity: isClientSide チェック
public void spawnParticles() {
    if (level.isClientSide) {
        for (int i = 0; i < 3; i++) {
            level.addParticle(ParticleInit.GLOW_SPARK.get(),
                getX() + random.nextDouble() - 0.5, getY() + random.nextDouble(), getZ() + random.nextDouble() - 0.5,
                random.nextGaussian() * 0.02, random.nextGaussian() * 0.02, random.nextGaussian() * 0.02);
        }
    }
}
```

### 5.2 addParticle vs addAlwaysVisibleParticle

| メソッド | 距離制限 | 用途 |
|----------|---------|------|
| `addParticle` | 32ブロック以内 | 通常エフェクト |
| `addAlwaysVisibleParticle` | なし | 重要イベント |

---

## 6. 完全なE2E例: 「クラフト完了グロウエフェクト」

### 6.1 Type + Texture

```java
public static final Supplier<SimpleParticleType> CRAFT_GLOW =
    PARTICLE_TYPES.register("craft_glow", () -> new SimpleParticleType(false));
```

```json
{ "craft_glow": { "textures": ["modid:craft_glow"] } }
```

テクスチャ: 16x16、白円+グラデーション透過。

### 6.2 Particleクラス

```java
public class CraftGlowParticle extends TextureSheetParticle {
    private final SpriteSet sprites;
    public CraftGlowParticle(ClientLevel level, double x, double y, double z, SpriteSet sprites) {
        super(level, x, y, z, 0, 0, 0);
        this.sprites = sprites;
        this.gravity = -0.05f;
        this.friction = 0.95f;
        this.lifetime = 40;
        this.quadSize = 0.3f;
        this.alpha = 1.0f;
        this.rCol = 1.0f; this.gCol = 0.8f; this.bCol = 0.3f;
        this.setSpriteFromAge(sprites);
    }
    @Override
    public void tick() {
        super.tick();
        float t = (float) age / lifetime;
        this.alpha = 1.0f - t * t;
        this.quadSize = 0.3f + t * 0.2f;
        this.setSpriteFromAge(sprites);
    }
    @Override
    public ParticleRenderType getRenderType() { return ParticleRenderType.PARTICLE_SHEET_TRANSLUCENT; }
    @Override
    protected int getLightColor(float partialTick) { return 0xF000F0; }
}
```

### 6.3 Provider + 登録 + 発動

```java
public class CraftGlowProvider implements ParticleProvider<SimpleParticleType> {
    private final SpriteSet sprites;
    public CraftGlowProvider(SpriteSet sprites) { this.sprites = sprites; }
    @Override
    public Particle createParticle(SimpleParticleType type, ClientLevel level,
                                    double x, double y, double z,
                                    double vx, double vy, double vz) {
        CraftGlowParticle p = new CraftGlowParticle(level, x, y, z, sprites);
        p.setParticleSpeed(vx, vy, vz);
        return p;
    }
}

// ClientSetup.java
@SubscribeEvent
public static void registerParticles(RegisterParticleProvidersEvent event) {
    event.registerSpriteSet(ParticleInit.CRAFT_GLOW.get(), CraftGlowProvider::new);
}

// サーバー発動 (CustomPacketPayload想定)
public void onCraftComplete(ServerLevel level, BlockPos pos) {
    PacketHandler.sendToTracking(level, pos,
        new ParticlePayload(pos.getX() + 0.5, pos.getY() + 0.5, pos.getZ() + 0.5, 8, 0.5));
}
```

---

## 7. ネットワーク同期 (サーバー発動)

1.21.1では`CustomPacketPayload` + `PayloadRegistrar`を使用。

```java
public record ParticlePayload(double x, double y, double z, int count, float radius)
    implements CustomPacketPayload {
    public static final Type<ParticlePayload> TYPE =
        new Type<>(ResourceLocation.fromNamespaceAndPath(MOD_ID, "particle"));
    public static final StreamCodec<ByteBuf, ParticlePayload> STREAM_CODEC = StreamCodec.composite(
        ByteBufCodecs.DOUBLE, ParticlePayload::x,
        ByteBufCodecs.DOUBLE, ParticlePayload::y,
        ByteBufCodecs.DOUBLE, ParticlePayload::z,
        ByteBufCodecs.VAR_INT, ParticlePayload::count,
        ByteBufCodecs.FLOAT, ParticlePayload::radius,
        ParticlePayload::new
    );
    @Override public Type<? extends CustomPacketPayload> type() { return TYPE; }
}

// 登録
@Mod.EventBusSubscriber(modid = MOD_ID, bus = Mod.EventBusSubscriber.Bus.MOD)
public class ModPayloads {
    @SubscribeEvent
    public static void register(RegisterPayloadHandlerEvent event) {
        PayloadRegistrar registrar = event.registrar(MOD_ID);
        registrar.playBidirectional(ParticlePayload.TYPE, ParticlePayload.STREAM_CODEC,
            new ParticlePayloadHandler());
    }
}

// ハンドラー
public class ParticlePayloadHandler implements PlayPayloadHandler<ParticlePayload> {
    @Override
    public void handle(ParticlePayload payload, IPayloadContext context) {
        context.enqueueWork(() -> {
            Level level = context.player().level();
            for (int i = 0; i < payload.count(); i++) {
                double vx = (level.random.nextDouble() - 0.5) * payload.radius();
                double vy = level.random.nextDouble() * payload.radius();
                double vz = (level.random.nextDouble() - 0.5) * payload.radius();
                level.addParticle(ParticleInit.GLOW_SPARK.get(),
                    payload.x(), payload.y(), payload.z(), vx, vy, vz);
            }
        });
    }
}
```

### 7.1 同期要否

| 状況 | 要否 |
|------|------|
| Block.animateTick() | 不要 (CL専用) |
| Entity常時スポーン | 不要 (Entity.tick) |
| レシピ完了/特殊効果 | 必要 |
| 遠距離重要イベント | 必要 |

---

## 8. パフォーマンス

| パラメータ | 目安 |
|-----------|------|
| 同時表示数 | < 2000 FPS安定 |
| 同時表示数 | 2000-5000 FPS低下 |
| テクセル推奨 | 8x8〜16x16 |

```java
public void spawnWithLoadControl(Level level, BlockPos pos) {
    int active = Minecraft.getInstance().particleEngine.countParticles();
    if (active > 1000) return;
    int count = Math.max(1, 5 - (active / 200));
    for (int i = 0; i < count; i++) { /* spawn */ }
}
```

---

## 9. 応用パターン概要

- **Trail**: 座標履歴を保持してEntity追従
- **Beam**: パーティクルレイン (linear lerp)
- **Burst**: ランダム方向拡散 (`cos/sin * speed`)
- **Color cycle**: HSB (`Color.HSBtoRGB`) または線形補間

---

## 10. Botania設計方針

```
複雑描画(ビーム・軌跡) → Entityメッシュ描画
補助効果(輝き・火花) → Particle
永続的描画 → BlockStateモデル/インスタンス
```

| Mod | 特徴 |
|-----|------|
| Botania | Entity+粒子併用、軽量指向 |
| Ars Nouveau | Glyph色パラメータ同期 |
| SuperbWarfare | 弾道・爆発・煙のパケット制御 |

---

## 11. 1.20.1 → 1.21.1 移行ポイント (参考)

| 項目 | 1.20.1 | 1.21.1 |
|------|--------|--------|
| ParticleType | `(boolean, Deserializer)` | `(boolean, MapCodec, StreamCodec)` |
| ネットワーク | SimpleChannel | CustomPacketPayload + PayloadRegistrar |
| ResourceLocation | `new ResourceLocation(...)` | `ResourceLocation.fromNamespaceAndPath(...)` |
| レジストリ | `Registries.PARTICLE_TYPE` | 同左 (変更なし) |
