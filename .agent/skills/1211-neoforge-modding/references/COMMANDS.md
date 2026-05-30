# コマンドの追加

Minecraftのコマンドシステムは **Brigadier** を使用している。NeoForgeでは `RegisterCommandsEvent` でコマンドを登録する。

## 基本パターン

```java
@SubscribeEvent
public static void onRegisterCommands(RegisterCommandsEvent event) {
    event.getDispatcher().register(
        Commands.literal("mymod")
            .then(Commands.literal("give")
                .then(Commands.argument("player", EntityArgument.player())
                    .then(Commands.argument("item", ItemArgument.item(event.getBuildContext()))
                        .executes(ctx -> {
                            ServerPlayer player = EntityArgument.getPlayer(ctx, "player");
                            ItemInput item = ItemArgument.getItem(ctx, "item");
                            item.createItemStack(1, false);
                            player.addItem(item.createItemStack(1, false));
                            ctx.getSource().sendSuccess(() -> Component.literal("Given!"), true);
                            return 1;
                        }))));
}
```

## パーミッションレベル

```java
Commands.literal("admincmd")
    .requires(source -> source.hasPermission(2)) // OPレベル2以上
    .executes(ctx -> { ... })
```

## 引数タイプ

| 引数タイプ | クラス | 取得メソッド |
|---|---|---|
| 文字列 | `StringArgumentType` | `StringArgumentType.getString(ctx, "name")` |
| 整数 | `IntegerArgumentType` | `IntegerArgumentType.getInteger(ctx, "count")` |
| プレイヤー | `EntityArgument` | `EntityArgument.getPlayer(ctx, "player")` |
| 複数エンティティ | `EntityArgument` | `EntityArgument.getEntities(ctx, "targets")` |
| アイテム | `ItemArgument` | `ItemArgument.getItem(ctx, "item")` |
| ブロック | `BlockStateArgument` | `BlockStateArgument.getBlock(ctx, "block")` |
| 座標 | `Vec3Argument` | `Vec3Argument.getVec3(ctx, "pos")` |

## サブコマンド

`.then()` でサブコマンドをネストする。`.executes()` はリーフノード（末端）で設定する。

## よくある間違い

- `ItemArgument.item()` は `event.getBuildContext()` を必要とする。`RegisterCommandsEvent` から取得する。
- `executes` の戻り値 `0` は「失敗」、`1` 以上は「成功」。`0` を返すとコマンドが失敗した扱いになる。
- `requires` を忘れると誰でも実行できてしまう。管理コマンドには必ず権限チェックを入れる。
