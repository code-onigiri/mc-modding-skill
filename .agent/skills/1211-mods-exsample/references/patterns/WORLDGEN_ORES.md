# ワールドジェン/鉱石 — 非自明な設計パターン

## 概要

標準のConfiguredFeature/PlacedFeatureを超えた、大規模Modのワールドジェン設計。鉱脈生成パイプライン・Codecベースのディスパッチ・データ駆動ローダー。

## 1. Feature Registration

```java
public static final DeferredRegister<Feature<?>> FEATURES =
    DeferredRegister.create(ForgeRegistries.FEATURES, MOD_ID);
public static final RegistryObject<Feature<OreConfiguration>> CUSTOM_ORE =
    FEATURES.register("custom_ore", () -> new CustomOreFeature(OreConfiguration.CODEC));
```

```java
public static final DeferredRegister<ConfiguredFeature<?, ?>> CONFIGURED_FEATURES =
    DeferredRegister.create(Registries.CONFIGURED_FEATURE, MOD_ID);
public static final RegistryObject<ConfiguredFeature<?, ?>> CONFIGURED_CUSTOM_ORE =
    CONFIGURED_FEATURES.register("configured_custom_ore",
        () -> new ConfiguredFeature<>(Feature.ORE, new OreConfiguration(
            List.of(
                OreConfiguration.target(OreFeatures.STONE_ORE_REPLACEABLES,
                    ModBlocks.CUSTOM_ORE.get().defaultBlockState()),
                OreConfiguration.target(OreFeatures.DEEPSLATE_ORE_REPLACEABLES,
                    ModBlocks.DEEPSLATE_CUSTOM_ORE.get().defaultBlockState())
            ), 8
        ))
    );

public static final DeferredRegister<PlacedFeature> PLACED_FEATURES =
    DeferredRegister.create(Registries.PLACED_FEATURE, MOD_ID);
public static final RegistryObject<PlacedFeature> PLACED_CUSTOM_ORE =
    PLACED_FEATURES.register("placed_custom_ore",
        () -> new PlacedFeature(CONFIGURED_CUSTOM_ORE.getHolder().orElseThrow(), List.of(
            CountPlacement.of(4), InSquarePlacement.spread(),
            HeightRangePlacement.uniform(VerticalAnchor.absolute(-64), VerticalAnchor.absolute(32)),
            BiomeFilter.biome()
        ))
    );
```

```java
public class ModWorldGenProvider extends DatapackBuiltinEntriesProvider {
    public ModWorldGenProvider(PackOutput output, CompletableFuture<HolderLookup.Provider> registries) {
        super(output, registries, builder -> {
            builder.add(BuiltInRegistries.CONFIGURED_FEATURE,
                ModConfiguredFeatures.CONFIGURED_CUSTOM_ORE.getKey(),
                ModConfiguredFeatures.CONFIGURED_CUSTOM_ORE.get());
            builder.add(BuiltInRegistries.PLACED_FEATURE,
                ModPlacedFeatures.PLACED_CUSTOM_ORE.getKey(),
                ModPlacedFeatures.PLACED_CUSTOM_ORE.get());
        }, Set.of(MOD_ID));
    }
}
```

## 2. Custom Feature Implementation

```java
public class CustomOreFeature extends OreFeature {
    private static final int PLACEMENT_ATTEMPTS = 3;

    public CustomOreFeature(Codec<OreConfiguration> codec) { super(codec); }

    @Override
    public boolean place(FeaturePlaceContext<OreConfiguration> context) {
        LevelAccessor level = context.level();
        BlockPos origin = context.origin();
        OreConfiguration config = context.config();
        RandomSource random = context.random();
        if (!canReplaceAt(level, origin, config)) return false;

        float angle = random.nextFloat() * (float) Math.PI;
        float dx = (float) Math.sin(angle) * config.size / 2.0F;
        float dz = (float) Math.cos(angle) * config.size / 2.0F;
        return placeVein(level, random, config,
            origin.getX() + 0.5F - dx, origin.getX() + 0.5F + dx,
            origin.getZ() + 0.5F - dz, origin.getZ() + 0.5F + dz, origin.getY());
    }

    private boolean canReplaceAt(LevelAccessor level, BlockPos pos, OreConfiguration config) {
        for (var target : config.targetStates)
            if (target.state.test(level.getBlockState(pos), random)) return true;
        return false;
    }

    private boolean placeVein(LevelAccessor level, RandomSource random, OreConfiguration config,
            float startX, float endX, float startZ, float endZ, int baseY) {
        int placed = 0;
        for (int i = 0; i < PLACEMENT_ATTEMPTS * config.size; i++) {
            float t = (float) i / (PLACEMENT_ATTEMPTS * config.size);
            int y = baseY + (int) (Math.sin(t * Math.PI)
                * config.size * 0.5F * (0.3F + random.nextFloat() * 0.3F));
            int bx = (int) Math.floor(startX + (endX - startX) * t + random.nextFloat() - 0.5F);
            int bz = (int) Math.floor(startZ + (endZ - startZ) * t + random.nextFloat() - 0.5F);
            for (int dx = -1; dx <= 1; dx++)
                for (int dy = -1; dy <= 1; dy++)
                    for (int dz = -1; dz <= 1; dz++)
                        if (random.nextFloat() > 0.4F) continue;
                        else if (tryPlace(level, new BlockPos(bx+dx, y+dy, bz+dz), config)) placed++;
        }
        return placed > 0;
    }

    private boolean tryPlace(LevelAccessor level, BlockPos pos, OreConfiguration config) {
        BlockState current = level.getBlockState(pos);
        for (var target : config.targetStates)
            if (target.state.test(current, level.getRandom())) {
                if (target.state.isAir()) return false;
                level.setBlock(pos, target.state, 3);
                return true;
            }
        return false;
    }
}
```

