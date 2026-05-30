# WorldGen（ワールド生成）

## BiomeModifier（NeoForge方式）

NeoForge 1.21.1 では **BiomeModifier** JSON でワールド生成を制御するのが標準的です。

### 1. BiomeModifier JSON

`src/main/resources/data/mymod/neoforge/biome_modifier/` にJSONを配置：

```json
{
  "type": "neoforge:add_features",
  "biomes": "#minecraft:is_overworld",
  "features": "mymod:my_ore_placed",
  "step": "underground_ores"
}
```

### 2. ConfiguredFeature / PlacedFeature の登録

DataGenで生成するのが推奨：

```java
public class ModWorldGenProvider extends DatapackBuiltinEntriesProvider {
    public ModWorldGenProvider(PackOutput output, CompletableFuture<HolderLookup.Provider> registries) {
        super(output, registries, new RegistrySetBuilder()
            .add(Registries.CONFIGURED_FEATURE, context -> {
                context.register(...);
            })
            .add(Registries.PLACED_FEATURE, context -> {
                context.register(...);
            }),
            Set.of(MODID));
    }
}
```

### 3. GatherDataEvent で登録

```java
private void onGatherData(GatherDataEvent event) {
    event.getGenerator().addProvider(true,
        new ModWorldGenProvider(event.getGenerator().getPackOutput(), event.getLookupProvider()));
}
```

## 配置修飾子（Placement Modifier）の例

```java
List<PlacementModifier> placement = List.of(
    CountPlacement.of(10),
    InSquarePlacement.spread(),
    HeightRangePlacement.uniform(VerticalAnchor.absolute(-64), VerticalAnchor.absolute(16)),
    BiomeFilter.biome()
);
```

## テスト

- `/locate feature mymod:my_ore_placed` で生成を確認
- `/place feature mymod:my_ore_placed` で手動配置
- 未探索チャンク（`/forceload` または遠くにテレポート）で新規生成をテスト
