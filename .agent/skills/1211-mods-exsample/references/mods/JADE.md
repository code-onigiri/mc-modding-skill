# Jade — Mod実例

> ソース: `mods-references/Jade/` | ライセンス: CC BY-NC-SA 4.0

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | ツールチップPlugin, `IWailaPlugin` 段階的登録 |
| [統合モジュール](../patterns/INTEGRATION_MODULE.md) | LookingAt抽象の実装対象、BlockDataProvider+Component |

## 登録構造

```java
@WailaPlugin
public class MyPlugin implements IWailaPlugin {
    @Override public void registerBlockDataProvider(IRegistrar registrar);
    @Override public void registerBlockComponent(IRegistrar registrar);
}
```

- `@WailaPlugin` アノテーションで自動発見
- サーバー側: `registerBlockDataProvider()` データ収集
- クライアント側: `registerBlockComponent()` 表示定義

## 主要ワークフロー

1. **サーバー側データ収集**: `IBlockComponentProvider.requestData()` → BE/Blockからデータ取得 → カスタムパケットでクライアント送信
2. **クライアント側表示**: `IBlockComponentProvider.appendTooltip()` → ツールチップに情報追加

## Addon開発

- `IWailaPlugin` 実装でModブロックの情報表示追加
- `registerBlockDataProvider()` でBEのデータ送信
- `registerBlockComponent()` でツールチップ文字列出力

## NeoForge 1.21.1 移行

- データ同期: SimpleChannel → Payload System
- IdMapper同期: Payload System経由
- `@WailaPlugin` / `IWailaPlugin`: 不変
- サーバー/クライアント分離: 不変
