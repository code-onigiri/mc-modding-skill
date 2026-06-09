# Goety 2 — Mod実例

> ソース: `mods-references/Goety-2/` | ライセンス: LGPL v3

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | 儀式BE/機能BE、Capability経由エネルギー管理 |
| [エネルギーシステム](../patterns/POWER_SYSTEMS.md) | Soulエネルギー4種マルチCapability (Soul/DarkMagic/NecroEnergy/WindEnergy) |
| [AI/エンティティ](../patterns/AI_ENTITY.md) | SummonEntity, Soul Energy維持型召喚システム |
| [スペル/エフェクト](../patterns/SPELL_EFFECT.md) | 儀式ベーススペル発動、構造+レシピ |

## 登録構造

```
GoetyBlocks (DeferredRegister<Block>)
GoetyItems (DeferredRegister<Item>)
GoetyEntityTypes (DeferredRegister<EntityType<?>>)
GoetyTileEntityTypes (DeferredRegister<BlockEntityType<?>>)
```

- 標準Forge `DeferredRegister` 使用
- Capability: 4種のエネルギーCapabilityを登録

## 主要クラス階層

```
SummonEntity (召喚Entity基底、Soul Energy消費/維持)
  ├─ (具体的な召喚Entity多数)

Capability (4種独立)
  ├─ SoulEnergy / DarkMagic / NecroEnergy / WindEnergy
  └─ 各ICapabilityProvider で提供

Ritual (儀式: 構造+レシピ)
  └─ RitualRecipe (アイテム/時間/結果)
```

## 主要ワークフロー

1. **召喚**: プレイヤーがSoul Energy消費 → `SummonEntity` 召喚 → 時間経過で自動Soul Energy消費 → 不足時消滅
2. **儀式**: ブロック構造設置 → アイテム投入 → `RitualRecipe` マッチ → `Ritual` 発動 → 結果生成
3. **エネルギー**: 4種独立Capability、`ICapabilityProvider` でブロック/Entityに付与

## BE設計の特徴

- **儀式BE**: マルチブロック構造+レシピ進行管理
- **Capability経由**: Energy保持はBEのCapabilityとして提供
- **召喚Entity**: Soul Energy消費型、プレイヤーから遠いと自動解除

## Addon開発

- `SummonEntity` 継承でカスタム召喚
- Capability実装でエネルギー型に参加
- `RitualRecipe` JSONで新儀式追加
