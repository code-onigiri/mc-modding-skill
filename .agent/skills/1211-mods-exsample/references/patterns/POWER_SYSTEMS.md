# エネルギーシステム — 設計パターン比較

> 対象: GregTech EU, Botania Mana, Ars Nouveau Source, Goety Soul, Mekanism Chemical, FE互換
> Forge 1.20.1

## 概要

エネルギー/リソース系のシステム設計はMod開発の根幹。ここでは5+のModが採用する異なるアプローチを比較し、用途に応じた設計判断の材料を提供する。

---

## 1. GregTech EU — 実数型電力 + Capability分離

**参照**: `mods-references/GregTech-Modern/`

### 1.1 FloatingLong: longベースの精密演算型

GregTechの電力は `FloatingLong` というlongベースの固定小数点数値型で表現される。

```
FloatingLong (long value + long decimals)
├── DEFAULT_AMOUNT = 1 (1EUに相当)
├── ZERO, ONE, MAX_VALUE
├── add/sub/mul/div — オーバーフロー検知付き
└── serializeNBT / deserializeNBT
```

**設計意図**:
- `float/double` の精度問題を回避
- `int` では不足する可能性（GregTechは巨大数値を扱う）
- `long` 固定小数点数として加減乗除の演算を型安全に提供
- NBTシリアライズ対応でCapability経由の保存/読込が可能

### 1.2 IEnergyContainer: 1Block・1タンクの単位電力保持

```java
public interface IEnergyContainer {
    long acceptEnergy(long amount);     // 受け入れ、実際の受入量を返す
    long extractEnergy(long amount);    // 取り出し
    long getEnergyStored();
    long getEnergyCapacity();
    boolean inputsEnergy(Direction side);
    boolean outputsEnergy(Direction side);
}
```

`IEnergyContainer` は1機械の内部バッファを表現。これをCapabilityとして公開し、ケーブルや隣接機械がアクセスする。

### 1.3 EnergyNet + パイプネットワーク

パイプ/ケーブルは独立した `PipeNet` グラフで管理。`PipeNetWalker` による経路探索で接続/切断を検出する。

**Forge 1.20.1実装**:
```java
// LazyOptional + Capability<T> token
public static final Capability<IEnergyContainer> CAPABILITY_ENERGY_CONTAINER =
    CapabilityManager.get(new CapabilityToken<>(){});

// TileEntityでの提供
public <T> LazyOptional<T> getCapability(Capability<T> cap, Direction side) {
    if (cap == CAPABILITY_ENERGY_CONTAINER)
        return GTCapability.CAPABILITY_ENERGY_CONTAINER.orEmpty(cap,
            LazyOptional.of(() -> energyContainer));
    return super.getCapability(cap, side);
}
```

---

## 2. Botania Mana — インターフェース駆動・ネットワーク型魔法エネルギー

**参照**: `mods-references/Botania/`

### 2.1 ManaReceiver インターフェース

BotaniaはCapabilityではなく**独自インターフェース**でエネルギー送受信を定義する。

```java
public interface ManaReceiver {
    Level getManaReceiverLevel();
    BlockPos getManaReceiverPos();
    int getCurrentMana();
    boolean isFull();
    void receiveMana(int mana);
    boolean canReceiveManaFromBursts();
}
```

**設計ポイント**: Capabilityに依存しないことでマルチローダー対応とAdoonの容易性を両立。Adoonは `implements ManaReceiver` するだけでマナネットワークに参加できる。

### 2.2 Y座標連動マナ送信

Botaniaのマナ送信は**Y座標の差に応じて減衰**するユニークな設計:

```
送信量 = burst.mana * (1 - (dy / ManaBurst.MAX_ALTITUDE_DELTA))
```

これにより「高所から低所へのマナ送信は効率が良い」というゲームデザインを実現。

### 2.3 ManaNetwork — 花のグローバル管理

```java
// ManaNetwork.instance() でアクセスするシングルトン
public interface ManaNetwork {
    void add(ManaReceiver receiver);
    void remove(ManaReceiver receiver);
    List<ManaReceiver> getAll(Class<? extends ManaReceiver> clazz, Level level);
}
```

花の種類ごとにサブタイプでフィルタリング可能。パフォーマンスのために適宜リフレッシュ。

### 2.4 Spark / ManaPool — トランスポート＋ストレージ

- **ManaPool**: マナを蓄えるブロック。ManaReceiverとして機能し、隣接Sparkにマナを供給。
- **Spark**: エンティティベースのマナ輸送ユニット。ManaPoolから花へ/花からManaPoolへマナを運ぶ。Spark間のチェーンも可能。
- **ManaBurst**: マナの飛翔体。パーティクル表示とともにY減衰計算を行う。

---

## 3. Ars Nouveau Source — 局所型魔法エネルギー

**参照**: `mods-references/Ars-Nouveau/`

### 3.1 SourceCapability — ブロック単位の局所管理

Ars NouveauのSourceエネルギーは**ネットワークを持たない**。各ブロックが独立してSourceを保持し、隣接ブロックとの直接授受のみを行う。

```java
// 各BlockEntityが持つSourceタンク
public interface ISourceCapability {
    int getSource();
    int getMaxSource();
    int transferSource(int amount, Direction side);  // 隣接への転送
    boolean canReceiveSource(Direction side);
    boolean canProvideSource(Direction side);
}
```

**設計ポイント**:
- ネットワーク管理不要 → 実装がシンプル、パフォーマンスオーバーヘッド低
- 大規模なSource輸送が必要な場合はFamiliarやRitualで行う
- ManaのようなY減衰やManaBurstのような複雑な輸送アニメーションは持たない

### 3.2 SourceJar — リージョナルストレージ

