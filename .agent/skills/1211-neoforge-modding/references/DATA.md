# DataGen（データ生成）

Data Generatorを使うと、JSON（blockstate, model, recipe, loot table, tags, lang, datapack registry など）をコードから生成できる。手書きJSONのミスを防ぎ、リファクタリング時の整合性を保つ。

## セットアップ

`build.gradle` の `data` run と `sourceSets.main.resources { srcDir 'src/generated/resources' }` を確認（SETUP.md参照）。

メインModクラスで `GatherDataEvent` をリッスンする：

```java
@Mod(MODID)
public class MyMod {
    public MyMod(IEventBus modEventBus) {
        modEventBus.addListener(this::onGatherData);
    }

    private void onGatherData(GatherDataEvent event) {
        DataGenerator generator = event.getGenerator();
        PackOutput packOutput = generator.getPackOutput();
        ExistingFileHelper existingFileHelper = event.getExistingFileHelper();
        CompletableFuture<HolderLookup.Provider> lookupProvider = event.getLookupProvider();

        boolean server = event.includeServer();
        boolean client = event.includeClient();

        if (server) {
            generator.addProvider(true, new ModRecipeProvider(packOutput, lookupProvider));
            generator.addProvider(true, new ModLootTableProvider(packOutput, lookupProvider));
            generator.addProvider(true, new ModBlockTagsProvider(packOutput, lookupProvider, existingFileHelper));
            generator.addProvider(true, new ModItemTagsProvider(packOutput, lookupProvider, existingFileHelper));
        }
        if (client) {
            generator.addProvider(true, new ModBlockStateProvider(packOutput, existingFileHelper));
            generator.addProvider(true, new ModItemModelProvider(packOutput, existingFileHelper));
            generator.addProvider(true, new ModLanguageProvider(packOutput, "en_us"));
        }
    }
}
```

実行：`./gradlew runData`

## Recipe Provider

```java
public class ModRecipeProvider extends RecipeProvider {
    public ModRecipeProvider(PackOutput output, CompletableFuture<HolderLookup.Provider> registries) {
        super(output, registries);
    }

    @Override
    protected void buildRecipes(RecipeOutput consumer) {
        ShapedRecipeBuilder.shaped(RecipeCategory.MISC, ModItems.MY_ITEM.get())
            .pattern(" A ")
            .pattern("A A")
            .pattern(" A ")
            .define('A', Items.IRON_INGOT)
            .unlockedBy("has_iron", has(Items.IRON_INGOT))
            .save(consumer);
    }
}
```

NeoForge 1.21.1 では `RecipeOutput` が `save()` の引数です。

## Loot Table Provider

```java
public class ModLootTableProvider extends LootTableProvider {
    public ModLootTableProvider(PackOutput output, CompletableFuture<HolderLookup.Provider> registries) {
        super(output, Collections.emptySet(), List.of(
            new SubProviderEntry(ModBlockLoot::new, LootContextParamSets.BLOCK)
        ), registries);
    }
}

public class ModBlockLoot extends BlockLootSubProvider {
    protected ModBlockLoot() {
        super(Collections.emptySet(), FeatureFlags.REGISTRY.allFlags());
    }

    @Override
    protected void generate() {
        dropSelf(ModBlocks.MY_BLOCK.get());
        add(ModBlocks.MY_ORE.get(), block -> createOreDrop(block, ModItems.MY_RAW_ITEM.get()));
    }

    @Override
    protected Iterable<Block> getKnownBlocks() {
        return ModBlocks.BLOCKS.getEntries().stream().map(Holder::value)::iterator;
    }
}
```

## BlockState Provider

```java
public class ModBlockStateProvider extends BlockStateProvider {
    public ModBlockStateProvider(PackOutput output, ExistingFileHelper exFileHelper) {
        super(output, MODID, exFileHelper);
    }

    @Override
    protected void registerStatesAndModels() {
        simpleBlock(ModBlocks.MY_BLOCK.get(),
            models().cubeAll("my_block", modLoc("block/my_block")));
        horizontalBlock(ModBlocks.MY_FACING_BLOCK.get(),
            models().orientable("my_facing_block",
                modLoc("block/my_facing_block_side"),
                modLoc("block/my_facing_block_front")));
    }
}
```

## Item Model Provider

```java
public class ModItemModelProvider extends ItemModelProvider {
    public ModItemModelProvider(PackOutput output, ExistingFileHelper existingFileHelper) {
        super(output, MODID, existingFileHelper);
    }

    @Override
    protected void registerModels() {
        basicItem(ModItems.MY_ITEM.get());
        withExistingParent(ModBlocks.MY_BLOCK.getId().getPath(), modLoc("block/my_block"));
    }
}
```

## Tag Provider

### Block Tags

```java
public class ModBlockTagsProvider extends BlockTagsProvider {
    public ModBlockTagsProvider(PackOutput output, CompletableFuture<HolderLookup.Provider> lookupProvider, ExistingFileHelper existingFileHelper) {
        super(output, lookupProvider, MODID, existingFileHelper);
    }

    @Override
    protected void addTags(HolderLookup.Provider provider) {
        tag(BlockTags.MINEABLE_WITH_PICKAXE).add(ModBlocks.MY_BLOCK.get());
        tag(BlockTags.NEEDS_IRON_TOOL).add(ModBlocks.MY_ORE.get());
    }
}
```

### Item Tags

```java
public class ModItemTagsProvider extends ItemTagsProvider {
    public ModItemTagsProvider(PackOutput output, CompletableFuture<HolderLookup.Provider> lookupProvider, ExistingFileHelper existingFileHelper) {
        super(output, lookupProvider, null, MODID, existingFileHelper); // BlockTagsProviderへの依存がない場合null
    }

    @Override
    protected void addTags(HolderLookup.Provider provider) {
        tag(ItemTags.ARROWS).add(ModItems.MY_ARROW.get());
    }
}
```

## Language Provider

```java
public class ModLanguageProvider extends LanguageProvider {
    public ModLanguageProvider(PackOutput output, String locale) {
        super(output, MODID, locale);
    }

    @Override
    protected void addTranslations() {
        addBlock(ModBlocks.MY_BLOCK, "My Block");
        addItem(ModItems.MY_ITEM, "My Item");
        add("itemGroup.examplemod.example_tab", "Example Tab");
    }
}
```

## Datapack Registry（WorldGen等）

1.21.x では WorldGen（ConfiguredFeature, PlacedFeature など）は Datapack Registry として扱われます。コードから生成するには `DatapackBuiltinEntriesProvider` + `RegistrySetBuilder` を使います。

```java
public class ModDatapackEntriesProvider extends DatapackBuiltinEntriesProvider {
    public ModDatapackEntriesProvider(PackOutput output, CompletableFuture<HolderLookup.Provider> registries) {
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

登録は `GatherDataEvent` で：

```java
private void onGatherData(GatherDataEvent event) {
    event.getGenerator().addProvider(true, new ModDatapackEntriesProvider(event.getGenerator().getPackOutput(), event.getLookupProvider()));
}
```

## 実行と検証

```bash
./gradlew runData
```

生成物は `src/generated/resources/` に出力される。`sourceSets.main.resources { srcDir 'src/generated/resources' }` で読み込まれる。

既存ファイルと競合する場合は `--existing` 引数で参照先を指定する。既存ファイルを手動で上書きしたい場合は `src/main/resources` の該当JSONを削除してから `runData` を実行する。
