# シェーダーシステム — 実装ガイド

> 対象: Minecraft Forge 1.20.1
> カスタムシェーダーパイプラインの完全な実装フロー

## 概要

Minecraftにカスタムシェーダーを追加するには以下が必要:

```
CoreShader登録 (RegisterShadersEvent)
  → GLSLシェーダーソース作成
  → RenderType生成 (カスタムパイプライン)
  → 描画時にRenderTypeを指定
```

---

## 1. CoreShader 登録

### 1.1 RegisterShadersEvent

```java
@Mod.EventBusSubscriber(modid = MOD_ID, bus = Mod.EventBusSubscriber.Bus.MOD, value = Dist.CLIENT)
public class ModShaders {
    private static ShaderInstance glowShader;

    @SubscribeEvent
    public static void onRegisterShaders(RegisterShadersEvent event) {
        try {
            ResourceLocation shaderLocation = new ResourceLocation(MOD_ID, "glow");
            ShaderInstance shader = new ShaderInstance(
                event.getResourceProvider(),
                shaderLocation,
                DefaultVertexFormat.BLOCK
            );
            // 作成したShaderInstanceを登録 (Minecraftが管理)
            event.registerShader(shader, s -> glowShader = (ShaderInstance) s);
        } catch (IOException e) {
            throw new RuntimeException("Failed to load glow shader", e);
        }
    }

    public static ShaderInstance getGlowShader() {
        return glowShader;
    }
}
```

### 1.2 シェーダーファイル配置

```
src/main/resources/assets/modid/shaders/core/
  ├── glow.vsh    # 頂点シェーダー
  └── glow.fsh    # フラグメントシェーダー
```

**配置ルール**: `assets/<modid>/shaders/core/<name>.vsh` + `<name>.fsh`
プログラム名 = `new ResourceLocation(modid, name)` で指定した名前。
拡張子(.vsh/.fsh) は自動で補完される。

---

## 2. GLSL シェーダーソース

### 2.1 頂点シェーダー (glow.vsh)

```glsl
#version 150

// Mojang標準の頂点フォーマット (DefaultVertexFormat.BLOCK)
in vec3 Position;
in vec4 Color;
in vec2 UV0;
in vec2 UV1;       // オーバーレイUV
in vec2 UV2;       // ライトマップUV
in vec3 Normal;

uniform mat4 ModelViewMat;
uniform mat4 ProjMat;
uniform vec3 ChunkOffset;  // チャンクオフセット

out vec4 vertexColor;
out vec2 texCoord0;
out vec2 lightCoord;
out float vertexDistance;

void main() {
    vec3 pos = Position + ChunkOffset;
    gl_Position = ProjMat * ModelViewMat * vec4(pos, 1.0);

    vertexColor = Color;
    texCoord0 = UV0;
    lightCoord = UV2;
    vertexDistance = length((ModelViewMat * vec4(pos, 1.0)).xyz);
}
```

### 2.2 フラグメントシェーダー (glow.fsh) — 発光エフェクト

```glsl
#version 150

uniform sampler2D Sampler0;     // テクスチャ
uniform sampler2D Sampler2;     // ライトマップ

uniform vec4 ColorModulator;    // 色変調
uniform float GameTime;         // ゲーム時間 (秒)

in vec4 vertexColor;
in vec2 texCoord0;
in vec2 lightCoord;
in float vertexDistance;

out vec4 fragColor;

void main() {
    vec4 color = texture(Sampler0, texCoord0) * vertexColor * ColorModulator;
    if (color.a < 0.1) discard;   // 透明ピクセル破棄

    // ライトマップの輝度を上書き (発光効果)
    vec2 lightCoordClamped = clamp(lightCoord, vec2(0.0), vec2(1.0));
    float lightBrightness = texture(Sampler2, lightCoordClamped).r;
    float glowFactor = 0.5 + 0.5 * sin(GameTime * 2.0);  // 時間変動

    // 発光: 最小輝度を確保 (周囲が暗くても光る)
    color.rgb *= max(lightBrightness, glowFactor * 1.5);

    // 距離フェード
    float fade = 1.0 - clamp(vertexDistance / 64.0, 0.0, 1.0);
    color.a *= fade;

    fragColor = color;
}
```

### 2.3 Mojangが提供するUniform一覧

| Uniform名 | 型 | 内容 |
|-----------|-----|------|
| `ModelViewMat` | mat4 | モデルビュー行列 |
| `ProjMat` | mat4 | 射影行列 |
| `TextureMat` | mat4 | テクスチャ変換行列 |
| `ScreenSize` | vec2 | スクリーンサイズ |
| `ColorModulator` | vec4 | 色変調 |
| `Light0_Direction` / `Light1_Direction` | vec3 | ライト方向 (entity用) |
| `GameTime` | float | ゲーム時間 (秒) |
| `ChunkOffset` | vec3 | チャンク位置オフセット (block用) |
| `FogStart` / `FogEnd` | float | フォグ距離 |
| `FogColor` | vec4 | フォグ色 |
| `FogShape` | int | フォグ形状 (0=sphere, 1=cylinder) |
| `LineWidth` | float | 線幅 (line用) |
| `Sampler0` ~ `Sampler3` | sampler2D | テクスチャスロット |

