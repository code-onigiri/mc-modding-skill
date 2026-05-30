# Injector アノテーション一覧

Injectorはターゲットメソッドの実行フローに介入するMixinの核となる機能です。

## @Inject

ターゲットメソッドの特定位置にコードを挿入します。最も安全で推奨されるInjectorです。

### 基本構文

```java
@Inject(method = "target()V", at = @At(value = "INVOKE", target = "Lnet/example/Dummy;dummy()V"))
private void mixin(CallbackInfo ci) {
    injectedCode();
}
```

### パラメータ

- ターゲットメソッドと**同じ順序・同じ型**の引数を先頭に置く
- 末尾に `CallbackInfo`（void戻り値）または `CallbackInfoReturnable<R>`（非void戻り値）

### 戻り値

`void`

### 実行効果

```patch
  public void target() {
+     injectedCode();
      Dummy.getInstance().dummy();
  }
```

### cancellable（実行中断）

```java
@Inject(method = "target()V", at = @At("HEAD"), cancellable = true)
private void mixin(CallbackInfo ci) {
    if (condition) {
        ci.cancel(); // この時点で return する
    }
}
```

Constructorに対する cancellable inject は **TAIL または RETURN のみ**可能です。

### locals（ローカル変数のキャプチャ）

```java
@Inject(
    method = "target()V",
    at = @At(value = "INVOKE", target = "Lnet/example/Dummy;dummy()V"),
    locals = LocalCapture.CAPTURE_FAILSOFT
)
private void mixin(CallbackInfo ci, int i, int b) {
    if (i < b) {
        System.out.println(i + "<" + b);
    }
}
```

`locals` の指定値：
- `LocalCapture.CAPTURE_FAILSOFT` — 不一致の場合警告を出して注入をスキップ（推奨・開発時）
- `LocalCapture.CAPTURE_FAILHARD` — 不一致の場合エラーを出してクラッシュ（厳密検証時）
- `LocalCapture.CAPTURE_FAILEXCEPTION` — 呼び出し時に例外を投げる
- `LocalCapture.PRINT` — キャプチャはせず、コンソールに期待されるシグネチャを出力（デバッグ用）

## @Redirect

メソッド呼び出し・フィールドアクセス・オブジェクト生成を、別の処理に差し替えます。

**他Modとの競合が非常に起きやすい**ため、多用は避けるべきです。

```java
@Redirect(
    method = "target(I)V",
    at = @At(value = "INVOKE", target = "Lnet/example/Dummy;dummy(I)D")
)
private double mixin(Dummy self, int i) {
    return i * 7.5;
}
```

### パラメータ

- インスタンス呼び出しの場合：`self`（ターゲットインスタンス） + 元の引数
- 静的呼び出しの場合：元の引数のみ

### 戻り値

差し替え後の値（元の呼び出しと同じ型）

### 競合について

同じ `method` + `at` の組み合わせを別Modも `@Redirect` しようとすると、**一方しか適用されない**。可能なら `@ModifyArg` または `@Inject` で代替する。

### instanceof の差し替え

```java
@Redirect(
    method = "target()Z",
    at = @At(value = "CONSTANT", args = "classValue=net/example/Dummy", shift = At.Shift.AFTER, ordinal = 0)
)
public boolean mixin(Object targetObj, Class<?> classValue) {
    return false;
}
```

## @Overwrite

ターゲットメソッドの実装を**完全に置き換え**ます。

**最も危険**。他Modが同じメソッドにInject/Redirectしていると互換性破壊。絶対に避けられない場合のみ使用し、`priority` で順序を制御する。

```java
@Overwrite
public void target() {
    newCode();
}
```

## @ModifyArg

特定のメソッド呼び出しの**1つの引数**を変更します。`@Redirect` より競合リスクが低い。

```java
@ModifyArg(
    method = "target()V",
    at = @At(value = "INVOKE", target = "Lnet/example/Dummy;dummy(IIII)V"),
    index = 1
)
private int mixin(int original) {
    return original > 5 ? original + 10 : original - 10;
}
```

- `index` — 変更する引数の0始まりインデックス
- 戻り値はその引数の型と同じにする

## @ModifyArgs

特定のメソッド呼び出しの**すべての引数**を一度に変更します。

```java
@ModifyArgs(
    method = "target",
    at = @At(value = "INVOKE", target = "Lnet/example/Dummy;dummy(IIII)V")
)
private void mixin(Args args) {
    args.set(0, args.<Integer>get(0) - 1);
    args.set(1, 1);
    args.set(2, 0);
    args.set(3, 1);
}
```

戻り値は `void`。`Args` オブジェクトを通じて引数を読み書きする。

## @ModifyVariable

ローカル変数の値を変更します。

```java
@ModifyVariable(
    method = "target()V",
    at = @At(value = "INVOKE_ASSIGN", target = "Lnet/example/Dummy;dummy()D"),
    index = 1
)
private double mixin(double original) {
    return 1.0;
}
```

- `index` — ローカル変数テーブル内のインデックス（0は `this`、1以降がメソッド引数や内部変数）
- 正確なindexを知るには、`locals = LocalCapture.PRINT` でデバッグ出力を確認する

## @At（注入位置指定）

各Injectorの `at` パラメータで使用します。

### value（必須）

- `HEAD` — メソッド先頭
- `RETURN` — `return` 文の直前（複数ある場合 `ordinal` で指定）
- `TAIL` — 最後の `return` の直前
- `INVOKE` — メソッド呼び出しの直前（`target` でメソッド指定）
- `INVOKE_ASSIGN` — メソッド呼び出しの結果を代入した直後
- `INVOKE_STRING` — String引数1つ・戻り値voidのメソッド呼び出し直前
- `FIELD` — フィールド読み書きの直前（`opcode` で `GETFIELD`/`PUTFIELD` 指定）
- `NEW` — オブジェクト生成（`new`）の直前（`target` でクラス指定）
- `CONSTANT` — 定数（数値リテラル、Classリテラルなど）の直前
- `JUMP` — 分岐・ループのジャンプopcode直前

### その他のパラメータ

- `target` — `INVOKE`/`FIELD`/`NEW` などでターゲットを指定。`Lpackage/Class;methodDesc` の形式。
- `ordinal` — 同じopcodeが複数ある場合、何番目（0始まり）かを指定。
- `shift` — マッチした位置からのオフセット
  - `At.Shift.NONE` — そのまま（デフォルト）
  - `At.Shift.AFTER` — マッチしたopcodeの直後
  - `At.Shift.BEFORE` — マッチしたopcodeの直前
  - `At.Shift.BY` — `by` で指定したopcode数だけシフト
- `slice` — `@Slice` で定義した範囲内でのみ検索（後述）
- `remap` — `target` の難読化を行うか。デフォルト `true`。非難読化名の場合 `false`。

### シグネチャの書き方

`Lnet/minecraft/world/level/block/Block;methodName(Lnet/minecraft/core/BlockPos;)V`

- `L` + パッケージスラッシュ区切り + `;` + メソッド名 + `(` + 引数型シグネチャ + `)` + 戻り値型
- 型シグネチャ例：`I`=int, `D`=double, `Z`=boolean, `Ljava/lang/String;`=String, `[I`=int[]
