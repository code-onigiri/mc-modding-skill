# EMI — Mod実例

> ソース: `mods-references/EMI/` | ライセンス: MIT

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | ComponentChanges, Codecシリアライズ, スタック比較 |
| [統合モジュール](../patterns/INTEGRATION_MODULE.md) | XEI抽象化対象、EmiPluginレシピ提供API |

## 登録構造

```java
// 1.17+ 新API
public class MyPlugin implements EmiPlugin {
    @Override public void register(EmiRegistrar registrar) {
        registrar.addCategory(myCategory);
        registrar.addRecipe(myRecipe);
        registrar.addDragDropHandler(myHandler);
    }
}
```

- `EmiPlugin` インターフェース実装で自動発見
- `EmiRegistrar` が全登録を一元管理 (カテゴリ/レシピ/ハンドラ)

## 主要クラス階層

```
EmiPlugin (Modエントリポイント)
  └─ register(EmiRegistrar)

EmiStack (入出力表現)
  └─ ComponentChanges (Data Component差)

EmiRecipe (レシピ表示)
  ├─ EmiIngredient (入力)
  └─ EmiStack (出力)
```

## 主要ワークフロー

1. **Plugin登録**: `EmiPlugin.register()` → `EmiRegistrar` にカテゴリ/レシピ/ハンドラ追加
2. **スタック比較**: `EmiStack` + `ComponentChanges` でData Componentを含む完全比較
3. **レシピ表示**: `EmiRecipe.getInputs()` / `getOutputs()` で入出力

## Addon開発

- `EmiPlugin` 実装でEMI対応レシピ表示
- `EmiStack` + `ComponentChanges` でData Component対応レシピの正確な表示
- `EmiDragDropHandler` でGUI連携
- `EmiRecipe` 継承でカスタムレシピ表示

## NeoForge 1.21.1 移行

`EmiPlugin` / `EmiRegistrar` 基本構造は不変。
ComponentChanges + Codecシリアライズ標準対応。
Data Componentベースのスタック比較。
