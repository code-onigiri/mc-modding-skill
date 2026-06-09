# GUI/UIフレームワーク — 設計パターン比較

> 対象: LDLib ModularUI, ModernUI, Forge Container/Menu
> Forge 1.20.1

## 概要

MinecraftのGUI実装には「バニラContainer/Menuを拡張する方法」「LDLibのウィジェットツリーを使う方法」「ModernUIのスレッド分離を使う方法」の3つの大きなアプローチがある。それぞれの特性を理解して使い分ける。

---

## 1. LDLib ModularUI — Widgetツリー + SyncData

**参照**: `mods-references/GregTech-Modern/`, `mods-references/LDLib-Architectury/`

### 1.1 Widget ツリー構造

LDLibのModularUIは**Widgetの親子構造**でGUIを構築する。全Widgetは共通基底 `Widget` を持ち、ツリー構造でレイアウト/描画/イベントを伝搬する。

```java
// ModularUIの構築例
ModularUI ui = new ModularUI(context, mainWidget)
    .widget(new SlotWidget(slot, x, y))      // 子Widgetを追加
    .widget(new TankWidget(tank, x, y, w, h))
    .widget(new ButtonWidget(x, y, w, h, texture, onClick));
```

**主なWidget一覧** (40+種類):
- `SlotWidget` / `TankWidget` / `FluidWidget` — リソース表示
- `ButtonWidget` / `ToggleButton` / `SwitchWidget` — 操作
- `ProgressWidget` / `ArrowWidget` / `EnergyWidget` — 状態表示
- `LabelWidget` / `ImageWidget` — ラベル・装飾
- `DraggableScrollableWidget` — スクロール対応コンテナ
- `SceneWidget` — 3Dシーン埋め込み

### 1.2 SyncData — 自動双方向同期

```java
// SyncData でサーバー・クライアント間の値を自動同期
SyncData<Integer> energySync = SyncData.create(energy::get, energy::set);
ui.syncData(energySync);
```

**SyncDataの特性**:
- WidgetがSyncDataを保持すると、値変更時に自動でパケット送信
- サーバー→クライアント: 定期同期 or 変更時即時同期
- クライアント→サーバー: ボタン押下などの操作時に送信
- `NetworkData` によるタイプセーフなパケットシリアライズ統合

### 1.3 レイアウト自動計算

親Widgetが子Widgetの位置/サイズを自動配置する。GregTechは `IGuiTexture` 階層 (15+実装) でテクスチャの部分参照を抽象化している。

### 1.4 適した用途

- 機械のGUI（スロット・タンク・エネルギー・進行度が多い）
- カスタムWidgetが必要な複雑なUI
- サーバー・クライアント間の状態同期が多い画面

---

## 2. ModernUI — UIスレッド分離 + 高パフォーマンス描画

**参照**: `mods-references/ModernUI/`

### 2.1 専用UIスレッド

ModernUIの最大の特徴は**バニラのレンダリングスレッドとは別の専用UIスレッド**を持つこと。

```
[メインスレッド] ── [UIスレッド] ── [Granite GPU レンダリング]
      │                    │
  ワールド更新          UI描画
  エンティティ          Widget処理
  Tick処理              レイアウト計算
```

**メリット**: ワールドの重い処理に影響されずにUIの応答性を維持。
**デメリット**: スレッド間のデータ同期にメッセージパイプが必要。

### 2.2 メッセージパイプ

```java
// UIスレッド → メインスレッドの非同期メッセージ
public interface IRenderTask {
    void execute(IGui gui);
}

// メインスレッド → UIスレッドの更新通知
public interface IMainThreadUpdate {
    void update();
}
```

**設計ポイント**: UIスレッドでワールド状態を直接読まない。必要なデータはスナップショットかメッセージで渡す。

### 2.3 GuiParser — XMLレイアウト

ModernUIはXMLベースのレイアウト定義をサポート:

