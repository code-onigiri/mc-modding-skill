# トラブルシューティング・クラッシュ対応

## ビルド失敗

### `Could not resolve net.minecraftforge.gradle`

- `build.gradle` の `plugins` ブロックに `id 'net.minecraftforge.gradle' version '[6.0,6.2)'` が設定されているか確認。
- Gradle Wrapper のバージョンが古い可能性がある。`./gradlew wrapper --gradle-version 8.1.1` などで更新する。

### `Invalid module name: 'xxx' is not a Java identifier`

- `build.gradle` の `archivesName` または `mod_id` にハイフン `-` が入っている可能性がある。アンダースコア `_` に置き換える。

### `compileJava` で大量の `cannot find symbol`（Minecraftクラス）

- Gradle Syncが完了していない、またはキャッシュが破損している。`./gradlew clean` 後に再Sync。
- `mapping_channel` / `mapping_version` が間違っている。`official` + 対応バージョンを確認。

### DataGenで `ExistingFileHelper` の例外（`Model ... not found`）

- `runData` の引数に `--existing src/main/resources` を含めていない。`build.gradle` の `data` runを確認。
- 参照しているテクスチャファイル名が実際のファイル名と一致していない。`ResourceLocation` は小文字のみ。

## 実行時クラッシュ

### `NoClassDefFoundError` / `ClassNotFoundException`

- `DeferredRegister` を `register()` していない。すべてのDeferredRegisterがModBusに登録されているか確認。
- `@Mod.EventBusSubscriber` の `bus` を間違えている。`Bus.MOD` と `Bus.FORGE` を区別する。
- クライアント限定クラスをサーバー側でロードしようとしている。`value = Dist.CLIENT` を正しく使う。`@OnlyIn` は使わない。

### `NullPointerException` at `RegistryObject.get()`

- Registry Objectがまだ初期化されていない状態で `.get()` している。`FMLCommonSetupEvent` や `FMLClientSetupEvent` の `enqueueWork` 内で `.get()` する。
- 静的イニシャライザの順序が狂っている。`DeferredRegister` の宣言順を確認。

### BlockEntityのデータが保存/復元されない

- `setChanged()` を呼んでいない。すべてのデータ変更後に `setChanged()` を呼ぶ。
- `saveAdditional` / `loadAdditional` をOverrideしていない、または `super` を呼んでいない。
- `CompoundTag` のキー名が `saveAdditional` と `loadAdditional` で一致していない。

### BlockEntityの同期が効かない（見た目が更新されない）

- `level.sendBlockUpdated(...)` を呼んでいない。データ変更時に必ず呼ぶ。
- `getUpdateTag` / `handleUpdateTag` / `getUpdatePacket` をOverrideしていない。
- `ClientboundBlockEntityDataPacket.create(this)` を返していない。

### ConcurrentModificationException

- NetworkingのPacket Handler内でメインスレッドに戻していない。`NetworkEvent.Context#enqueueWork()` を必ず使う。
- BlockEntityのティック処理やCapabilityアクセスで非同期操作を行っていないか確認。

### ポート占有で `runClient` が失敗

```bash
./gradlew --stop
```

Gradle Daemonがポートを握っていることがある。停止してから再試行。

### GUIが開かない / Containerが同期されない

- `NetworkHooks.openScreen(...)` をサーバー側で呼んでいるか確認。
- `MenuType` の登録が `IForgeMenuType.create` になっているか確認。
- `MenuScreens.register(...)` が `FMLClientSetupEvent` で呼ばれているか確認。
- ContainerDataのスロットが16bitを超えている。32bit値は2スロットに分割する。

### `Recipe not found` / Tagが効かない

- DataGenを実行してJSONが生成されたか確認。
- `src/generated/resources` が `sourceSets.main.resources` に含まれているか確認。
- `runServer` / `runClient` のどちらで確認しているか。Dataはサーバーサイドで読み込まれる。

## ログの読み方

### ログファイルの場所

- `run/logs/latest.log`
- `run/crash-reports/crash-<date>_<time>-<side>.txt`

### 重要なキーワード

- `Caused by:` → 根本原因。必ず最後の `Caused by` を追う。
- `Registry Object not present` → DeferredRegister未登録、または `.get()` のタイミングが早い。
- `Exception in thread "main"` → Gradle/起動構成の問題。JDKバージョン、メモリ設定を確認。
- `OutOfMemoryError` → Gradle DaemonまたはMinecraftのヒープ不足。`org.gradle.jvmargs=-Xmx4G` などに増やす。

## デバッグTips

- `System.out.println` はログに出るが、本番では `Logger`（SLF4J）を使う。
- ForgeのDebugログレベルを有効にする：`property 'forge.logging.console.level', 'debug'`
- IDEブレイクポイントは `runClient` のJVM argsに `-agentlib:jdwp` を追加してRemote Debug接続するか、IDEのGradleタスク実行をそのままDebugモードで使う。
- DCEVMを有効にしている場合（`-XX:+AllowEnhancedClassRedefinition`）、多くのクラス変更を再起動なしに反映できる。反映されない場合は `./gradlew --stop` 後に再実行。
- `/reload` コマンドでDataPackをリロード可能（レシピ・進捗・タグ・ルートテーブル）。
