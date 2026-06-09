# レンダリング — 設計パターン比較

> 対象: Create Flywheel, SuperbWarfare GeoRender, Botaniaエフェクト, BER
> Forge 1.20.1

Minecraftのレンダリングには「インスタンスレンダリング」「GeckoLibモデル」「BER」「軽量パーティクル」の選択肢がある。

---

## 1. Create Flywheel — インスタンスレンダリング

### 1.1 バックエンド

```
Flywheel Backend
├── InstancingEngine ── 全インスタンス管理
│   ├── Instance ── 個別描画データ(VBO内の1行分)
│   └── Material ── シェーダー＋テクスチャ
├── Visual ── 描画生成器(BlockEntity→Instance)
└── BER ── フォールバック
```

### 1.2 Visual / Renderer 二重パス

```java
public class MyVisual<T extends KineticBlockEntity> extends Visual<T> {
    @Override
    public void update(float partialTick) {
        instancer.setTransform(matrix).setColor(color);
    }
}

public class MyRenderer extends BlockEntityRenderer<T> {
    @Override
    public void render(T be, float partial, PoseStack ms, MultiBufferSource buf, int light, int overlay) {}
}
```

**使い分け**: 多数同一形状はインスタンス、特殊変形はBER。

---

## 2. SuperbWarfare — GeckoLib + GeoRender

```java
public class GunRenderer extends GeoBlockEntityRenderer<GunBlockEntity> {
    @Override
    public void render(GunBlockEntity be, float partial, PoseStack stack,
                       MultiBufferSource buf, int light, int overlay) {
        model.getAnimationState().update(be.getAnimationState());
        super.render(be, partial, stack, buf, light, overlay);
    }
}
```

アニメーション状態はSimpleChannelでサーバー→クライアント同期。

---

## 3. Botania — 軽量エフェクト

- 花の色/状態はBlockStateのプロパティで管理
- マナバーストとSparkはエンティティ＋パーティクル
- 大量花の描画はインスタンス化

---

## 4. BER — 基本パターン

```java
@OnlyIn(Dist.CLIENT)
public class MyBER implements BlockEntityRenderer<MyBE> {
    @Override
    public void render(MyBE be, float partialTick, PoseStack poseStack,
                       MultiBufferSource buffer, int packedLight, int packedOverlay) {}
}
```

BERはBEごとに呼ばれる。大量のBERはパフォーマンス劣化 → インスタンスレンダリングと使い分ける。

---

## 5. 設計判断の比較

| 観点 | Flywheel | GeckoLib | Botania | BER |
|------|----------|----------|---------|-----|
| 対象 | 大量同一形状 | 複雑カスタムモデル | 軽量エフェクト | 任意 |
| パフォーマンス | ◎(GPUインスタンス化) | △(ポリゴン数依存) | ○(パーティクル) | △〜○ |
| アニメーション | 行列変換 | ボーンアニメーション | パーティクル | PoseStack操作 |
| 複雑度 | 中 | 中 | 低 | 低 |

### BER ライフサイクルとデータフロー

```
BEデータ(getUpdateTag) ──► BE.getRenderData() ──► BER.render()
                              │
                         クライアント専用データ
```

### レンダリング戦略選択

| 状況 | 選択 | 例 |
|------|------|-----|
| 単一形状+テクスチャのみ | BlockStateモデル | Botania花 |
| 回転/移動パーツ | BER + PoseStack | Create歯車 |
| 複雑アニメーション | GeckoLib GeoBlockEntityRenderer | SuperbWarfare |
| 大量同一BE | Flywheel Instancing/Visual | Create多数歯車 |
| パーティクル/エフェクト | エンティティ or Particle | Botaniaマナバースト |

---

## 6. BERでのカスタムジオメトリ — VertexConsumer

```java
public class MyBER implements BlockEntityRenderer<MyBE> {
    @Override
    public void render(MyBE be, float partialTick, PoseStack pose,
                       MultiBufferSource buffer, int packedLight, int packedOverlay) {
        RenderType type = RenderType.entityCutout(TextureAtlas.LOCATION_BLOCKS);
        VertexConsumer consumer = buffer.getBuffer(type);
        Matrix4f mat = pose.last().pose();
        Matrix3f normal = pose.last().normal();
        renderQuad(mat, normal, consumer, 0, 0, 0, 1, 1, 0, 0, 0, 1, 1, packedLight, packedOverlay);
    }

    private void renderQuad(Matrix4f mat, Matrix3f normal, VertexConsumer consumer,
                            float x0, float y0, float z0, float x1, float y1, float z1,
                            float u0, float v0, float u1, float v1, int light, int overlay) {
        float nx = 0, ny = 1, nz = 0;
        consumer.addVertex(mat, x1, y1, z1).setColor(255,255,255,255).setUv(u1, v1).setUv2(light).setNormal(normal, nx, ny, nz).setOverlay(overlay);
        consumer.addVertex(mat, x0, y1, z1).setColor(255,255,255,255).setUv(u0, v1).setUv2(light).setNormal(normal, nx, ny, nz).setOverlay(overlay);
        consumer.addVertex(mat, x0, y0, z0).setColor(255,255,255,255).setUv(u0, v0).setUv2(light).setNormal(normal, nx, ny, nz).setOverlay(overlay);
        consumer.addVertex(mat, x1, y0, z0).setColor(255,255,255,255).setUv(u1, v0).setUv2(light).setNormal(normal, nx, ny, nz).setOverlay(overlay);
    }
}
```

