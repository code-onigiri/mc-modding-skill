# レジストリ管理 — 非自明な設計パターン

## 概要

DeferredRegisterの使い方だけでは足りない。大量のオブジェクトをどう体系的に登録するか、カスタムレジストリの設計、型安全なラッパー、フリーズライフサイクルといった高度なパターン。

## パターン一覧

### 1. カスタムレジストリ + フリーズライフサイクル (GregTech)
- `GTRegistry<K, V>`: Forge登録と完全独立した独自レジストリ
- 状態遷移: **unfrozen → frozen**（任意でunfreeze可能）
- `MaterialRegistry` はさらに詳細: Phase.PRE → OPEN → CLOSED → FROZEN
- **類似:** Create `CreateBuiltInRegistries` + `SimpleRegistry`

### 2. 型安全RegistryObject階層 (Mekanism)
- `RegistryObject<T>` を直接使わず、全レジストリ型に専用ラッパー（50+クラス）
- `BlockRegistryObject<BLOCK, ITEM>` / `FluidRegistryObject` / `SoundEventRegistryObject` ...
- 各ラッパーはドメイン固有メソッドを提供

### 3. DoubleDeferredRegister パターン (Mekanism)
- 2つの `DeferredRegister` を内包してBlock+BlockItemを同時登録
- Fluid版は **4重登録**: FluidType + Still + Flowing + Block + Bucket

### 4. 宣言的レジストリ保持 + bind関数 (Botania)
- 全ブロック/アイテムを `public static final` で宣言、`bind()` 関数で登録

### 5. アノテーションスキャンによるAddon発見 (GregTech)
- `@GTAddon` + `IGTAddon` でAddonを自動発見（ASMスキャン）

### 6. Resource Enum駆動登録 (Mekanism)
- Enum定義 → プログラムループでItem/Blockを一括登録、タグ/色/テクスチャも自動派生

### 7. 複数独立レジストリの分散管理 (Ars Nouveau)
- タイプごとに独立した `ConcurrentHashMap` ベースの小レジストリ群、`APIRegistry` で集約

### 8. 仮想レジストリ (GregTech Placeholders)
- 実在しないプレースホルダーItem/Blockを仮想レジストリで管理（レシピ表示・プレビュー用）

## BlockEntity登録パターン横断

### A. BE登録API比較

```java
// 1. DeferredRegister (Forge標準)
DeferredRegister<BlockEntityType<?>> REG =
    DeferredRegister.create(ForgeRegistries.BLOCK_ENTITY_TYPES, MODID);
REG.register("my_be", () -> BlockEntityType.Builder.of(MyBE::new, MyBlock.BLOCK).build(null));
// 2. Registrate: CreateRegistrate + CreateBlockEntityBuilder
// 3. Mekanism型安全ラッパー: TileEntityTypeRegistryObject<T>
// 4. Botania抽象bind: bind(MyBE.class, "my_be", MyBlock::new)
```

### B. BEと対応Blockの関係設計

```java
// 1対1: BlockEntityType.Builder.of(MyBE::new, MyBlock.INSTANCE)
// 1対多: BlockEntityType.Builder.of(SharedBE::new, BlockA.INSTANCE, BlockB.INSTANCE)
// BEなし: Block.tick() + BlockState で代用（Botania機能花）
```

## DeferredRegister 全レジストリ型対応

### 網羅的セットアップ（4型）

```java
public class ModRegistries {
    public static final DeferredRegister<Block> BLOCKS =
        DeferredRegister.create(ForgeRegistries.BLOCKS, MODID);
    public static final DeferredRegister<Item> ITEMS =
        DeferredRegister.create(ForgeRegistries.ITEMS, MODID);
    public static final DeferredRegister<BlockEntityType<?>> BLOCK_ENTITIES =
        DeferredRegister.create(ForgeRegistries.BLOCK_ENTITY_TYPES, MODID);
    public static final DeferredRegister<RecipeSerializer<?>> RECIPE_SERIALIZERS =
        DeferredRegister.create(ForgeRegistries.RECIPE_SERIALIZERS, MODID);

    public static void register(IEventBus bus) {
        BLOCKS.register(bus);
        ITEMS.register(bus);
        BLOCK_ENTITIES.register(bus);
        RECIPE_SERIALIZERS.register(bus);
    }
}
```

### 型安全 RegistryObject ラッパー階層

```java
public class DeferredBlock<T extends Block> {
    private final RegistryObject<T> obj;
    public DeferredBlock(RegistryObject<T> obj) { this.obj = obj; }
    public T get() { return obj.get(); }
    public ResourceLocation getId() { return obj.getId(); }
}

public class DeferredItem<T extends Item> {
    private final RegistryObject<T> obj;
    public DeferredItem(RegistryObject<T> obj) { this.obj = obj; }
    public T get() { return obj.get(); }
    public ResourceLocation getId() { return obj.getId(); }
}

public class DeferredBlockEntity<T extends BlockEntity> {
    private final RegistryObject<BlockEntityType<T>> obj;
    private final Supplier<? extends Block> validBlock;
    public DeferredBlockEntity(RegistryObject<BlockEntityType<T>> obj, Supplier<? extends Block> validBlock) {
        this.obj = obj; this.validBlock = validBlock;
    }
    public BlockEntityType<T> get() { return obj.get(); }
    public Block getValidBlock() { return validBlock.get(); }
}
```

