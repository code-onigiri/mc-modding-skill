# ModernUI — Mod実例

> ソース: `mods-references/ModernUI/` | ライセンス: LGPL v3

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | 独自BE管理機構、メッセージパイプ経由UI同期 |
| [GUI/UI](../patterns/GUI_FRAMEWORKS.md) | 専用UIスレッド分離, メッセージパイプ, Granite GPUレンダリング |
| [ビルドアーキテクチャ](../patterns/BUILD_ARCHITECTURE.md) | common/forge/fabric三層、ServiceLoader分離(MuiPlatform) |

## 登録構造

```
MuiPlatform (ServiceLoader発見)
  ├─ MuiPlatformForge (Forge実装)
  └─ MuiPlatformFabric (Fabric実装)

NetworkMessages (sealed class)
  ├─ NetworkHandler 基底
  └─ Client (sealed、class読み込みガード)
```

- `ServiceLoader` でプラットフォーム実装発見
- `sealed class` でネットワークハンドラの継承制限
- ForgeとFabricの共通インターフェースをServiceLoaderで提供

## 主要クラス階層

```
MuiPlatform (ServiceLoader単一実装)
  ├─ getBootstrapPath()
  ├─ registerConfig()
  └─ createConfig()

NetworkMessages (sealed、クライアントガード付き)
  ├─ NetworkHandler sealed
  └─ Client sealed (class読み込み=assert FMLEnvironment.dist.isClient())
```

## 主要ワークフロー

1. **UIスレッド**: ワールドTICKとは独立した専用スレッドでUI描画、メインスレッドをブロックしない
2. **メッセージパイプ**: UI↔メインスレッド間で非同期メッセージをキュー送信 (スレッドセーフ)
3. **Granite**: GPUベースの高速レンダリングバックエンド

## BE設計の特徴

- ModernUI自体はBEを限定的にしか持たず、他ModへのUIライブラリとして機能
- メッセージパイプ経由でBEデータをUIスレッドに非同期送信

## Addon開発

- ModernUIをライブラリ依存として追加
- `MuiPlatform` 経由でプラットフォーム実装取得
- メッセージパイプ経由でスレッドセーフなデータ同期
- `ConfigItem<?>` で型安全な設定追加
- UIコンポーネント自作可能

## NeoForge 1.21.1 移行

最小限の変更:
- UIスレッド分離: 不変
- Granite: 不変
- メッセージパイプ: Payload System対応 (任意)
- リソース: `new ResourceLocation(...)` → `ResourceLocation.fromNamespaceAndPath(...)`