## 3. Placement Modifiers

```java
List<PlacementModifier> modifiers = List.of(
    CountPlacement.of(4), RarityFilter.onAverageOnceEvery(5),
    InSquarePlacement.spread(),
    HeightRangePlacement.uniform(VerticalAnchor.absolute(-64), VerticalAnchor.absolute(-32)),
    HeightRangePlacement.triangle(VerticalAnchor.absolute(-64), VerticalAnchor.absolute(32)),
    BiomeFilter.biome(), new SurfaceRelativeThreshold(0.0F, 1.0F)
);
```

```java
public class VeinDensityModifier extends PlacementModifier {
    private final float densityThreshold;
    private final int minCount, maxCount;
    public VeinDensityModifier(float densityThreshold, int minCount, int maxCount) {
        this.densityThreshold = densityThreshold; this.minCount = minCount; this.maxCount = maxCount;
    }
    public static final Codec<VeinDensityModifier> CODEC = RecordCodecBuilder.create(instance ->
        instance.group(
            Codec.FLOAT.fieldOf("density_threshold").forGetter(m -> m.densityThreshold),
            Codec.INT.fieldOf("min_count").forGetter(m -> m.minCount),
            Codec.INT.fieldOf("max_count").forGetter(m -> m.maxCount)
        ).apply(instance, VeinDensityModifier::new));
    @Override
    public int count(RandomSource random, BlockPos pos) {
        double noise = SimplexNoise.noise(pos.getX() * 0.01, pos.getZ() * 0.01);
        if (noise < densityThreshold) return 0;
        return minCount + random.nextInt(maxCount - minCount + 1);
    }
    @Override
    public PlacementModifierType<?> type() { return () -> CODEC; }
}
```

## 4. バージョン間差異

| 項目 | 1.20.1 Forge | 1.21.1 NeoForge |
|------|-------------|-----------------|
| Feature登録 | `DeferredRegister<Feature<?>>` + `RegistryObject` | 同一 |
| BiomeModification | `BiomeLoadingEvent` + `BiomeGenerationSettingsBuilder` | Datapack JSON (`neoforge:add_features`) |
| データ生成 | `ConfiguredFeatureProvider` (手動sink) | `DatapackBuiltinEntriesProvider` |
| レジストリ | `ForgeRegistries.FEATURES` | `BuiltInRegistries.FEATURE` (Vanilla) |
| 注意点 | — | `BiomeLoadingEvent` 削除 → Datapack駆動必須 |

## 5. Complete End-to-End Example

