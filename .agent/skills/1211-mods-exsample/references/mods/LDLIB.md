# LDLib-Architectury — Mod実例

> ソース: `mods-references/LDLib-Architectury/` | ライセンス: LGPL v3

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | SyncData自動双方向同期、Widgetツリー+レイアウト自動計算 |
| [GUI/UI](../patterns/GUI_FRAMEWORKS.md) | ModularUI Widgetツリー, SyncData自動双方向パケット, SceneWidget 3D |
| [ビルドアーキテクチャ](../patterns/BUILD_ARCHITECTURE.md) | Architecturyマルチローダー |

## 登録構造

```
ModularUI (Widgetツリールート)
  └─ Widget (SlotWidget/TankWidget/ButtonWidget/ProgressWidget/SceneWidget 40+種)
      └─ IGuiTexture (テクスチャ参照抽象 15+実装)

SyncData.SyncDataManager (自動同期管理)
  └─ SyncData<?> (Int/Boolean/String等)

SceneWidget (3Dシーン埋め込み)
  └─ SceneWidget.Renderer (カスタム3D描画)
```

## 主要ワークフロー

1. **UI構築**: `ModularUI.build()` → Widgetツリー構築 → レイアウト自動計算
2. **同期**: `SyncData.set(value)` → 変更検出 → 自動双方向パケット送信
3. **Widgetバインディング**: WidgetがSyncDataにバインド → 値変更時UI自動更新

## BE設計の特徴

- **SyncData**: 値変更を自動検出、サーバー↔クライアント双方向パケットを自動送信
- **Widgetツリー**: 親子構造 + レイアウト自動計算 = 宣言的UI構築
- **SceneWidget**: 3DシーンをUI内に埋め込み
- **IGuiTexture階層**: リソースロケーション/テクスチャATM/塗り潰し15+種でTexture参照を抽象化

## Addon開発

- Widget継承でカスタムUI部品作成
- `SyncData` 登録で自動同期対応
- `SceneWidget` で3Dシーン追加
- `IGuiTexture` 実装でTexture参照カスタマイズ
- GregTechがLDLibを採用 (ModularUI + SyncData)

## NeoForge 1.21.1 移行

- Widgetツリー + SyncData: 不変
- Data Component連携可能に
- リソース: `new ResourceLocation(...)` → `ResourceLocation.fromNamespaceAndPath(...)`
- Architectury継続