---

## 3. カスタムRenderType

### 3.1 RenderType.CompositeRenderType

```java
public class ModRenderTypes {
    // 発光ブロック用RenderType (cutout + 全輝度)
    public static final RenderType GLOW_BLOCK = RenderType.CompositeRenderType.create(
        "glow_block",
        DefaultVertexFormat.BLOCK,
        VertexFormat.Mode.QUADS,
        2097152,  // bufferSize
        false,    // decor
        true,     // translucent
        RenderType.CompositeState.builder()
            .setShaderState(new RenderStateShard.ShaderStateShard(ModShaders::getGlowShader))
            .setTextureState(RenderStateShard.BLOCK_SHEET_MIPPED)    // Block Atlas
            .setLightmapState(RenderStateShard.LIGHTMAP)
            .setTransparencyState(RenderStateShard.TRANSLUCENT_TRANSPARENCY)
            .setOutputState(RenderStateShard.ITEM_ENTITY_TARGET)     // トランスルーセント
            .createCompositeState(true)
    );

    // 発光エンティティ用RenderType (entity用フォーマット)
    public static final RenderType GLOW_ENTITY = RenderType.CompositeRenderType.create(
        "glow_entity",
        DefaultVertexFormat.NEW_ENTITY,
        VertexFormat.Mode.QUADS,
        2097152,
        false,
        true,
        RenderType.CompositeState.builder()
            .setShaderState(new RenderStateShard.ShaderStateShard(ModShaders::getGlowShader))
            .setTextureState(RenderStateShard.RENDER_TEXTURE)  // Entity用テクスチャ
            .setLightmapState(RenderStateShard.LIGHTMAP)
            .setTransparencyState(RenderStateShard.TRANSLUCENT_TRANSPARENCY)
            .createCompositeState(true)
    );
}
```

### 3.2 RenderStateShard 一覧

| Shard | 目的 | 使用例 |
|-------|------|--------|
| `ShaderStateShard` | 使用シェーダー | `new ShaderStateShard(ModShaders::getGlowShader)` |
| `TextureStateShard` | テクスチャ指定 | `BLOCK_SHEET_MIPPED`, `RENDER_TEXTURE`, カスタム |
| `LightmapStateShard` | ライトマップ有無 | `LIGHTMAP` (on), `NO_LIGHTMAP` (off) |
| `TransparencyStateShard` | 透明度 | `TRANSLUCENT_TRANSPARENCY`, `NO_TRANSPARENCY` |
| `CullStateShard` | カリング | `CULL`, `NO_CULL` |
| `DepthTestStateShard` | 深度テスト | `EQUAL_DEPTH_TEST`, `LEQUAL_DEPTH_TEST` |
| `WriteMaskStateShard` | 書き込みマスク | `COLOR_DEPTH_WRITE`, `DEPTH_WRITE` |
| `LayeringStateShard` | レイヤリング | `VIEW_OFFSET_Z_LAYERING` (アイテム用) |
| `OutputStateShard` | 出力先 | `MAIN_TARGET`, `ITEM_ENTITY_TARGET`, `TRANSLUCENT_TARGET` |

---

## 4. BERでカスタムシェーダーを使用