### RenderType選択ガイド

| RenderType | 半透明 | ミップマップ | ライトマップ | 用途 |
|-----------|--------|------------|------------|------|
| `entityCutout(tex)` | 不透明 | ◯ | ◯ | 標準ブロック |
| `entityTranslucent(tex)` | ◯ | ◯ | ◯ | ガラス・発光 |
| `solid()` | 不透明 | × | × | 塗りつぶし |
| `translucent()` | ◯ | × | × | エフェクト |
| `beaconBeam(tex, true)` | ◯ | × | × | ビーム |
| `LINES` | × | × | × | ワイヤーフレーム |
| `lightning()` | ◯ | × | × | 雷・ビーム |

---

## 7. Flywheel 実装手順

```java
public class MyInstance extends Instancer<MyInstance> {
    private float x, y, z, rot, scale;
    private int color;
    public MyInstance(Material material) { super(material); }
    @Override
    public void write(BufferBuilder builder) {
        builder.putFloat(x).putFloat(y).putFloat(z).putFloat(rot).putFloat(scale).putInt(color);
    }
}

public class MyVisual<T extends KineticBlockEntity> extends Visual<T> {
    private final Instancer<MyInstance> instancer;
    private MyInstance instance;
    public MyVisual(T be, VisualizationContext ctx) {
        super(be, ctx);
        Material material = new Material(MyShaderProgram.INSTANCE, MyTextures.GEAR);
        this.instancer = material.instancer(MyInstance::new);
        this.instance = instancer.createInstance();
    }
    @Override
    public void update(float partialTick) {
        instance.x = blockEntity.getBlockPos().getX() + 0.5f;
        instance.y = blockEntity.getBlockPos().getY() + 0.5f;
        instance.z = blockEntity.getBlockPos().getZ() + 0.5f;
        instance.rot = blockEntity.getSpeed() * partialTick;
        instance.scale = 1.0f;
        instance.color = 0xFFFFFFFF;
    }
    @Override
    public void delete() { instancer.deleteInstance(instance); super.delete(); }
}
```

---

## 8. GeckoLib 実装手順

```java
public class MyAnimatedBE extends BlockEntity implements Animatable {
    private final AnimationState animationState = new AnimationState();
    private final AnimatableInstanceCache cache = GeckoLibUtil.createInstanceCache(this);
    public MyAnimatedBE(BlockPos pos, BlockState state) { super(ModBE.MY_ANIMATED.get(), pos, state); }
    @Override
    public void registerControllers(AnimatableManager.ControllerRegistrar data) {
        data.add(new AnimationController<>(this, "main", 0, state -> {
            if (isRunning()) return state.setAndContinue(new RawAnimation().then("running", Animation.LoopType.LOOP));
            else return state.setAndContinue(new RawAnimation().then("idle", Animation.LoopType.LOOP));
        }));
    }
    @Override
    public AnimatableInstanceCache getAnimatableInstanceCache() { return this.cache; }
}
```

### モデル定義 (.geo.json)

```json
{
  "format_version": "1.12.0",
  "minecraft:geometry": [{
    "description": {
      "identifier": "modid:my_animated",
      "texture_width": 64, "texture_height": 64,
      "visible_bounds_width": 2, "visible_bounds_height": 2, "visible_bounds_offset": [0,0,0]
    },
    "bones": [{
      "name": "main", "pivot": [0,0,0],
      "cubes": [{"origin": [-8,0,-8], "size": [16,16,16], "uv": [0,0]}]
    }]
  }]
}
```

### 依存関係

```groovy
repositories { maven { url 'https://dl.cloudsmith.io/public/geckolib3/geckolib/maven/' } }
dependencies { implementation fg.deobf('software.bernie.geckolib:geckolib-forge-1.20.1:4.4.2') }
```

---

## 9. 設計判断の拡張比較

| 状況 | 選択 | コード量目安 |
|------|------|-------------|
| カスタムジオメトリ1個 | BER + VertexConsumer | 中 |
| カスタムジオメトリ大量 | Flywheel Instance | 多 |
| ボーンアニメーション | GeckoLib GeoRenderer | 中+モデル |
| 発光エフェクト | カスタムシェーダー+RenderType | 多 |
| パーティクルエフェクト | Particleクラス | 中 |
| エンティティ描画 | EntityRenderer | 中 |