```xml
<gui>
    <panel w="100%" h="100%" style="background: #333">
        <button x="10" y="10" w="80" h="20" label="実行"/>
        <text x="10" y="40" w="200" h="20" text="結果: ${result}"/>
    </panel>
</gui>
```

### 2.4 適した用途

- ワールドのパフォーマンスに影響されないUIが欲しい場合
- 多数の装飾的なUI要素を持つ画面
- スレッド分離の明確な設計が必要なケース

---

## 3. Forge Container/Menu — バニラ拡張パターン

**参照**: `1201-forge-modding/references/BLOCKS_AND_ITEMS.md`

### 3.1 標準コンテナの構造

```java
public class MyMenu extends AbstractContainerMenu {
    // 16bit slot制約に注意
    private static final int SLOT_ENERGY = 0;  // low 16bit
    private static final int SLOT_ENERGY_HI = 1; // high 16bit

    @Override
    public ItemStack quickMoveStack(Player player, int index) { /*...*/ }
}
```

### 3.2 16bit制約とその回避

`ContainerData` の各スロットは**16bit (-32768〜32767)** が上限。エネルギー量（int 32bit）を送る場合は2スロットに分割する:

```java
// energy を高低2スロットに分割
containerData.set(SLOT_ENERGY, energy & 0xFFFF);         // low 16bit
containerData.set(SLOT_ENERGY_HI, (energy >> 16) & 0xFFFF); // high 16bit

// 読み出し側で結合
int energy = containerData.get(SLOT_ENERGY)
    | (containerData.get(SLOT_ENERGY_HI) << 16);
```

### 3.3 適した用途

- シンプルなインベントリ/クラフトGUI
- 同期が少ない画面
- 他Modとの互換性を重視する場合

---

## 4. 設計判断の比較

| 観点 | LDLib ModularUI | ModernUI | バニラContainer |
|------|-----------------|----------|----------------|
| 複雑度 | 中（Widgetツリー理解が必要） | 高（スレッド分離） | 低 |
| パフォーマンス | 中 | 高（別スレッド） | 低〜中 |
| 同期仕組み | SyncData自動同期 | メッセージパイプ | ContainerData(16bit制約) |
| カスタムWidget | 容易（40+既存Widget） | 中（XML+コード） | 難しい |
| 3D/Scene埋め込み | SceneWidget対応 | 非対応 | 非対応 |
| アドオン互換性 | LDLib依存Mod間で共有可 | ModernUI依存Mod間で共有可 | 全Mod互換 |

## BlockEntity↔UI連携パターン

### A. BE → Menu → Screen 3層データフロー

```
BlockEntity ──(ContainerData)──► Menu ──(ネット同期)──► Screen(クライアント)
    │                                    │
 saveAdditional/load               ContainerDataの16bit値
 ContainerData提供                 @Override containerDataChanged()
```

### B. ContainerData 16bit制約の実装パターン

```java
public class MyMenu extends AbstractContainerMenu {
    // int(32bit)を高低2スロットで送信
    public int getEnergy() {
        int low = slots.get(SLOT_ENERGY).getItem().getCount(); // 実運用はContainerData経由
        int high = slots.get(SLOT_ENERGY_HI).getItem().getCount();
        return (high << 16) | (low & 0xFFFF);
    }
}

// 実際はContainerDataインターフェース経由:
// ContainerData data = new ContainerData() {
//     int[] values = new int[2];
//     @Override public int get(int i) { return values[i]; }
//     @Override public void set(int i, int v) { values[i] = v; }
// };
```

### C. ダイナミック同期パターン

```java
// 1. LDLib SyncData: WidgetとBE値の自動双方向同期
// SyncData.create(energy::get, energy::set) → Widgetにバインド

// 2. カスタムパケット: BEの更新をMenu/ScreenにPush
// Server → Client: BEの状態変更をパケットで送信 → Screen更新

// 3. ContainerData更新通知: setChanged() → detectAndSendChanges()
// → サーバー側でContainerDataの変更を検知 → Clientに自動同期
```
