# Just Enough Items (JEI) — Mod実例

> ソース: `mods-references/JustEnoughItems/` | ライセンス: MIT

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | Plugin API段階的登録、カテゴリ/レシピ/ハンドラの3フェーズ分離 |
| [統合モジュール](../patterns/INTEGRATION_MODULE.md) | XEI抽象化対象、IModPluginレシピ提供API |

## 登録構造

```java
@JeiPlugin // Modエントリポイント
public class MyPlugin implements IModPlugin {
    @Override public void registerCategories(IRecipeCategoryRegistration registration);
    @Override public void registerRecipes(IRecipeRegistration registration);
    @Override public void registerRecipeTransferHandlers(IRecipeTransferRegistration registration);
}
```

- `@JeiPlugin` アノテーションでMod JARから自動発見
- 3フェーズ登録でロード順序依存問題を解決
- 段階的分離: カテゴリ→レシピ→転送ハンドラ

## 主要クラス階層

```
IModPlugin (Modエントリポイント)
  ├─ registerCategories (カテゴリ定義)
  ├─ registerRecipes (レシピデータ)
  └─ registerRecipeTransferHandlers (インベントリ転送)

IRecipeCategory<T> (カテゴリ)
  ├─ getRecipeClass() / setRecipe(IRecipeBuilder)
  └─ drawBackground/icon/label

IRecipeTransferHandler (転送)
  ├─ Container↔インベントリ変換
  └─ クリック操作でレシピ反映
```

## 主要ワークフロー

1. **Plugin発見**: `@JeiPlugin` → `IModPlugin.load()` → `IModPlugin` インスタンス化
2. **カテゴリ登録**: `registerCategories()` → GUI背景/アイコン/ラベル定義
3. **レシピ登録**: `registerRecipes()` → レシピデータ提供
4. **転送ハンドラ**: `registerRecipeTransferHandlers()` → クリックで自動配置

## Addon開発

- `IModPlugin` 実装でレシピ表示追加
- `IRecipeCategory` でカスタムレシピカテゴリ
- `IRecipeTransferHandler` で1クリック自動クラフト
- ベンチマークモード: `/jei` コマンドでパフォーマンス測定

## NeoForge 1.21.1 移行

基本構造 (`@JeiPlugin` / `IModPlugin`) は不変。
Data Component対応レシピAPIが追加。
