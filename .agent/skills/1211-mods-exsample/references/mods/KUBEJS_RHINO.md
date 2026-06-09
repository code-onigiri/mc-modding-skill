# KubeJS / Rhino — Mod実例

> ソース: `mods-references/KubeJS/`, `mods-references/KubeJS-Rhino/` | ライセンス: LGPL v3 / MPL 2.0

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | BEのJS公開、イベントブリッジ経由ルーティング |
| [スクリプト連携](../patterns/SCRIPTING.md) | イベントブリッジ, 型ラッパー, サンドボックス3層防御 |
| [Mixin戦略](../patterns/MIXIN_STRATEGY.md) | Mixin 50+ (common)、Interface Injection 25+(NeoForge) |
| [構成/トレイト](../patterns/COMPOSITION_TRAIT.md) | Lazy<>, AttachedData, GenericForgeEventConsumer |
| [パフォーマンス/キャッシュ](../patterns/PERFORMANCE_CACHE.md) | ForkJoinPool並列レシピ、IdentityHashMap(TypeWrappers)、Lazy.timeExpiry |
| [レシピ・データ駆動](../patterns/RECIPE_DATA.md) | RecipeSchema+RecipeKey型安全、Runtime DataJson生成 |
| [レジストリ管理](../patterns/REGISTRY_MANAGEMENT.md) | RegistryInfo+BuilderMap動的、CodecTypeWrapper |

## 登録構造

```
KubeJSPlugins (kubejs.plugins.txt 発見)
  └─ KubeJSPlugin (20+フック)
      ├─ registerEvents() → EventGroup
      ├─ registerClasses() → ClassFilter
      ├─ registerBindings() → JSグローバル
      └─ registerTypeWrappers() → TypeWrappers
```

- `kubejs.plugins.txt` テキストファイルでPlugin発見 (Java SPI不使用)
- Pluginは20+ライフサイクルフック持つ
- `KubeJSPlugins.load()` が全Mod JARの`kubejs.plugins.txt`をスキャン

## 主要クラス階層

```
KubeJSPlugin (プラグインインターフェース)
  ├─ BuiltinKubeJSPlugin (KubeJS標準)
  └─ BuiltinKubeJSForgePlugin (Forge固有)

ScriptPack (スクリプト管理)
  ├─ ScriptFile / ScriptFileInfo
  └─ ScriptType (STARTUP/SERVER/CLIENT)

EventGroup (イベント定義)
  └─ EventHandler (BaseFunction継承、JSから呼出可能)

ClassFilter (サンドボックス)
  └─ deny/allow 3層: V_DENY(-1)/V_DEF(0)/V_ALLOW(1)
```

## 主要ワークフロー

1. **Plugin読み込み**: Mod JARスキャン → `kubejs.plugins.txt` → `KubeJSPlugin` ロード → 各フック実行
2. **スクリプト実行**: ScriptPack読み込み → ScriptFile評価 → グローバルバインディング設定 → イベント登録
3. **イベントルーティング**: JS `onEvent()` → `EventGroup` → `EventHandler.listeners` 実行 → Java側イベント
4. **型変換**: JS値 → `TypeWrappers` (IdentityHashMap) → `TypeWrapperFactory` → Java型
5. **レシピ**: `RecipeSchema` (RecipeKey配列) → BuilderMap → サーバー起動時DataJson生成

## BE設計の特徴

- **直接所有せず**: KubeJSは自前BEをほぼ持たない、既存Mod BEにJSアクセスを提供
- **イベントルーティング**: `BlockEvents.rightClicked` → Entity/BE参照 → JS側で処理
- **Interface Injection (Neo)**: 25+クラスにMixin代替で注入 (安全)
- **Lazy + timeExpiry**: `Lazy.of(supplier, expiresInMs)`で定期再計算

## Addon開発

- スクリプト追加のみでMod機能をJSから利用可能 (プログラマー不要)
- `onEvent()` でイベントフック (`BlockEvents.rightClicked`, `ItemEvents.crafted` 等)
- `RecipeSchema` 登録でカスタムレシピタイプを作成
- `startup_scripts` / `server_scripts` / `client_scripts` の種別分離
- `kubejs.plugins.txt` にPluginクラスを記述して独自拡張

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| Mixin | `@Mixin` 50+ | `Interface Injection` 25+ (より安全) |
| 型変換 | NBT | `CodecTypeWrapper` (Codec↔JS) |
| コンポーネント | - | Data Component JSラッパー追加 |
