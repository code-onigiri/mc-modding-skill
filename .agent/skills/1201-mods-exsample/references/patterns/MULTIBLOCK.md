# マルチブロック — 設計パターン比較

> 対象: GregTech MetaMachine+Pattern, Multiblocked2 JSON定義, Mekanism 4層抽象, Create Contraption
> Forge 1.20.1

## 概要

マルチブロック構造の実装には「フレームワークで宣言的に定義する」「3Dパターンマッチングで動的に検出する」「全ブロックを1つの構造として移動可能にする」などのアプローチがある。目的と複雑度に応じて選択する。

---

## 1. GregTech MetaMachine — Trait分離 + BlockPattern

**参照**: `mods-references/GregTech-Modern/`

### 1.1 MetaMachine 抽象層

GregTechの機械は全て `MetaMachine` を継承する。レシピ、テクスチャ、エネルギーなどの機能を **Trait** として分離する設計が特徴。

```
MetaMachine
├── RecipeMachine           // レシピ処理機能 + Trait
│   ├── ElectricMachine     // 電力Trait追加
│   ├── SteamMachine        // 蒸気Trait追加
│   └── MultiblockMachine   // マルチブロックの入口
└── WorkableMachine         // レシピなし機械(コンベア等)
```

### 1.2 Trait 分離パターン

```java
// 機能単位のTrait
public interface IMachineTrait {
    void tick();                     // 毎Tick処理
    void serialize(NBTCompound nbt); // 保存
    void deserialize(NBTCompound nbt); // 読込
}

// Traitの例
EnergyTrait            — 電力の入出力管理
SteamTrait             — 蒸気の入出力管理
RecipeLogicTrait       — レシピ進行管理
MufflerTrait           — 排気音・排気パーティクル
MaintenanceTrait       — マルチブロックのメンテナンス
```

### 1.3 BlockPattern — 3Dパターンマッチング

```java
BlockPattern pattern = BlockPattern.start()
    .aisle("XXX", "XXX", "XXX")        // 3x3 の層を3層
    .aisle("XXX", "X#X", "XXX")
    .aisle("XXX", "XMX", "XXX")
    .where('X', blockPredicate("casings"))  // 外枠は特定Casing
    .where('#', any())                        // 内部は任意(空気)
    .where('M', blockPredicate("controller")) // コントローラー位置
    .build();
```

**パターンマッチングの流れ**:
1. コントローラーブロックが `checkPattern()` で周囲を走査
2. 各層のパターンを文字列マトリクスで定義
3. `BlockPattern` が3D空間の構造を検証
4. マッチ成功 → `MultiblockData` を初期化
5. マッチ失敗 → 構造が不完全であることをGUIで表示

### 1.4 マルチブロックのベンチ階層

```
MultiblockMachine
├── ElectricMultiblockMachine  // 電力版
├── SteamMultiblockMachine     // 蒸気版
└── MultiblockTieredMachine    // ベンチ階層(IV,LuV,ZPM...)
```

---

## 2. Multiblocked2 — JSON定義 + Traitシステム

**参照**: `mods-references/Multiblocked2/`

### 2.1 宣言的JSON定義

Multiblocked2はマルチブロック構造を**JSONで宣言的**に定義できるフレームワーク。

```json
{
  "name": "example_furnace",
  "structure": {
    "aisles": [
      ["AAA", "ABA", "AAA"]
    ],
    "keys": {
      "A": {"block": "minecraft:stone_bricks"},
      "B": {"block": "minecraft:furnace"}
    }
  },
  "recipe_type": "FURNACE",
  "traits": ["energy_in", "item_in", "item_out"]
}
```

### 2.2 Traitシステム

Multiblocked2ではTraitが「マルチブロックに何ができるか」を定義する:

- `energy_in` / `energy_out` — エネルギー入出力
- `item_in` / `item_out` — アイテム入出力
- `fluid_in` / `fluid_out` — 流体入出力
- `recipe_type` — レシピタイプ (複数可能)

**JSON定義はコードにコンパイルされ、ランタイムでロードされる。**

### 2.3 適した用途

- Mod間で共通のマルチブロックフォーマットを使いたい
- JSONだけでマルチブロックを定義したい
- 複数のModが同じマルチブロックシステムを共有する

---

## 3. Mekanism — 4層抽象マルチブロック

**参照**: `mods-references/Mekanism/`

### 3.1 アーキテクチャ

```
BlockEntity ──► IMultiblock<T> ──► MultiblockManager<T> ──► MekanismSavedData
                      │                      │
                 MultiblockData<T>    ◄── MultiblockCache<T>
                      │
              FormationProtocol<T>
                      │
                Structure (voxel-based)
```

### 3.2 4層の責務

| 層 | クラス | 責務 |
|----|--------|------|
| Manager | `MultiblockManager<T>` | グローバルシングルトンレジストリ。種類ごとに1つ。 |
| Data | `MultiblockData<T>` | マルチブロックの実データ(タンク内容、進行度など) |
| Cache | `MultiblockCache<T>` | フォーミング間のデータ一時保持。構造解体時にDataを退避→再形成時に復元 |
| Protocol | `FormationProtocol<T>` | 構造検証ロジック + フォーミング手順 |

