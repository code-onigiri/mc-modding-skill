# Mixin セットアップ

## 前提

Forge / NeoForge には Mixin が同梱されており、**追加の依存ライブラリは不要** です。
Gradle プラグインと Forge/NeoForge のバージョンに応じて、以下の設定を行います。

---

## Forge 1.20.1

### build.gradle

```groovy
plugins {
    id 'net.minecraftforge.gradle' version '[6.0,6.2)'
    id 'org.parchmentmc.librarian.forgegradle' version '1.+' // 推奨
    id 'eclipse'
    id 'idea'
    id 'maven-publish'
}

minecraft {
    mappings channel: 'official', version: '1.20.1'
    runs {
        configureEach {
            workingDirectory project.file('run')
            property 'forge.logging.markers', 'REGISTRIES'
            property 'forge.logging.console.level', 'debug'
            mods { "${mod_id}" { source sourceSets.main } }
            arg '-mixin.config=mixins.' + mod_id + '.json'
        }
        client { property 'forge.enabledGameTestNamespaces', mod_id }
        server { property 'forge.enabledGameTestNamespaces', mod_id; args '--nogui' }
        data { args '--mod', mod_id, '--all', '--output', file('src/generated/resources/').getAbsolutePath(), '--existing', file('src/main/resources/').getAbsolutePath() }
    }
}

dependencies {
    minecraft "net.minecraftforge:forge:${minecraft_version}-${forge_version}"
}

// Mixin refmapをjarに含める
tasks.named('jar', Jar).configure {
    manifest {
        attributes([
            "Specification-Title"     : mod_id,
            "Specification-Vendor"    : mod_authors,
            "Specification-Version" : "1",
            "Implementation-Title"  : project.name,
            "Implementation-Version"  : project.jar.archiveVersion,
            "Implementation-Vendor" : mod_authors,
            "MixinConfigs"          : "mixins.${mod_id}.json"
        ])
    }
}
```

### mods.toml

```toml
modLoader="javafml"
loaderVersion="[47,)"
license="${mod_license}"

[[mods]]
modId="${mod_id}"
version="${mod_version}"
displayName="${mod_name}"

[[dependencies.${mod_id}]]
modId="forge"
mandatory=true
versionRange="${forge_version_range}"

# Mixin Configを登録
[[mixins]]
config="mixins.${mod_id}.json"
```

---

## NeoForge 1.21.1

### build.gradle

```groovy
plugins {
    id 'java-library'
    id 'eclipse'
    id 'idea'
    id 'maven-publish'
    id 'net.neoforged.moddev' version '2.0.78'
}

neoForge {
    version = project.neo_version
    parchment {
        minecraftVersion = project.parchment_minecraft_version
        mappingsVersion = project.parchment_mappings_version
    }

    runs {
        configureEach {
            systemProperty 'forge.logging.markers', 'REGISTRIES'
            systemProperty 'forge.logging.console.level', 'debug'
            modSource project.sourceSets.main
            jvmArgument '-mixin.config=mixins.' + mod_id + '.json'
        }
        client {
            client()
            systemProperty 'forge.enabledGameTestNamespaces', mod_id
        }
        server {
            server()
            systemProperty 'forge.enabledGameTestNamespaces', mod_id
            programArgument '--nogui'
        }
        data {
            data()
            programArguments '--mod', mod_id, '--all', '--output', file('src/generated/resources/').getAbsolutePath(), '--existing', file('src/main/resources/').getAbsolutePath()
        }
    }
}

dependencies {
    // NeoForge は neoForge { version = ... } で自動解決される
}

// Mixin refmapをjarに含める
tasks.named('jar', Jar).configure {
    manifest {
        attributes([
            "Specification-Title"     : mod_id,
            "Specification-Vendor"    : mod_authors,
            "Specification-Version" : "1",
            "Implementation-Title"  : project.name,
            "Implementation-Version"  : project.jar.archiveVersion,
            "Implementation-Vendor" : mod_authors,
            "MixinConfigs"          : "mixins.${mod_id}.json"
        ])
    }
}
```

