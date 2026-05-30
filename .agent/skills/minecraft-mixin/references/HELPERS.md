# Helper / Utility アノテーション

Mixinクラス内でターゲットのメンバにアクセスしたり、競合を回避したりするためのアノテーション群。

## @Shadow

ターゲットクラスのフィールド・メソッドをMixin内から参照するためのアノテーション。ターゲットクラス側に実体があるメンバにのみ使用する。

```java
@Mixin(Dummy.class)
public abstract class MixinDummy {
    @Shadow
    private int dummyField;

    @Shadow
    public abstract void dummyMethod();

    @Shadow
    private void privateMethod(String arg) {}
}
```

### 使い方

```java
@Inject(method = "target()V", at = @At("HEAD"))
private void mixin(CallbackInfo ci) {
    this.dummyField = newValue;      // @Shadowフィールドにアクセス
    this.dummyMethod();               // @Shadowメソッドを呼び出し
    this.privateMethod("hello");      // privateメソッドも呼べる
}
```

### スーパークラスへのアクセス

ターゲットのスーパークラスのメソッドにアクセスするには、Mixinクラスがそのスーパークラスを `extends` する。

```java
@Mixin(Dummy.class)
public abstract class MixinDummy extends SuperDummy {
    @Inject(method = "target()V", at = @At("HEAD"))
    private void mixin(CallbackInfo ci) {
        this.superMethod(); // SuperDummyのprotected/publicメソッド
    }
}
```

クラスを `abstract` にしておくと、スーパークラスのabstractメソッドを実装する必要がなくなる。

### @Shadow + @Final + @Mutable

`final` フィールドを書き換えたい場合：

```java
@Mixin(Dummy.class)
public class MixinDummy {
    @Final
    @Mutable
    @Shadow
    private int dummyField; // final を外す
}
```

`@Final` でfinalであることを示し、`@Mutable` で書き換え可能にする。**フィールド自体に `final` 修飾子をつけない**（Mixinコンパイル時にエラーになる）。

## @Accessor

ターゲットクラスのフィールドに対するGetter/Setterを**Interface Mixin**として提供します。

元のコードを書き換えないため、競合リスクがほぼありません。

```java
@Mixin(Dummy.class)
public interface DummyAccessor {
    @Accessor("dummyField")
    int getDummyField();

    @Accessor("dummyField")
    void setDummyField(int value);
}
```

使用時：

```java
int i = ((DummyAccessor) dummyInstance).getDummyField();
((DummyAccessor) dummyInstance).setDummyField(i + 1);
```

## @Invoker

ターゲットクラスのprivateメソッドやコンストラクタを**Interface Mixin**として外部から呼び出せるようにします。

```java
@Mixin(Dummy.class)
public interface DummyInvoker {
    @Invoker
    void invokePrivateMethod(int param1, Object param2);

    @Invoker("<init>")
    static Dummy createNewInstance() {
        throw new AssertionError(); // 実体はMixinが生成。ダミー実装でOK
    }
}
```

使用時：

```java
((DummyInvoker) dummyInstance).invokePrivateMethod(0, null);
Dummy newInstance = DummyInvoker.createNewInstance();
```

## @Unique

Mixin内で新たに追加するフィールド・メソッドに名前衝突を避けるためのユニーク名を付与します。

```java
@Mixin(Dummy.class)
public class MixinDummy {
    @Unique
    private int dummyField = 0; // 自動で $modid$xxxx のような名前になる

    @Unique
    private void dummyMethod(int i) {
        System.out.println(i);
    }
}
```

**原則**：Mixin内の独自フィールド・メソッドはすべて `@Unique` を付ける。

## @Slice

メソッド内の検索範囲を限定します。同じメソッド呼び出しが複数回出現する場合、`ordinal` だけではなく範囲指定で正確な位置を選べます。

```java
@Inject(
    method = "target()V",
    at = @At(value = "INVOKE", target = "Lnet/example/Dummy;foo()V"),
    slice = @Slice(
        from = @At(value = "INVOKE", target = "Lnet/example/Dummy;bar()V")
    )
)
private void mixin(CallbackInfo ci) {
    // bar() 呼び出し以降の最初の foo() の直前に注入
}
```

## Priority（優先度）

`@Mixin` アノテーションに `priority` を指定し、複数のMixinが同じターゲットに適用される際の順序を制御します。

デフォルトは `1000`。小さいほど先に適用されます。

```java
@Mixin(value = Dummy.class, priority = 800)
public class MixinDummyPriority {
    @Inject(at = @At("HEAD"), method = "dummy")
    public void doFoo(CallbackInfo info) {
        System.out.println("Priority = 800: 先に実行される");
    }
}
```

`@Overwrite` や `@Redirect` を使う場合、他Modとの競合を避けるため `priority` の調整が必要になることがあります。

## @Pseudo

実行時に存在しないクラスに対するMixinを定義する際に使用します。

例えば、他ModのAPIクラスに注入したいが、そのModが入っていない環境でもクラッシュしないようにする場合：

```java
@Pseudo
@Mixin(SomeOtherModClass.class)
public class MixinSomeOtherModClass {
    @Shadow
    @Final
    @Mutable
    public static SomeType SOME_FIELD;

    static {
        SOME_FIELD = null;
    }
}
```

`@Pseudo` をつけると、ターゲットクラスがロードされない場合でもMixinエンジンは無視して続行します。

## @Dynamic

IDE拡張（Minecraft Developmentプラグインなど）に対して、対象フィールドがコンパイラ生成（synthetic）であることを伝えるアノテーション。ビルドには影響しないが、IDEの警告を抑止できる。

```java
@Mixin(targets = "net/minecraft/client/Minecraft$1")
public abstract class MixinMinecraft_1 {
    @Dynamic
    @Final
    @Shadow
    private Profiler field_21965;
}
```