### 3.3 具象例: Dynamic Tank

```java
public static final MultiblockManager<TankMultiblockData> tankManager
    = new MultiblockManager<>("dynamicTank", TankCache::new, TankValidator::new);
```

**フォーミングフロー**:
1. コントローラーBlockEntityが `FormationProtocol` で構造をスキャン
2. 構造が有効 → `MultiblockManager` に登録
3. 前回のCacheがあればDataにリストア
4. 以降は `MultiblockData` がタンク内容/進行度を保持
5. 構造破壊 → DataをCacheに退避してManagerから削除

### 3.4 適した用途

- 巨大なマルチブロック構造（サイロ、ボイラー、SPSなど）
- 解体後もデータを保持したい（キャッシュパターン）
- Tier（Basic/Advanced/Elite）ごとに異なる容量

---

## 4. Create Contraption — 可動マルチブロック

**参照**: `mods-references/Create/`

### 4.1 Contraption: ブロック構造のエンティティ化

CreateのContraptionは**複数ブロックを1つの移動可能なEntity**に変換する。

```java
// Contraption=移動可能なブロック構造
public abstract class Contraption {
    protected Map<BlockPos, BlockState> blocks;  // 構造を構成するブロック一覧
    protected List<BlockEntity> customBEs;       // 特殊BlockEntity
    protected Entity entity;                     // 対応Entity(ベアリング/ピストン/列車)
}
```

**処理フロー**:
1. ベアリング/ピストン/列車が周囲のブロックをスキャン
2. 構造を `Contraption` としてパッケージング
3. ブロックをエンティティの一部として移動
4. 各ブロックは特殊な `ContraptionBlockEntity` として機能を維持
5. 構造解体時はブロックをワールドに戻す

### 4.2 Contraptionの種類

| 種類 | エンティティ | 用途 |
|------|-------------|------|
| `BearingContraption` | Bearingブロック | 回転プラットフォーム |
| `PistonContraption` | MechanicalPiston | 伸縮アーム |
| `MinecartContraption` | 専用Minecart |  Minecartプラットフォーム |
| `CarriageContraption` | Carriage | 列車(1.21.1ではTrain) |

### 4.3 適した用途

- 「構造物そのものが動く」ギミックが必要な場合
- 他Modとの差別化要素として
- Contraption内でのBlockEntity機能維持が前提

---

## 5. 設計判断の比較

| 観点 | GregTech | Multiblocked2 | Mekanism | Create |
|------|----------|---------------|----------|--------|
| 定義方法 | Javaコード + Pattern | JSON宣言的 | Javaコード | Javaコード |
 | 抽象度 | トランジション(Trait)分離 | JSON+Trait | 4層Manager→Data→Cache→Protocol | ブロック構造→エンティティ |
| アドオン拡張 | MetaMachine継承 | JSON追加のみ | API継承 | Create API継承 |
| 可動性 | 固定 | 固定 | 固定 | **可動** |
| 複雑度 | 高 | 低(JSON) | 高 | 高中 |
| データ永続化 | TraitのNBT | Trait経由 | Cacheパターン | 解体時ブロック復元 |

## BlockEntityから見たマルチブロック設計

### A. マルチブロック参加BEの種類

```
マルチブロックBE
├── コントローラーBE: マルチブロックの核。パターンチェック・データ保持
├── 構成部品BE: 各構成ブロックのBE（蒸気バルブ・アイテム入力など）
└── 単なる装飾BE: BlockStateのみ（BE不要でパフォーマンス向上）
```

### B. コントローラーBE実装パターン

```java
// パターン1: 構造検証型 (GregTech)
// BlockPatternで構造をチェック → 検証成功でマルチブロック起動
public class ControllerBE extends MultiblockMachine {
    public void checkPattern() {
        BlockPattern pattern = buildPattern();
        if (pattern.check(getLevel(), getBlockPos())) {
            setFormed(true);
            initializeData();
        }
    }
}

// パターン2: 計算機+クラスタ型 (AE2)
// MBCalculatorが再帰スキャン → Cluster生成
public class ControllerBE implements IAEMultiBlock {
    protected final MBCalculator calc = new CraftingCPUCalculator(this);
    public void updateMultiBlock() { calc.calculate(); }
}

// パターン3: Manager+Cache+Data+Protocol (Mekanism)
// 4層分離で形成/解体/データ永続を管理
```

### C. 構成部品BEの登録パターン

```java
// 複数のBlockEntityTypeを1マルチブロック用に登録
// コントローラーBE + バルブBE + 配管BE など
// 各BEはマルチブロック状態の共有にIMultiBlockPart等を利用
```

### D. 設計判断

| 観点 | BlockPattern(機械的) | Calculator+Cluster | Manager+Cache+Protocol |
|------|---------------------|-------------------|----------------------|
| BE種別数 | 2〜3 (制御+入出力) | 1〜2 | 2〜3 |
| 形成検証 | 文字列マトリクス | 再帰スキャン | 構造検証 |
| 解体時処理 | Trait破棄 | Cluster解散 | Cache退避 |
| 大規模向け | ○ | ○ | ◎ (Cache復元) |
