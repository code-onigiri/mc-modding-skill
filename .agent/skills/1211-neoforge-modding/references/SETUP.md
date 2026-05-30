# 環境構築とプロジェクトセットアップ

## 前提条件

- **JDK**: Minecraft 1.21.x → **JDK 21** 以降。**JetBrains Runtime (JBR)** を強く推奨。
- **IDE**: IntelliJ IDEA（Community版可）。JetBrains Runtimeが同梱/連携しやすい。
- **Gradle**: MDKに同梱のWrapperを使用。手元のGradleは不要。

### JetBrains Runtime (JBR) + DCEVM Hot Reload

IntelliJ IDEA に同梱されている **JetBrains Runtime** には **DCEVM (Dynamic Code Evolution VM)** が統合されています。
`build.gradle` の `neoForge { runs { configureEach { jvmArgument(...) } } }` に JVM引数 `-XX:+AllowEnhancedClassRedefinition` を追加することで、メソッドの追加・削除やフィールド変更を含む高度なホットスワップ（Hot Reload）が有効になります。

```groovy
neoForge {
    runs {
        configureEach {
            systemProperty 'forge.logging.markers', 'REGISTRIES'
            systemProperty 'forge.logging.console.level', 'debug'
            jvmArgument '-XX:+AllowEnhancedClassRedefinition'
        }
        client {
            systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id
        }
        server {
            systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id
            programArgument '--nogui'
        }
        data {
            programArguments.addAll '--mod', project.mod_id, '--all', '--output', file('src/generated/resources/').getAbsolutePath(), '--existing', file('src/main/resources/').getAbsolutePath()
        }
        gameTestServer {
            systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id
        }
    }
}
```

**JBRの設定方法:**
- IntelliJ IDEA の `Help → About` で JDK が JetBrains Runtime になっているか確認。
- なっていない場合は `File → Settings → Build, Execution, Deployment → Build Tools → Gradle → Gradle JVM` で JetBrains Runtime を選択する。
- Toolbox App から IDEA をインストールしていれば通常 JBR が自動選択される。

**注意:** DCEVM でもクラス階層の根本的な変更（継承関係の変更など）はリロードできない場合があります。変更が反映されない時は `runClient` を再起動してください。

## MDKの入手

1. **NeoForge MDK（1.21.1）**
   - <https://neoforged.net/> → 対応バージョンのMDK（`neoforge-1.21.1-x.y.z-mdk.zip`）をダウンロード
   - または Maven から `net.neoforged:neoforge:1.21.1-x.y.z` を参照

ダウンロード後、任意のディレクトリに展開する。`gradlew` / `gradlew.bat` が存在することを確認。

## 初回インポート

```bash
./gradlew genIntellijRuns   # IntelliJ IDEA用Run Configuration生成
./gradlew genEclipseRuns    # Eclipse用（必要なら）
./gradlew vscode           # VSCode用（必要なら）
```

IntelliJで `build.gradle` をOpenしてImportすればよい。`genIntellijRuns` はGradle Sync後に実行する。

### `settings.gradle`

```gradle
pluginManagement {
    repositories {
        mavenLocal()
        gradlePluginPortal()
        maven { url = 'https://maven.neoforged.net/releases' }
    }
}

plugins {
    id 'org.gradle.toolchains.foojay-resolver-convention' version '0.5.0'
}
```

### `build.gradle`（ModDevGradle 2.x）

```groovy
plugins {
    id 'java-library'
    id 'eclipse'
    id 'idea'
    id 'maven-publish'
    id 'net.neoforged.moddev' version '2.0.78' // バージョンは適宜更新
}

version = mod_version
group = mod_group_id

base { archivesName = mod_id }

java.toolchain.languageVersion = JavaLanguageVersion.of(21)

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
            jvmArgument '-XX:+AllowEnhancedClassRedefinition'
        }
        client {
            systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id
        }
        server {
            systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id
            programArgument '--nogui'
        }
        data {
            programArguments.addAll '--mod', project.mod_id, '--all', '--output', file('src/generated/resources/').getAbsolutePath(), '--existing', file('src/main/resources/').getAbsolutePath()
        }
        gameTestServer {
            systemProperty 'neoforge.enabledGameTestNamespaces', project.mod_id
        }
    }
    mods {
        "${mod_id}" { sourceSet(sourceSets.main) }
    }
}

sourceSets.main.resources { srcDir 'src/generated/resources' }

dependencies { }

tasks.withType(ProcessResources).configureEach {
    var replaceProperties = [
            minecraft_version   : minecraft_version, minecraft_version_range: minecraft_version_range,
            neo_version         : neo_version, neo_version_range: neo_version_range,
            loader_version_range: loader_version_range,
            mod_id              : mod_id, mod_name: mod_name, mod_license: mod_license, mod_version: mod_version,
            mod_authors         : mod_authors, mod_description: mod_description,
    ]
    inputs.properties replaceProperties
    filesMatching(['META-INF/neoforge.mods.toml']) {
        expand replaceProperties + [project: project]
    }
}

tasks.withType(JavaCompile).configureEach {
    options.encoding = 'UTF-8'
}
```

### `gradle.properties`

```properties
org.gradle.jvmargs=-Xmx3G
org.gradle.daemon=false

minecraft_version=1.21.1
minecraft_version_range=[1.21.1,1.22)
neo_version=21.1.80
neo_version_range=[21.1.0,)
loader_version_range=[4,)

# Parchment
parchment_minecraft_version=1.21.1
parchment_mappings_version=2024.11.17

## Mod Properties
mod_id=examplemod
mod_name=Example Mod
mod_license=MIT
mod_version=1.0.0
mod_group_id=com.example
mod_authors=Your Name
mod_description=Description
```

### `neoforge.mods.toml`

NeoForge 1.21.x では `src/main/resources/META-INF/neoforge.mods.toml` がメタデータファイルです。

```toml
modLoader="neofermod"
loaderVersion="[4,)"
license="${mod_license}"

[[mods]]
modId="${mod_id}"
version="${mod_version}"
displayName="${mod_name}"
authors="${mod_authors}"
description='''${mod_description}'''

[[dependencies.${mod_id}]]
modId="neoforge"
mandatory=true
versionRange="${neo_version_range}"
ordering="NONE"
side="BOTH"
```

## よくあるトラップ

- `sourceSets.main.resources { srcDir 'src/generated/resources' }` を忘れると、DataGenで生成したJSONが読まれない。
- `settings.gradle` に NeoForge Maven URL を入れないとプラグイン解決に失敗する。
- `mods.toml` ではなく **`neoforge.mods.toml`** を使う。ファイル名を間違えるとModが認識されない。
- ModDevGradle では `dependencies { }` ブロックに `minecraft` や `neoforge` を書かない。`neoForge { version = ... }` ブロックで解決される。
- Parchment を `neoForge { parchment { ... } }` で設定しないと、パラメータ名が `arg0` のままになる。
- `./gradlew --stop` でGradle Daemonを停止。ポート占有で次回起動に失敗することがある。
