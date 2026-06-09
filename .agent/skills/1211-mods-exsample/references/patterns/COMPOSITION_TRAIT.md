# コンポジション/Trait — 非自明な設計パターン

## 概要

継承ではなくコンポジションでBlockEntityやマシンの振る舞いを組み立てる。Behaviour/Trait/Capability Resolverによる関心事の分離。

## パターン一覧

### 1. BlockEntityBehaviour コンポジション (Create)

- `SmartBlockEntity` が `BlockEntityBehaviour` のリストを保持
- 振る舞いは `BehaviourType<T>` で型安全に識別
- 全BEで共通の横断的関心事（インベントリ/流体/スクロール値/フィルター）を個別Behaviourに分割
- `lazyTick()` で一部BEだけが重い処理を実行可能
- 参照: Create `SmartBlockEntity.java`, `BlockEntityBehaviour.java`, `BehaviourType.java`

### 2. MachineTrait コンポジション (GregTech)

- マシンを継承階層ではなくTraitの組み合わせで構築
- `RecipeLogic`, `NotifiableEnergyContainer`, `FluidTankProxyTrait` などを `MachineTraitHolder` で管理
- Trait間は共有ライフサイクル（onLoad/onUnload/onNeighborUpdate）
- 参照: GregTech `MachineTrait.java`, `MachineTraitHolder.java`, `trait/` 配下全ファイル

### 3. Capability Resolver パターン (Mekanism)

- `getCapability()` の巨大if-elseを排除
- `ICapabilityResolver` を `CapabilityCache` に登録。方向/条件/キャッシュ対応
- `BasicCapabilityResolver` (条件なし) / `BasicSidedCapabilityResolver` (方向別) の2種
- 参照: Mekanism `CapabilityCache.java`, `ICapabilityResolver.java`, `BasicCapabilityResolver.java`

### 4. Capability Proxy パターン (Mekanism)

- CapabilityハンドラをProxyでラップしてセキュリティ/設定チェックを注入
- `ProxyFluidHandler` / `ProxyChemicalHandler` / `ProxyStrictEnergyHandler`
- 実際のハンドラにクロスカッティング関心事（セキュリティ/入出力制限）を混入しない
- 参照: Mekanism `proxy/` 配下

### 5. CapabilityHolder + RelativeSide (Mekanism)

- タンク/スロットを相対方向（FRONT/BACK/LEFT/RIGHT/TOP/BOTTOM）で登録
- ブロック回転時にマッピングを再計算不要
- `EnumMap<RelativeSide, List<TANK>>` で効率的に管理
- 参照: Mekanism `BasicHolder.java`, `RelativeSide.java`

### 6. DynamicHandler ラムダ駆動 (Mekanism)

- タンク構成を継承ではなくFunctionラムダで注入
- `DynamicHandler<TANK>` が `Function<Direction, List<TANK>>` を受け取る
- 異なるタンク構成でもサブクラス不要
- 参照: Mekanism `DynamicHandler.java`

## BlockEntity設計の横断的パターン

### A. BE登録パターン

```java
// 1. DeferredRegister (Forge標準)
public static final DeferredRegister<BlockEntityType<?>> BE_REG =
    DeferredRegister.create(ForgeRegistries.BLOCK_ENTITY_TYPES, MODID);
public static final BlockEntityType<MyBE> MY_BE = BE_REG.register("my_be",
    () -> BlockEntityType.Builder.of(MyBE::new, MyBlock.MY_BLOCK).build(null));

// 2. 型安全ラッパー (Mekanism) → BlockEntityTypeRegistryObject<T>
// 3. Registrateビルダー (Create) → CreateBlockEntityBuilder
// 4. 抽象bind関数 (Botania) → ローダーが実装を注入
```

### B. BEライフサイクルフック

```java
public class MyBE extends BlockEntity {
    // Forge 1.20.1 の呼ばれる順序:
    // onLoad() → clearRemoved() → tick() → setRemoved() → onChunkUnloaded()
    
    public void onLoad() { /* ワールド追加時 (サーバー/クライアント両方) */ }
    public void clearRemoved() { /* 再追加 */ }
    public void setRemoved() { /* 削除時 */ }
    public void onChunkUnloaded() { /* チャンクアンロード時 (setRemovedより先) */ }

    // ライフサイクルフック実装パターン:
    // Create SmartBlockEntity → Behaviourのtick/lazyTickをonLoad時に追加
    // Mekanism → CapabilityCacheをonLoad時に構築、setRemovedで無効化
    // GT MachineTrait → MachineTraitHolderが全Traitのライフサイクルを一括管理
}
```

### C. BEティック戦略

```java
// 1. ServerTicker + ClientTicker 分離 (Forge 1.20.1+)
public class MyBE {
    public static void serverTick(Level level, BlockPos pos, BlockState state, MyBE be) { }
    public static void clientTick(Level level, BlockPos pos, BlockState state, MyBE be) { }
}

// 2. 遅延ティック (Create)
// Behaviourが lazyTick() を実装 → N tickごとにのみ実行
// 重い処理を全BEではなく一部BEだけが実行

// 3. Tick最適化戦略
// - 全BEが毎Tick処理しない: 変化時のみマーク
// - Create: networkDirtyフラグ → 接続変更時のみ再計算
// - Mekanism: CachedRecipe保持 → 入力変化時のみ再計算
// - AE2 Grid: O(ネットワーク数)ティック

// 4. scheduleTick による遅延実行 (Botania機能花)
// Block自身のtick()で scheduleTick() を再予約 → BlockEntity不要
```

### D. BE保存/読込パターン

```java
// 1. NBTベース (Forge 1.20.1)
@Override public void saveAdditional(CompoundTag tag) {
    super.saveAdditional(tag);
    tag.putInt("energy", energy);
}
@Override public void load(CompoundTag tag) {
    super.load(tag);
    energy = tag.getInt("energy");
}
// 2. クライアント同期: getUpdateTag() + handleUpdateTag()
// 3. カスタムパケット: SimpleChannel / Payload (1.21)
// 4. Data Component (1.21): データ保存をComponent化
```

### E. BEネットワーク参加パターン

```java
// 1. AE2 GridNode: ノードとしてネットワーク参加
// 2. Mekanism DynamicNetwork成員: Transmitterとして登録
// 3. Create Contraption内BE: 可動構造内で機能維持
// 4. Botania ManaNetwork: インターフェースで自律参加
```

### F. 設計判断

| 観点 | シンプルBE | Behaviour/Trait型 | ネットワーク型 |
|------|-----------|------------------|---------------|
| BE階層数 | 1〜2 | 1(Behaviour追加) | 多層 |
| ティック戦略 | 毎Tick | lazyTickで間引き | イベント駆動 |
| 保存方式 | saveAdditional | Traitごとのserialize | Data Component |
| 拡張性 | 継承必要 | Behaviour追加のみ | Capability追加 |
