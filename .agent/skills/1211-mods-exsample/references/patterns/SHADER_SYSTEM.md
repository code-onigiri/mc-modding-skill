# シェーダーシステム — 実装ガイド

> 対象: NeoForge 1.21.1
> カスタムシェーダーパイプラインの完全な実装フロー

## 概要

Minecraftにカスタムシェーダーを追加するには以下が必要:

```
CoreShader登録 (RegisterShadersEvent)
  → GLSLシェーダーソース作成
  → RenderType生成 (カスタムパイプライン)
  → 描画時にRenderTypeを指定
```

1.21.1のシェーダーAPIは1.20.1とほぼ互換。主な変更は `ResourceLocation` 生成のみ。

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
            ResourceLocation shaderLocation = ResourceLocation.fromNamespaceAndPath(MOD_ID, "glow");
            ShaderInstance shader = new ShaderInstance(
                event.getResourceProvider(),
                shaderLocation,
                DefaultVertexFormat.BLOCK
            );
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
  ├── glow.vsh
  └── glow.fsh
```

---

## 2. GLSL シェーダーソース (1.20.1と共通)

頂点シェーダー(glow.vsh)とフラグメントシェーダー(glow.fsh)の実装は1201版を参照。
Mojangのuniform一覧も共通。

**1.21.1の相違点**: `GameTime` uniformの精度がdoubleに (1.20.1はfloat)。
シェーダー側の定義は `uniform float GameTime` で変わらず、ゲーム側から異なる精度で渡される。

---

## 3. カスタムRenderType

```java
public class ModRenderTypes {
    // 発光ブロック用RenderType
    public static final RenderType GLOW_BLOCK = RenderType.CompositeRenderType.create(
        "glow_block",
        DefaultVertexFormat.BLOCK,
        VertexFormat.Mode.QUADS,
        2097152,
        false,
        true,
        RenderType.CompositeState.builder()
            .setShaderState(new RenderStateShard.ShaderStateShard(ModShaders::getGlowShader))
            .setTextureState(RenderStateShard.BLOCK_SHEET_MIPPED)
            .setLightmapState(RenderStateShard.LIGHTMAP)
            .setTransparencyState(RenderStateShard.TRANSLUCENT_TRANSPARENCY)
            .setOutputState(RenderStateShard.ITEM_ENTITY_TARGET)
            .createCompositeState(true)
    );
}
```

`RenderStateShard`一覧は1201版を参照。

---

## 4. ポストプロセス (Framebuffer効果)

### 4.1 PostChain登録

```java
@Mod.EventBusSubscriber(modid = MOD_ID, bus = Mod.EventBusSubscriber.Bus.MOD, value = Dist.CLIENT)
public class ModPostProcess {
    private static PostChain blurChain;

    @SubscribeEvent
    public static void onRenderLevel(RenderLevelStageEvent event) {
        if (event.getStage() != RenderLevelStageEvent.Stage.AFTER_LEVEL) return;

        if (blurChain == null) {
            try {
                blurChain = new PostChain(
                    Minecraft.getInstance().getTextureManager(),
                    Minecraft.getInstance().getResourceManager(),
                    Minecraft.getInstance().getMainRenderTarget(),
                    ResourceLocation.fromNamespaceAndPath(MOD_ID, "shaders/post/blur.json")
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

PostChain JSON定義は1201版を参照。

---

## 5. 1.20.1 → 1.21.1 移行ポイント

| 項目 | 1.20.1 | 1.21.1 |
|------|--------|--------|
| ResourceLocation | `new ResourceLocation(...)` | `ResourceLocation.fromNamespaceAndPath(...)` |
| @OnlyIn | `net.minecraftforge.api.distmarker.OnlyIn` | `net.neoforged.neoforge.api.distmarker.OnlyIn` |
| ShaderInstance API | 変更なし | 同左 |
| RenderType API | 変更なし | 同左 |
| PostChain API | 変更なし | 同左 |

---

## 6. 設計判断 (1201と共通)

| 要件 | アプローチ |
|------|-----------|
| 既存ブロックの発光表現 | RenderType全輝度 |
| エンティティのカスタム描画 | EntityShader + RenderType |
| 画面全体の色調変更 | PostChain |
| インスタンス大量描画 | Flywheel内部シェーダー |