```java
@Mod(MOD_ID)
public class ExampleMod {
    public static final String MOD_ID = "examplemod";
    public ExampleMod() {
        IEventBus bus = FMLJavaModLoadingContext.get().getModEventBus();
        ModFeatures.FEATURES.register(bus);
        ModConfiguredFeatures.CONFIGURED_FEATURES.register(bus);
        ModPlacedFeatures.PLACED_FEATURES.register(bus);
        bus.addListener(ModDatagen::onGatherData);
    }
}

public class ModBlocks {
    public static final DeferredRegister<Block> BLOCKS =
        DeferredRegister.create(ForgeRegistries.BLOCKS, ExampleMod.MOD_ID);
    public static final RegistryObject<Block> MYTHRIL_ORE =
        BLOCKS.register("mythril_ore", () -> new Block(
            BlockBehaviour.Properties.of().mapColor(MapColor.STONE)
                .requiresCorrectToolForDrops().strength(3.0F, 3.0F)));
}

public class ModFeatures {
    public static final DeferredRegister<Feature<?>> FEATURES =
        DeferredRegister.create(ForgeRegistries.FEATURES, ExampleMod.MOD_ID);
    public static final RegistryObject<Feature<OreConfiguration>> MYTHRIL_VEIN =
        FEATURES.register("mythril_vein", () -> new VeinFeature(OreConfiguration.CODEC));
}

public class ModConfiguredFeatures {
    public static final DeferredRegister<ConfiguredFeature<?, ?>> CONFIGURED_FEATURES =
        DeferredRegister.create(Registries.CONFIGURED_FEATURE, ExampleMod.MOD_ID);
    public static final RegistryObject<ConfiguredFeature<?, ?>> CONFIGURED_MYTHRIL =
        CONFIGURED_FEATURES.register("mythril", () -> new ConfiguredFeature<>(
            ModFeatures.MYTHRIL_VEIN.get(),
            new OreConfiguration(List.of(OreConfiguration.target(
                RuleTestUtils.STONE_AND_DEEPSLATE,
                ModBlocks.MYTHRIL_ORE.get().defaultBlockState())), 16)));
}

public class ModPlacedFeatures {
    public static final DeferredRegister<PlacedFeature> PLACED_FEATURES =
        DeferredRegister.create(Registries.PLACED_FEATURE, ExampleMod.MOD_ID);
    public static final RegistryObject<PlacedFeature> PLACED_MYTHRIL =
        PLACED_FEATURES.register("mythril", () -> new PlacedFeature(
            ModConfiguredFeatures.CONFIGURED_MYTHRIL.getHolder().orElseThrow(), List.of(
                CountPlacement.of(2), InSquarePlacement.spread(),
                HeightRangePlacement.uniform(VerticalAnchor.absolute(-64), VerticalAnchor.absolute(-16)),
                BiomeFilter.biome())));
}

@Mod.EventBusSubscriber(modid = ExampleMod.MOD_ID, bus = Mod.EventBusSubscriber.Bus.MOD)
public class ModBiomeModifier {
    @SubscribeEvent
    public static void onBiomeLoading(BiomeLoadingEvent event) {
        if (event.getCategory() == BiomeCategory.MOUNTAIN)
            event.getGeneration().addFeature(GenerationStep.Decoration.UNDERGROUND_ORES,
                ModPlacedFeatures.PLACED_MYTHRIL.getHolder().orElseThrow());
    }
}

public class ModDatagen {
    public static void onGatherData(GatherDataEvent event) {
        event.getGenerator().addProvider(event.includeServer(),
            new DatapackBuiltinEntriesProvider(event.getGenerator().getPackOutput(),
                event.getLookupProvider(), builder -> {
            builder.add(BuiltInRegistries.CONFIGURED_FEATURE,
                ModConfiguredFeatures.CONFIGURED_MYTHRIL.getKey(),
                ModConfiguredFeatures.CONFIGURED_MYTHRIL.get());
            builder.add(BuiltInRegistries.PLACED_FEATURE,
                ModPlacedFeatures.PLACED_MYTHRIL.getKey(),
                ModPlacedFeatures.PLACED_MYTHRIL.get());
        }, Set.of(ExampleMod.MOD_ID)));
    }
}
```

## 6. Design Decision Table

| パターン | 使用タイミング | チャンクロード性能 | メモリ使用量 | カスタマイズ容易性 |
|----------|---------------|-------------------|-------------|-----------------|
| 標準OreFeature + OreConfiguration | 単純な鉱石、バニラ互換 | 最速 | 低 | 低 (サイズ/高さのみ) |
| カスタムFeature (OreFeature継承) | 独自形状の鉱脈 | 高速 | 低～中 | 中 (place()を自由実装) |
| Trident/Part (GeodeFeature式) | 複雑な枝分かれ鉱脈 | 中 | 中 | 高 |
| GregTech Codec Dispatch | 多種多様な鉱脈Generator | 低 | 高 | 最高 |
| データ駆動 (Datapack JSON) | コンテンツ追加が頻繁 | 中 | 中 | 高 |

### RuleTest 選択基準

| RuleTest | 用途 | コスト |
|----------|------|--------|
| `TagMatchTest` | 石/深層岩/ネザーラック/エンドストーン置換 | 最安 |
| `BlockMatchTest` | 特定ブロックのみ置換 | 安 |
| `BlockPredicateTest` | カスタム条件 | 中 |
| `StoneDepthRuleTest` | Y高さ制限 + 深さ分布 | 中 |
| `AndRuleTest / OrRuleTest` | 複合条件 | やや高 |

### 性能ガイドライン

```
1チャンクあたりのFeature試行回数の推奨上限:
  単純鉱石: 3-5回 / 複雑鉱脈: 1-2回 / 巨大鉱脈: チャンク跨ぎ管理が必要
```

## 参照実装

- GregTech `OreGenerator.java`, `OrePlacer.java`, `OreGenCache.java`, `VeinGenerators.java`
- AE2 `SpatialStorageChunkGenerator.java`
- Vanilla `OreFeature.java`, `GeodeFeature.java`, `VegetationPatchFeature.java`
