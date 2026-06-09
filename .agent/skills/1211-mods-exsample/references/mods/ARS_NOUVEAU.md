# Ars Nouveau — Mod実例

> ソース: `mods-references/Ars-Nouveau/` | ライセンス: LGPL v3

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | ArsBaseBlockEntity基底、儀式/機能/マナBEの3分類 |
| [スペル/エフェクト](../patterns/SPELL_EFFECT.md) | Glyph+Context 抽象化, SpellResolver 実行, 動的SpellData |
| [エネルギーシステム](../patterns/POWER_SYSTEMS.md) | Sourceエネルギー、Capability提供 |
| [レジストリ管理](../patterns/REGISTRY_MANAGEMENT.md) | 分散レジストリ(GlyphRegistry/PerkRegistry/RitualRegistry等)、ConcurrentHashMap |
| [システム構成](../patterns/CONFIG_SYSTEMS.md) | ForgeConfigSpec管理 + 動的スペル個別Config、ANModConfig |
| [パフォーマンス/キャッシュ](../patterns/PERFORMANCE_CACHE.md) | EventQueue (ITimedEvent)、tickベース遅延処理 |
| [AI/エンティティ](../patterns/AI_ENTITY.md) | SummonEntity基本、Mana維持型 |

## 登録構造

```java
// 分散レジストリ: 各レジストリが独立したConcurrentHashMap
GlyphRegistry.spellpartMap (ConcurrentHashMap<ResourceLocation, AbstractSpellPart>)
PerkRegistry.PERKS (ConcurrentHashMap<ResourceLocation, Perk>)
RitualRegistry.RITUALS (ConcurrentHashMap<ResourceLocation, Ritual>)
FamiliarRegistry.FAMILIARS
BehaviorRegistry

// 動的スペル個別Config
spellBuilder = new ForgeConfigSpec.Builder()
part.buildConfig(spellBuilder) // スペルごとに個別ForgeConfigSpec!
part.CONFIG = spellBuilder.build()
ModLoadingContext.get().getActiveContainer().addConfig(new ANModConfig(..., part.CONFIG))
```

- **独自**: 各スペルが個別の `ForgeConfigSpec` を動的生成
- **イベントキュー**: `EventQueue` (ITimedEvent) で遅延処理

## 主要クラス階層

```
AbstractSpellPart (全Glyph/Spell基底)
  ├─ AbstractCastMethod (形状: Touch/Projectile/AoE/Beam)
  ├─ AbstractEffect (効果: Damage/Heal/Harvest/Summon)
  └─ AbstractAugment (増幅: Amplify/Extend/Duration)

SpellResolver (スペル実行)
  └─ SpellContext (実行コンテキスト)
  └─ SpellData (エンコード形式)

ArsBaseBlockEntity (全BE基底)
  ├─ ArcaneRelayBE / ArcanePedestalBE
  ├─ EnchantingAppBE / ImbuementBlockBE
  └─ RitualBE

EventQueue (遅延処理)
  └─ ITimedEvent (DelayedSpellEvent/BounceTimedEvent/FlyItemEvent)
```

## 主要ワークフロー

1. **スペル発動**: Glyph組み合わせ → `SpellData` (int→Glyphエンコード) → `SpellResolver.resolve()` → 各Glyph.`onEffect()` 連鎖実行
2. **Source収集**: SourceJarBE → 隣接SourceJar → `SourceCapability` → 消費先
3. **儀式**: 構造+アイテム配置 → `RitualRegistry`からRitual取得 → 発動
4. **イベントキュー**: `ITimedEvent.tick()` → `EventQueue.tick()` → 期限切れ削除 → `DelayedSpellEvent` 実行

## BE設計の特徴

- **3分類**: 儀式BE (構造検証/進行管理)、機能BE(Enchant/Imbuement)、マナBE(Source収集/中継)
- **基底**: `ArsBaseBlockEntity` が基本機能、固有処理は各サブクラス
- **レシピレジストリ**: 独立ConcurrentHashMapで高速アクセス
- **個別Config**: スペルごとのバランス調整が可能

## Addon開発

- `AbstractSpellPart` 継承で新規Glyph追加
- `ap.glyphs` JSONでGlyph登録
- `Perk` 継承で新規Perk追加
- `Ritual` 継承で新規儀式追加
- `ITimedEvent` でカスタム遅延イベント追加
- スペル個別Configは `buildConfig()` オーバーライドで定義
- Patchouliヘルプページをデータパックで追加

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| SpellData | NBT | `DataComponentType<SpellData>` (persistent + networkSynchronized) |
| Source Capability | `LazyOptional<SourceCapability>` | `@Nullable SourceCapability` 直接取得 |
| ネットワーク | `SimpleChannel` | `CustomPacketPayload` + `PayloadRegistrar` |
| リソース | `new ResourceLocation(...)` | `ResourceLocation.fromNamespaceAndPath(...)` |