```java
public class GlowBER implements BlockEntityRenderer<GlowBE> {
    private final RenderType glowRenderType;
    private final RenderType glowGlintType;

    public GlowBER(BlockEntityRendererProvider.Context context) {
        this.glowRenderType = ModRenderTypes.GLOW_BLOCK;
        this.glowGlintType = ModRenderTypes.GLOW_GLINT;
    }

    @Override
    public void render(GlowBE be, float partialTick, PoseStack pose,
                       MultiBufferSource buffer, int light, int overlay) {
        pose.pushPose();

        // カスタムシェーダーで描画
        VertexConsumer consumer = buffer.getBuffer(glowRenderType);
        renderGlowCube(pose, consumer);

        pose.popPose();
    }

    private void renderGlowCube(PoseStack pose, VertexConsumer consumer) {
        Matrix4f mat = pose.last().pose();
        // 単位立方体 (0,0,0)〜(1,1,1)
        renderQuad(mat, consumer, 0, 0, 0, 1, 1, 0, Direction.UP);    // 上面
        renderQuad(mat, consumer, 0, 0, 0, 1, 0, 1, Direction.DOWN);  // 下面
        renderQuad(mat, consumer, 0, 0, 0, 0, 1, 1, Direction.WEST);  // 左
        renderQuad(mat, consumer, 1, 0, 0, 1, 1, 1, Direction.EAST);  // 右
        renderQuad(mat, consumer, 0, 0, 0, 1, 1, 0, Direction.SOUTH); // 手前
        renderQuad(mat, consumer, 0, 0, 1, 1, 1, 1, Direction.NORTH); // 奥
    }

    private void renderQuad(Matrix4f mat, VertexConsumer consumer,
                            float x0, float y0, float z0,
                            float x1, float y1, float z1, Direction dir) {
        // 各頂点: 位置, 色, UV, UV2(ライトマップ), 法線, オーバーレイ
        consumer.addVertex(mat, x0, y0, z0).setColor(255, 255, 255, 255).setUv(0, 0).setUv2(0xF0, 0xF0).setNormal(pose, dir.getStepX(), dir.getStepY(), dir.getStepZ()).setOverlay(overlay);
        consumer.addVertex(mat, x1, y0, z0).setColor(255, 255, 255, 255).setUv(1, 0).setUv2(0xF0, 0xF0).setNormal(pose, dir.getStepX(), dir.getStepY(), dir.getStepZ()).setOverlay(overlay);
        consumer.addVertex(mat, x1, y1, z1).setColor(255, 255, 255, 255).setUv(1, 1).setUv2(0xF0, 0xF0).setNormal(pose, dir.getStepX(), dir.getStepY(), dir.getStepZ()).setOverlay(overlay);
        consumer.addVertex(mat, x0, y1, z1).setColor(255, 255, 255, 255).setUv(0, 1).setUv2(0xF0, 0xF0).setNormal(pose, dir.getStepX(), dir.getStepY(), dir.getStepZ()).setOverlay(overlay);
    }
}
```

---

## 5. ポストプロセス (Framebuffer効果)

### 5.1 PostChainの登録と実行

```java
// カスタムポストプロセスシェーダー
@Mod.EventBusSubscriber(modid = MOD_ID, bus = Mod.EventBusSubscriber.Bus.MOD, value = Dist.CLIENT)
public class ModPostProcess {
    private static PostChain blurChain;

    @SubscribeEvent
    public static void onClientSetup(FMLClientSetupEvent event) {
        // PostChainは ResourcesUpdated で再読み込みされる
        // 初回は RenderLevelStageEvent で遅延初期化
    }

    // 毎フレーム呼び出し
    @SubscribeEvent
    public static void onRenderLevel(RenderLevelStageEvent event) {
        if (event.getStage() != RenderLevelStageEvent.Stage.AFTER_LEVEL) return;

        if (blurChain == null) {
            try {
                blurChain = new PostChain(
                    Minecraft.getInstance().getTextureManager(),
                    Minecraft.getInstance().getResourceManager(),
                    Minecraft.getInstance().getMainRenderTarget(),
                    new ResourceLocation(MOD_ID, "shaders/post/blur.json")
                );
                blurChain.resize(Minecraft.getInstance().getWindow().getWidth(),
                    Minecraft.getInstance().getWindow().getHeight());
            } catch (IOException e) {
                return;
            }
        }
        blurChain.process(event.getPartialTick());
    }
}
```

### 5.2 PostChain JSON定義

```json
// assets/modid/shaders/post/blur.json
{
  "targets": ["swap"],
  "passes": [{
    "name": "blur",
    "intarget": "minecraft:main",
    "outtarget": "swap",
    "uniforms": [
      { "name": "BlurDir", "values": [1.0, 0.0] },
      { "name": "Radius",  "values": [4.0] }
    ]
  }, {
    "name": "blur",
    "intarget": "swap",
    "outtarget": "minecraft:main",
    "uniforms": [
      { "name": "BlurDir", "values": [0.0, 1.0] },
      { "name": "Radius",  "values": [4.0] }
    ]
  }]
}
```

---

## 6. 設計判断

### 6.1 選択基準

| 要件 | アプローチ | 例 |
|------|-----------|-----|
| 既存ブロックの発光表現 | RenderType全輝度 | 光源ブロック |
| エンティティのカスタム描画 | EntityShader + RenderType | ボス発光 |
| 画面全体の色調変更 | PostChain | ディメンション効果 |
| パーティクル色変化 | パーティクル側の色計算 | Botania |
| インスタンス大量描画 | Flywheel内部シェーダー | Create |

### 6.2 パフォーマンス

| 操作 | コスト | 注意 |
|------|--------|------|
| CoreShader追加 | 低 (コンパイル時) | シェーダー数が増えても影響小 |
| RenderType追加 | 中 (描画ソート増) | 各RenderTypeが独立描画パスに |
| PostChain | 高 (フルスクリーンGLパス) | 1pass = 1フルスクリーン描画 |

---

## 参考Modのシェーダー実装

| Mod | シェーダー数 | 特徴 |
|-----|------------|------|
| Create | 10+ (Flywheel内蔵) | インスタンス用カスタムシェーダー |
| ModernUI | 5+ (Granite) | GPUレンダリングパイプライン |
| SuperbWarfare | 3+ | スコープ透過・発光照準 |
