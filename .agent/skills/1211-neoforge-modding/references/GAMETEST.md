# GameTest（自動テスト）

GameTestはMinecraft内で構造物（`.nbt`）を生成し、インタラクションを行って自動検証する統合テストフレームワークです。

## セットアップ

`build.gradle` の `neoForge { runs { gameTestServer { ... } } }` があれば `./gradlew runGameTestServer` で実行できる。

```groovy
neoForge {
    runs {
        gameTestServer {
            type = "gameTestServer"
        }
    }
}
```

## Testクラスの作成

```java
@GameTestHolder(MODID)
public class MyGameTests {

    @GameTest(template = "mymod:empty_structure")
    public static void testBlockPlacement(GameTestHelper helper) {
        BlockPos pos = new BlockPos(1, 2, 1);
        helper.setBlock(pos, ModBlocks.MY_BLOCK.get().defaultBlockState());
        helper.assertBlockPresent(ModBlocks.MY_BLOCK.get(), pos);
        helper.succeed();
    }

    @GameTest(template = "mymod:empty_structure", timeoutTicks = 100)
    public static void testTickingBlock(GameTestHelper helper) {
        BlockPos pos = new BlockPos(1, 2, 1);
        helper.setBlock(pos, ModBlocks.MY_TICKING_BLOCK.get().defaultBlockState());
        helper.runAfterDelay(20, () -> {
            // 1秒後の検証
            helper.succeed();
        });
    }
}
```

## 構造物テンプレート

`src/main/resources/data/mymod/structures/empty_structure.nbt` に空の構造物（3x3x3程度の範囲）を配置する。

構造物の作成手順：
1. シングルプレイで `runClient` を起動
2. クリエイティブモードで構造物の範囲を設定（Structure Blockを使用）
3. `src/main/resources/data/<modid>/structures/` に保存

## よく使うassertion

- `helper.assertBlockPresent(Block, BlockPos)` — ブロックが存在することを確認
- `helper.assertBlockNotPresent(Block, BlockPos)` — ブロックが存在しないことを確認
- `helper.assertContainerContains(BlockPos, Item)` — コンテナにアイテムが入っていることを確認
- `helper.assertEntityPresent(EntityType, BlockPos)` — エンティティが存在することを確認
- `helper.assertTrue(boolean, String)` — カスタム条件の検証
- `helper.fail(String)` — 明示的な失敗
- `helper.succeed()` — テスト成功
- `helper.succeedWhen(() -> ...)` — 条件が満たされるまで待機して成功

## CIでの実行

GitHub Actionsなどで `./gradlew runGameTestServer` を実行すれば、CI環境でも統合テストが可能。

```yaml
- name: Run GameTests
  run: ./gradlew runGameTestServer
```