## Codec ベースカスタムレジストリ

### RegistryBuilder による定義

```java
public class ModCustomRegistries {
    private static final ResourceLocation SPELL_KEY = new ResourceLocation(MODID, "spell");

    public static final RegistryBuilder<Spell> SPELL = new RegistryBuilder<>(SPELL_KEY)
        .sync(true).maxId(256).hasNetwork();

    public static void registerNewRegistries(NewRegistryEvent event) {
        event.register(SPELL);
    }

    public record Spell(ResourceLocation id, int manaCost, int cooldown,
                        Component displayName, Consumer<Level> action) {
        public static final Codec<Spell> CODEC = RecordCodecBuilder.create(inst -> inst.group(
            ResourceLocation.CODEC.fieldOf("id").forGetter(Spell::id),
            Codec.INT.fieldOf("mana_cost").forGetter(Spell::manaCost),
            Codec.INT.fieldOf("cooldown").forGetter(Spell::cooldown),
            ComponentSerialization.CODEC.fieldOf("display_name").forGetter(Spell::displayName)
        ).apply(inst, (id, mana, cd, name) -> new Spell(id, mana, cd, name, (level) -> {})));
    }
}
```

### 値登録

```java
public class ModSpells {
    public static final RegistryObject<Spell> FIREBALL = RegistryObject.create(
        new ResourceLocation(MODID, "fireball"), ModCustomRegistries.SPELL.getRegistryKey());

    public static void register(RegisterEvent event) {
        event.register(ModCustomRegistries.SPELL.getRegistryKey(), helper -> {
            helper.register(new ResourceLocation(MODID, "fireball"),
                new Spell.Simple(MODID + ":fireball", 30, 100, "Fireball", FireballSpell::new));
            helper.register(new ResourceLocation(MODID, "heal"),
                new Spell.Simple(MODID + ":heal", 50, 60, "Heal", HealingSpell::new));
        });
    }
}
```

## DataFixerUpper マイグレーション

```java
public class ModDataFixers {
    public static final DataFixer FIXER = DataFixers.getDataFixer();

    public static void registerFixes() {
        DataFixesManager.addFix(new SimpleRenameDataFix(
            DataFixTypes.BLOCK_ENTITY_NAME,
            new RenameMap()
                .rename("old_machine", "modern_machine")
                .rename("legacy_crusher", "crusher_mk2"), 1));

        DataFixesManager.addFix(new BlockStateRenameFix(2) {
            @Override
            protected IDataWalker createWalker() {
                return new BlockRenameFix.RenameFixWalker(DataFixTypes.BLOCK_STATE,
                    Map.of(new ResourceLocation("mod", "old_block"),
                           new ResourceLocation("mod", "renamed_block")));
            }
        });
    }

    private static class SimpleRenameDataFix extends DataFix {
        private final RenameMap renames;
        private final DataFixTypes type;

        SimpleRenameDataFix(DataFixTypes type, RenameMap renames, int version) {
            super(new DataFixUpperVersion(version));
            this.type = type; this.renames = renames;
        }

        @Override
        public TypeRewriteRule makeRule() {
            return fixTypeEvery(type.name(),
                this.getInputSchema().getType(type.getSchemaReference()),
                this.getOutputSchema().getType(type.getSchemaReference()),
                dynamic -> {
                    String id = dynamic.get("id").asString("");
                    return renames.hasRename(id)
                        ? dynamic.set("id", dynamic.createString(renames.apply(id)))
                        : dynamic;
                });
        }
    }
}
```

## レジストリ検証パターン

### 欠落・重複エントリ検出

```java
public class RegistryValidator {
    public static <T> void validateRegistry(IForgeRegistry<T> registry, String name) {
        Set<ResourceLocation> ids = new HashSet<>();
        Set<ResourceLocation> duplicates = new LinkedHashSet<>();
        for (Map.Entry<ResourceLocation, T> entry : registry.getEntries()) {
            if (!ids.add(entry.getKey())) duplicates.add(entry.getKey());
        }
        if (!duplicates.isEmpty())
            LogManager.getLogger().error("[{}] Duplicate entries: {}", name, duplicates);
    }

    public static void validateAll() {
        validateRegistry(ForgeRegistries.BLOCKS.get(), "blocks");
        validateRegistry(ForgeRegistries.ITEMS.get(), "items");
    }
}
```

## 完全なエンドツーエンド登録例

### オーケストレーション概要

```java
public class ModMain {
    public static final String MODID = "examplemod";

    public ModMain(IEventBus modBus) {
        ModRegistries.register(modBus);
        ModBlocks.init();
        ModBlockEntities.init();
        ModItems.init();
        ModRecipes.init();
        modBus.addListener(ModCustomRegistries::registerNewRegistries);
        modBus.addListener(ModSpells::register);
    }
}
```

ブロック/BlockEntity/アイテム/レシピは独立したクラスで宣言し、`ModMain` がそれらを束ねる。`DeferredBlock`/`DeferredBlockEntity`/`RegistryObject<Item>` を静的フィールドで保持し、対応する `init()` で初期化する。カスタムレジストリは `NewRegistryEvent` + `RegisterEvent` で追加する。