SourceJar (Sourcestoneで作られる瓶) は同じチャンク内のSourceを使用する装置に自動供給する。範囲限定で「簡易ネットワーク」を構成する。

---

## 4. Goety Soul — マルチCapability多層エネルギー管理

**参照**: `mods-references/Goety-2/`

### 4.1 4種のSoulエネルギー

GoetyのSoulシステムは4種の異なるCapabilityで構成される:

1. **SoulEnergy** — 基本のソウルエネルギー
2. **DarkMagic** — 闇魔力
3. **NecroEnergy** — 死霊エネルギー
4. **WindEnergy** — 風エネルギー

各Capabilityは独立したインターフェースを持ち、BlockEntityごとに必要なものだけ実装する。

### 4.2 デザインパターン

```java
// マルチCapabilityの同時提供
public <T> LazyOptional<T> getCapability(Capability<T> cap, Direction side) {
    if (cap == ModCaps.SOUL_ENERGY)
        return LazyOptional.of(() -> soulStorage);
    if (cap == ModCaps.DARK_MAGIC)
        return LazyOptional.of(() -> darkMagicStore);
    return super.getCapability(cap, side);
}
```

**設計ポイント**: 1つのMod内で複数のエネルギー型をCapabilityで分離するパターン。Mekanism Chemicalと類似するが、目的用途ごとに明確に型を分けている点が特徴。

---

## 5. Mekanism Chemical — 型階層 + ネットワーク管理

**参照**: `mods-references/Mekanism/`

### 5.1 ChemicalType 階層

Mekanismのエネルギー/物質系は **ChemicalType** で統一的に抽象化されている:

```
Chemical<STACK extends ChemicalStack<?>>
├── Gas           (ガス: 酸素、水素...)
├── InfuseType    (注入型: エメラルド粉、金粉...)
├── Pigment       (塗料: 色付き塗料)
└── Slurry        (泥漿: 鉱石洗浄後)
```

すべて `ChemicalStack` / `ChemicalTank` / `ChemicalHandler` の派生で統一されたAPIを持つ。

### 5.2 ChemicalStack — スタック・コンテナ系

```java
// 全Chemical種が共通のインターフェース
public interface ChemicalStack<C extends Chemical<C>> {
    C getChemical();
    long getAmount();
    boolean isEmpty();
    ChemicalStack<C> copyWithAmount(long amount);
    // ...
}
```

### 5.3 DynamicNetwork + パイプネットワーク

各Chemical種ごとに独立したDynamicNetworkが存在:
- **GasNetwork** — ガスパイプ
- **InfusionNetwork** — 注入パイプ  
- **PigmentNetwork** — 塗料パイプ
- **SlurryNetwork** — 泥漿パイプ

全て `DynamicBufferedNetwork` の派生で、`TransmitterNetworkRegistry` が一元管理する。

### 5.4 FE互換: IEnergyCompat

Mekanismは独自の化学エネルギーに加え、**Forge Energy (FE) との双方向互換**を `IEnergyCompat` で提供する。DynamicNetworkレベルでFE変換レートを設定可能。

---

## 6. 設計判断の比較

| 観点 | GregTech EU | Botania Mana | Ars Source | Goety Soul | Mekanism |
|------|-------------|--------------|------------|-------------|----------|
| 値型 | FloatingLong(long) | int | int | 型固有 | long/ChemicalStack |
| ネットワーク | PipeNet グラフ | ManaNetwork グローバル | 局所的(隣接のみ) | 局所的 | DynamicNetwork CRTP |
| アクセス制御 | Capability(LazyOptional) | Interface直接 | Capability | Capability複数 | Proxy/Resolver/Holder |
| 互換性 | FE変換レート | 独自閉鎖系 | 独自閉鎖系 | 独自閉鎖系 | IEnergyCompat |
| アドオン容易性 | Capability実装 | Interface実装 | Capability実装 | Capability実装 | Capability + API継承 |

## BlockEntityにおけるエネルギー実装パターン

### A. エネルギー保持BEの基本構造

```java
public class EnergyBE extends BlockEntity {
    protected int energy = 0;
    protected int capacity = 10000;

    // セーブ/ロード
    @Override public void saveAdditional(CompoundTag tag) {
        super.saveAdditional(tag);
        tag.putInt("energy", energy);
    }
    @Override public void load(CompoundTag tag) {
        super.load(tag);
        energy = tag.getInt("energy");
    }

    // クライアント同期 (ContainerData: 16bit制約に対応)
    // 低16bit + 高16bit に分割して送信
    public int getEnergyForSync() { return energy; }
    public void setEnergyFromSync(int e) { energy = e; }
}
```

### B. Capability提供パターン

```java
// 1. LazyOptional (Forge 1.20.1)
private final LazyOptional<IEnergyStorage> energyHandler =
    LazyOptional.of(() -> new EnergyStorage(capacity));

@Override
public <T> LazyOptional<T> getCapability(Capability<T> cap, Direction side) {
    if (cap == Capabilities.ENERGY) return energyHandler.cast();
    return super.getCapability(cap, side);
}

// 2. Proxyパターン (Mekanism): CapabilityをProxyでラップ→セキュリティ注入
// 3. CapabilityHolder+RelativeSide (Mekanism): 方向別のタンク/スロット管理
// 4. DynamicHandler (Mekanism): ラムダでタンク構成を注入
```

### C. 同期戦略

| 方法 | 適用 | 例 |
|------|------|-----|
| ContainerData (16bit×2) | Menu/Container連携 | 全Mod |
| getUpdateTag | ブロック更新時同期 | Farmer's Delight |
| SyncData(LDLib) | Widget自動双方向 | GregTech |
| カスタムパケット | 高頻度更新 | Mekanism |