### neoforge.mods.toml

```toml
modLoader="javafml"
loaderVersion="[4,)"
license="${mod_license}"

[[mods]]
modId="${mod_id}"
version="${mod_version}"
displayName="${mod_name}"

[[dependencies.${mod_id}]]
modId="neoforge"
mandatory=true
versionRange="${neo_version_range}"

# Mixin Configを登録
[[mixins]]
config="mixins.${mod_id}.json"
```

---

## Mixin Config JSON

`src/main/resources/mixins.<modid>.json` を作成：

```json
{
  "required": true,
  "minVersion": "0.8",
  "package": "com.example.modid.mixin",
  "compatibilityLevel": "JAVA_17",
  "refmap": "mixins.modid.refmap.json",
  "mixins": [
    "MixinBlockBehaviour",
    "MixinServerPlayer"
  ],
  "client": [
    "MixinMinecraft",
    "MixinGui"
  ],
  "injectors": {
    "defaultRequire": 1
  }
}
```

### compatibilityLevel の選択

| 環境 | compatibilityLevel |
|---|---|
| Forge 1.20.1 | `JAVA_17` |
| NeoForge 1.21.1 | `JAVA_21` |

### 各プロパティの意味

- `package` — Mixinクラスが置かれるパッケージ。パッケージ名はMixinクラスのFQCNのプレフィックス。
- `compatibilityLevel` — Javaバイトコードレベル。
- `mixins` — クライアント・サーバー共通で適用されるMixinクラス（ファイル名のみ、拡張子なし）。
- `client` — クライアントサイドのみで適用されるMixinクラス。
- `server` — サーバーサイドのみで適用されるMixinクラス。
- `refmap` — 実行時の難読化名を解決するためのマッピングファイル。Gradleプラグインが生成する。
- `injectors.defaultRequire` — 注入が1つでも失敗したらクラッシュする（`1`）。開発中は `0` にして警告のみにすることもあるが、リリース前に `1` に戻す。

---

## IDEサポート

**Minecraft Development (MinecraftDev)** プラグインをIntelliJ IDEAに入れると：
- `@Mixin` ターゲットの補完・ナビゲーション
- `@Inject` のシグネチェック
- 匿名クラスフィールドの名前検索支援

導入：`Settings → Plugins → Marketplace → "Minecraft Development"` を検索してインストール。

---

## 匿名クラスのフィールドShadow

匿名クラス内でキャプチャされたローカル変数は、実際には `final` な synthetic フィールドとして保持されています。これを `@Shadow` するには **bytecode を確認** する必要があります。

### IntelliJ IDEA で確認する方法

1. ターゲットクラスの `.class` ファイルを開く
2. 匿名クラス内の行にカーソルを置く
3. `View → Show Bytecode` を選択
4. `getfield` / `putfield` の箇所からフィールド名と型を特定
5. `@Dynamic @Final @Shadow private Type fieldName;` として宣言する

```java
@Mixin(targets = "net/minecraft/client/Minecraft$1")
public abstract class MixinMinecraft_1 {
    @Dynamic
    @Final
    @Shadow
    private Minecraft this$0;
}
```

---

## よくあるトラップ

- `mods.toml` / `neoforge.mods.toml` の `[[mixins]]` を忘れると起動時にMixinが一切適用されない。
- `build.gradle` の `jar` manifest に `MixinConfigs` がないと、本番jar（配布用）でMixinが読み込まれない。
- `runClient` / `runServer` の引数に `-mixin.config=...` がないと開発環境でもMixinが読み込まれない。
- Mixinクラスのパッケージと `package` プロパティが一致していないと `ClassNotFoundException`。
- `refmap` ファイル名がJSON内の記述と実際のファイル名（`build/` に生成される）と一致していないと、Obf環境で注入失敗。
