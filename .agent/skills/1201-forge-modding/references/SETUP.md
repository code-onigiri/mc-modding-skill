# 環境構築とプロジェクトセットアップ

## 前提条件

- **JDK**: Minecraft 1.20.1 → **JDK 17** 以降。**JetBrains Runtime (JBR)** を強く推奨。
- **IDE**: IntelliJ IDEA（Community版可）。JetBrains Runtimeが同梱/連携しやすい。
- **Gradle**: MDKに同梱のWrapperを使用。手元のGradleは不要。

### JetBrains Runtime (JBR) + DCEVM Hot Reload

IntelliJ IDEA に同梱されている **JetBrains Runtime** には **DCEVM (Dynamic Code Evolution VM)** が統合されています。
`build.gradle` の `runs` セクションに JVM引数 `-XX:+AllowEnhancedClassRedefinition` を追加することで、メソッドの追加・削除やフィールド変更を含む高度なホットスワップ（Hot Reload）が有効になります。

```groovy
minecraft {
    runs {
        configureEach {
            workingDirectory project.file('run')
            property 'forge.logging.markers', 'REGISTRIES'
            property 'forge.logging.console.level', 'debug'
            mods {
                "${mod_id}" { source sourceSets.main }
            }
            jvmArg '-XX:+AllowEnhancedClassRedefinition'
        }
        client {
            property 'forge.enabledGameTestNamespaces', mod_id
        }
        server {
            property 'forge.enabledGameTestNamespaces', mod_id
            args '--nogui'
        }
        gameTestServer {
            property 'forge.enabledGameTestNamespaces', mod_id
        }
        data {
            args '--mod', mod_id, '--all', '--output', file('src/generated/resources/').getAbsolutePath(), '--existing', file('src/main/resources/').getAbsolutePath()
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

1. **Forge MDK（1.20.1）**
   - <https://files.minecraftforge.net/> → 1.20.1 の MDK（`forge-1.20.1-xx.xx.x-mdk.zip`）をダウンロード
   - または Maven から `net.minecraftforge:forge:1.20.1-47.x.x` を参照

ダウンロード後、任意のディレクトリに展開する。`gradlew` / `gradlew.bat` が存在することを確認。

## 初回インポート

```bash
./gradlew genIntellijRuns   # IntelliJ IDEA用Run Configuration生成
./gradlew genEclipseRuns    # Eclipse用（必要なら）
./gradlew vscode           # VSCode用（必要なら）
```

IntelliJで `build.gradle` をOpenしてImportすればよい。`genIntellijRuns` はGradle Sync後に実行する。

### `build.gradle` の重要な設定（1.20.1 ForgeGradle 6.x）

```groovy
plugins {
    id 'net.minecraftforge.gradle' version '[6.0,6.2)'
    id 'org.parchmentmc.librarian.forgegradle' version '1.+' // Parchment（パラメータ名可読化）
    id 'eclipse'
    id 'maven-publish'
}

version = mod_version
group = mod_group_id

java {
    toolchain.languageVersion = JavaLanguageVersion.of(17)
}

minecraft {
    mappings channel: mapping_channel, version: mapping_version
    runs {
        configureEach {
            workingDirectory project.file('run')
            property 'forge.logging.markers', 'REGISTRIES'
            property 'forge.logging.console.level', 'debug'
            mods {
                "${mod_id}" { source sourceSets.main }
            }
            jvmArg '-XX:+AllowEnhancedClassRedefinition'
        }
        client {
            property 'forge.enabledGameTestNamespaces', mod_id
        }
        server {
            property 'forge.enabledGameTestNamespaces', mod_id
            args '--nogui'
        }
        gameTestServer {
            property 'forge.enabledGameTestNamespaces', mod_id
        }
        data {
            args '--mod', mod_id, '--all', '--output', file('src/generated/resources/').getAbsolutePath(), '--existing', file('src/main/resources/').getAbsolutePath()
        }
    }
}

sourceSets.main.resources { srcDir 'src/generated/resources' }

dependencies {
    minecraft "net.minecraftforge:forge:${minecraft_version}-${forge_version}"
}

tasks.withType(ProcessResources).configureEach {
    var replaceProperties = [
            minecraft_version   : minecraft_version, minecraft_version_range: minecraft_version_range,
            forge_version       : forge_version, forge_version_range: forge_version_range,
            loader_version_range: loader_version_range,
            mod_id              : mod_id, mod_name: mod_name, mod_license: mod_license, mod_version: mod_version,
            mod_authors         : mod_authors, mod_description: mod_description,
    ]
    inputs.properties replaceProperties
    filesMatching(['META-INF/mods.toml']) {
        expand replaceProperties + [project: project]
    }
}
```

### `gradle.properties` の確認項目

```properties
org.gradle.jvmargs=-Xmx3G
org.gradle.daemon=false

minecraft_version=1.20.1
minecraft_version_range=[1.20.1,1.21)
forge_version=47.2.0
forge_version_range=[47,)
loader_version_range=[47,)

# Mappings
mapping_channel=official
mapping_version=1.20.1

# Parchment（パラメータ名可読化）
# Librarian ForgeGradle Plugin を build.gradle に適用すること
# mapping_channel=parchment
# mapping_version=2023.09.03-1.20.1

## Mod Properties
mod_id=examplemod
mod_name=Example Mod
mod_license=MIT
mod_version=1.0.0
mod_group_id=com.example
mod_authors=Your Name
mod_description=Description
```

### `mods.toml`

`src/main/resources/META-INF/mods.toml` にModのメタデータを記述。`build.gradle` の `ProcessResources` で変数展開されるため、`${mod_id}` などのプレースホルダが使える。

```toml
modLoader="javafml"
loaderVersion="[47,)"
license="${mod_license}"
[[mods]]
modId="${mod_id}"
version="${mod_version}"
displayName="${mod_name}"
authors="${mod_authors}"
description='''${mod_description}'''
[[dependencies.${mod_id}]]
modId="forge"
mandatory=true
versionRange="${forge_version_range}"
ordering="NONE"
side="BOTH"
```

## よくあるトラップ

- `sourceSets.main.resources { srcDir 'src/generated/resources' }` を忘れると、DataGenで生成したJSONが読まれない。
- ForgeGradle 6.x のプラグインを `plugins { id 'net.minecraftforge.gradle' version '[6.0,6.2)' }` で適用する。
- Parchmentを有効にするとJavaDocレベルのパラメータ名が補完される。無効でも動作するが可読性が下がる。
- `./gradlew --stop` でGradle Daemonを停止。ポート占有で次回起動に失敗することがある。
