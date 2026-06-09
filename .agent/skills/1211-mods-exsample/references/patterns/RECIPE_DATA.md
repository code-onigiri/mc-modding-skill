# レシピ・データ駆動設計 — 設計パターン比較

> 対象: Mekanism IndexedRecipe, JEI/EMI Plugin, Jade Plugin, KubeJS, SuperbWarfare GunData JSON
> Forge 1.20.1

## 概要

レシピシステムとデータ駆動設計は、Modの拡張性とパフォーマンスを左右する。ここでは「大規模インデックス」「プラグインAPI」「JSON駆動」「Codecファースト」の観点で比較する。

---

## 1. Mekanism — 逆引きインデックスレシピ

**参照**: `mods-references/Mekanism/`

### 1.1 課題: 大規模レシピでのO(n)ルックアップ

Mekanismは数百〜数千のレシピを持つ。レシピタイプ数も多く、入力条件に応じて高速にレシピを特定する必要がある。

### 1.2 解決: IngredientType別逆引きインデックス

```
レシピ入力条件 → IngredientType判定 → 逆引きインデックス参照 → O(1)でレシピ特定
```

```java
public class InputRecipeCache {
    // IngredientType ごとの逆引きマップ
    Map<IngredientType<?>, Map<Ingredient, List<MekanismRecipe>>> byIngredient;
}
```

**IngredientType**: ITEM / GAS / FLUID / HEAT / InfuseType / Pigment / Slurry

**ルックアップフロー**:
1. タイルが `CachedRecipe` を保持
2. 入力変化時に入力条件に対応するIngredientTypeを判定
3. 逆引きインデックスで該当レシピ一覧をO(1)取得
4. フィルタリング → 最適レシピを選択

### 1.3 CachedRecipe ビルダー

```java
CachedRecipe<MekanismRecipe> cachedRecipe = CachedRecipe.builder(recipeType)
    .setEnergyRequirements(() -> energyContainer.getEnergyPerTick())
    .setCanHolderFunction(() -> inventory.canProcess())
    .setRequiredTicks(() -> recipe.getTicks())
    .setOnFinish(() -> outputItems())
    .build();
```

---

## 2. JEI / EMI / Jade — プラグインAPI

**参照**: `mods-references/JustEnoughItems/`, `mods-references/EMI/`, `mods-references/Jade/`

### 2.1 JEI Plugin — 段階的登録

```java
@JeiPlugin
public class MyPlugin implements IModPlugin {
    @Override
    public void registerCategories(IRecipeCategoryRegistration registration) {
        // カテゴリ登録 (レシピ種類ごとの表示方法)
    }
    @Override
    public void registerRecipes(IRecipeRegistration registration) {
        // レシピデータ登録
    }
    @Override
    public void registerRecipeTransferHandlers(IRecipeTransferRegistration reg) {
        // GUIからの自動クラフト配置
    }
}
```

段階的登録によりロード順序問題を回避。他Modが先にカテゴリを登録しても後からレシピを追加できる。

### 2.2 EMI — ComponentChanges + Codec

EMIはData Componentを意識したAPI。`EmiStack` によるアイテム比較、`ComponentChanges` による入出力差分表現。

### 2.3 Jade — ツールチッププラグイン

```java
@WailaPlugin
public class MyPlugin implements IWailaPlugin {
    @Override
    public void register(IWailaCommonRegistration registration) {
        registration.registerBlockDataProvider(MyProvider.class, MyBlock.class);
    }
    @Override
    public void registerClient(IWailaClientRegistration registration) {
        registration.registerBlockComponent(MyComponent.class, MyBlock.class);
    }
}
```

インターフェース実装 + コールバック登録でロード順序問題を回避する点はJEI/EMIと共通。

---

## 3. SuperbWarfare — JSONデータ駆動 + アタッチメント

**参照**: `mods-references/SuperbWarfare/`

### 3.1 GunData JSON

```json
{
  "gunType": "assault_rifle",
  "damage": 8.5,
  "fireRate": 600,
  "magazine": 30,
  "reloadTime": 2.4,
  "attachments": ["scope", "grip", "muzzle"]
}
```

### 3.2 アタッチメントModifier

各アタッチメントはパラメータModify用JSON:

```json
{
  "modifies": ["damage", "recoil"],
  "damage": {"multiply": 1.15},
  "recoil": {"add": -0.1}
}
```

**設計ポイント**: JSONが全調整パラメータを保持 → コード変更なしでバランス調整可能。

---

## 4. KubeJS — Codecファースト設計

**参照**: `mods-references/KubeJS/`

```
Java Codec ←→ JSON ←→ JS Wrapper
```

CodecTypeWrapperでCodec → JSラッパー変換を自動化。Codecさえ定義すればJS/JSON/Javaの3方向が自動変換される。

---

## 5. 設計判断の比較

| 観点 | Mekanism | JEI/EMI/Jade | SuperbWarfare | KubeJS |
|------|----------|--------------|---------------|--------|
| データ形式 | インメモリインデックス | プラグインAPI | JSONファイル | Codec + JS |
| 拡張方法 | API継承 | Plugin登録 | JSON追加 | JSスクリプト |
| パフォーマンス | O(1)逆引き | オンデマンド | JSONロード時 | ランタイム解釈 |
| ロード順問題 | なし | Plugin段階登録で解決 | なし(ファイルベース) | スクリプト順次実行 |

## BlockEntityレシピ処理パターン

### A. 加工BEの基本設計

```java
public abstract class ProcessingBE extends BlockEntity {
    protected RecipeHolder currentRecipe;
    protected int progress;
    protected int totalTime;

    // レシピルックアップ戦略

    // パターン1: 毎Tick検索 (小規模向け)
    public void findRecipe() {
        currentRecipe = level.getRecipeManager()
            .getRecipeFor(MyRecipe.TYPE, container, level).orElse(null);
    }

    // パターン2: 入力変化時のみ検索 (Mekanism/GT)
    // 入力スロット変更イベント → findRecipeOnce
    // → 以降はcurrentRecipeをキャッシュ

    // パターン3: インデックス検索 (Mekanism InputRecipeCache / GT RecipeDB)
    // O(1)逆引きインデックスで高速化
}
```

### B. Progress管理と同期

```java
public class ProcessingBE extends BlockEntity {
    // サーバー専用
    private int progress;
    private int totalTime;

    // クライアント表示用 (ContainerData経由)
    // → progress / totalTime をMenu/Screenに提供
    // → Screenは progress*100/totalTime で進行度%計算
}
```

### C. Mod別レシピ処理BE比較

| Mod | ルックアップ方式 | キャッシュ | 進捗同期 |
|-----|----------------|-----------|---------|
| Mekanism | InputRecipeCache(O(1)) | CachedRecipe保持 | ContainerData |
| GT | RecipeDB(木構造) | StagingRecipeDB | @SyncToClient |
| Create | レシピマネージャ参照 | ProcessingBehaviour | ContainerData |
